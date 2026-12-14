import AppKit
import QuartzCore

/// How the overlay looks. Built from AppSettings by the engine.
struct OverlayStyle: Equatable {
    var blurEnabled = true
    var blurRadius: Double = 24
    var tint: NSColor?
    var tintStrength: Double = 0.15
    var grain: Double = 0.2
    var monochrome: Double = 0
}

/// Draws a live blur of whatever is behind the overlay window, plus tint and grain.
///
/// The blur uses the window server's backdrop layer (the same thing NSVisualEffectView
/// uses internally), which samples the screen behind the window without needing Screen
/// Recording permission. Driving it directly is what makes the radius and saturation
/// adjustable. `CABackdropLayer` and `CAFilter` are private, so everything is looked up at
/// runtime; if they're missing, a plain NSVisualEffectView is used instead.
@MainActor
final class BackdropView: NSView {
    private let root = CALayer()
    private let backdrop: CALayer?
    private let tintLayer = CALayer()
    private let grainLayer = CALayer()
    private let maskLayer = CAShapeLayer()
    private var fallbackEffectView: NSVisualEffectView?
    private var style = OverlayStyle()
    private var holes: [CGRect] = []
    private var holeCornerRadius: CGFloat = 0
    private var featherLayer: CAGradientLayer?
    private var feather: (solidFrom: CGFloat, depth: CGFloat)?

    var usesPrivateBackdrop: Bool { backdrop != nil }

    override init(frame frameRect: NSRect) {
        backdrop = Self.makeBackdropLayer()
        super.init(frame: frameRect)

        if let backdrop {
            // Layer-hosting view: we own the whole layer tree.
            layer = root
            wantsLayer = true
            root.addSublayer(backdrop)
        } else {
            wantsLayer = true
            let effect = NSVisualEffectView(frame: bounds)
            effect.autoresizingMask = [.width, .height]
            effect.blendingMode = .behindWindow
            effect.material = .fullScreenUI
            effect.state = .active
            addSubview(effect)
            fallbackEffectView = effect
            layer?.addSublayer(tintLayer)
            layer?.addSublayer(grainLayer)
        }

        if backdrop != nil {
            root.addSublayer(tintLayer)
            root.addSublayer(grainLayer)
        }
        grainLayer.backgroundColor = NSColor(patternImage: Self.grainImage).cgColor
        maskLayer.fillRule = .nonZero
        hostLayer.mask = maskLayer
        layoutLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var hostLayer: CALayer { backdrop != nil ? root : layer! }

    override var isFlipped: Bool { false }

    override func layout() {
        super.layout()
        layoutLayers()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutLayers()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        root.contentsScale = scale
        grainLayer.contentsScale = scale
    }

    func apply(style newStyle: OverlayStyle) {
        style = newStyle
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if let backdrop {
            var filters: [NSObject] = []
            if style.blurEnabled, let blur = Self.makeFilter("gaussianBlur") {
                blur.setValue(style.blurRadius, forKey: "inputRadius")
                blur.setValue(true, forKey: "inputNormalizeEdges")
                filters.append(blur)
            }
            if style.monochrome > 0, let saturate = Self.makeFilter("colorSaturate") {
                saturate.setValue(max(0, 1 - style.monochrome), forKey: "inputAmount")
                filters.append(saturate)
            }
            backdrop.filters = filters
            // Sampling at lower resolution is cheaper and invisible once blurred.
            backdrop.setValue(style.blurEnabled && style.blurRadius >= 8 ? 0.5 : 1.0, forKey: "scale")
        } else {
            fallbackEffectView?.isHidden = !style.blurEnabled
        }

        if let tint = style.tint {
            tintLayer.backgroundColor = tint.withAlphaComponent(style.tintStrength).cgColor
        } else {
            tintLayer.backgroundColor = nil
        }
        grainLayer.opacity = Float(style.grain * 0.35)

        CATransaction.commit()
    }

    /// Cuts sharp windows out of the overlay. `holes` are in this view's coordinates.
    func setHoles(_ newHoles: [CGRect], cornerRadius: CGFloat = 0) {
        guard newHoles != holes || cornerRadius != holeCornerRadius else { return }
        holes = newHoles
        holeCornerRadius = cornerRadius
        updateMask()
    }

    /// Fades the view out below `solidFrom` (a height in view coordinates) over `depth`
    /// points, so its bottom edge blends into whatever is beneath instead of ending at a
    /// line. Holes still cut through the fade.
    func setFeather(solidFrom: CGFloat, depth: CGFloat) {
        feather = (solidFrom, depth)
        if featherLayer == nil {
            // The gradient becomes the mask, and the holes mask the gradient.
            let gradient = CAGradientLayer()
            gradient.startPoint = CGPoint(x: 0.5, y: 0)
            gradient.endPoint = CGPoint(x: 0.5, y: 1)
            hostLayer.mask = gradient
            gradient.mask = maskLayer
            featherLayer = gradient
        }
        layoutLayers()
    }

    private func layoutLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.frame = bounds
        backdrop?.frame = bounds
        tintLayer.frame = bounds
        grainLayer.frame = bounds
        maskLayer.frame = bounds
        if let featherLayer, let feather, bounds.height > 0 {
            featherLayer.frame = bounds
            // Smoothstep from transparent to opaque, so the fade has no visible start or end.
            let steps = 10
            var colors: [CGColor] = [NSColor.clear.cgColor]
            var locations: [NSNumber] = [0]
            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                let y = feather.solidFrom - feather.depth * (1 - t)
                colors.append(NSColor.black.withAlphaComponent(t * t * (3 - 2 * t)).cgColor)
                locations.append(NSNumber(value: Double(min(max(y / bounds.height, 0), 1))))
            }
            colors.append(NSColor.black.cgColor)
            locations.append(1)
            featherLayer.colors = colors
            featherLayer.locations = locations
        }
        updateMask()
        CATransaction.commit()
    }

    private func updateMask() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let holePath = CGMutablePath()
        for hole in holes {
            if holeCornerRadius > 0 {
                let radius = min(holeCornerRadius, hole.width / 2, hole.height / 2)
                holePath.addRoundedRect(in: hole, cornerWidth: radius, cornerHeight: radius)
            } else {
                holePath.addRect(hole)
            }
        }
        // Subtracting with the winding rule treats overlapping holes as their union, so
        // holes that overlap (a hovered thumbnail over another) never cancel each other out.
        maskLayer.path = holes.isEmpty ? CGPath(rect: bounds, transform: nil)
            : CGPath(rect: bounds, transform: nil).subtracting(holePath, using: .winding)
        CATransaction.commit()
    }

    // MARK: - Private API lookups

    private static func makeBackdropLayer() -> CALayer? {
        guard
            let layerClass = NSClassFromString("CABackdropLayer") as? CALayer.Type,
            NSClassFromString("CAFilter") != nil
        else { return nil }
        let layer = layerClass.init()
        layer.setValue(true, forKey: "windowServerAware")
        layer.setValue(true, forKey: "enabled")
        layer.setValue(UUID().uuidString, forKey: "groupName")
        return layer
    }

    private static func makeFilter(_ type: String) -> NSObject? {
        guard let filterClass = NSClassFromString("CAFilter") as AnyObject? else { return nil }
        let selector = NSSelectorFromString("filterWithType:")
        guard filterClass.responds(to: selector) else { return nil }
        return filterClass.perform(selector, with: type)?.takeUnretainedValue() as? NSObject
    }

    /// A tile of random noise. Large enough that the repeat isn't noticeable.
    private static let grainImage: NSImage = {
        let size = 256
        var generator = SystemRandomNumberGenerator()
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let value = UInt8.random(in: 0...255, using: &generator)
            let alpha = UInt8.random(in: 20...110, using: &generator)
            // Premultiplied RGBA.
            let premultiplied = UInt8(Int(value) * Int(alpha) / 255)
            pixels[i] = premultiplied
            pixels[i + 1] = premultiplied
            pixels[i + 2] = premultiplied
            pixels[i + 3] = alpha
        }
        let image = pixels.withUnsafeMutableBytes { buffer -> CGImage? in
            let context = CGContext(
                data: buffer.baseAddress,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            return context?.makeImage()
        }
        guard let image else { return NSImage(size: NSSize(width: 1, height: 1)) }
        // Draw at half size so the grain is fine on Retina displays.
        return NSImage(cgImage: image, size: NSSize(width: size / 2, height: size / 2))
    }()
}
