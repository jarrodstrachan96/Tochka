// Builds the README images in docs/images: the banner, the before/after illustration,
// the animated demo and framed Settings screenshots.
//
//   swift scripts/readme-art.swift <repo root> <folder of raw screenshots>
//
// The raw screenshots come from the app's debug render mode; scripts/readme-art.sh runs both.
// The desktop scenes are drawn illustrations: the blur on them is a Gaussian blur, dark tint
// and grain matching Tochka's default look, not a screen capture.

import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let rawShots = URL(fileURLWithPath: CommandLine.arguments[2])
let out = root.appendingPathComponent("docs/images")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let ciContext = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])

// MARK: - Drawing helpers

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let accent = color(0x3D6BFF)

/// Draws into a new image using top-left, y-down coordinates in points; `scale` pixels per point.
func render(_ width: CGFloat, _ height: CGFloat, scale: CGFloat = 2, _ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(
        data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.translateBy(x: 0, y: height * scale)
    ctx.scaleBy(x: scale, y: -scale)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    draw(ctx)
    NSGraphicsContext.restoreGraphicsState()
    return ctx.makeImage()!
}

func savePNG(_ image: CGImage, _ name: String) {
    let url = out.appendingPathComponent(name)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
    print("wrote docs/images/\(name)")
}

func roundedRect(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fill(_ ctx: CGContext, _ path: CGPath, _ c: NSColor) {
    ctx.addPath(path)
    ctx.setFillColor(c.cgColor)
    ctx.fillPath()
}

func linearGradient(_ ctx: CGContext, _ rect: CGRect, _ colors: [NSColor], from: CGPoint, to: CGPoint) {
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors.map(\.cgColor) as CFArray, locations: nil)!
    ctx.saveGState()
    ctx.clip(to: rect)
    ctx.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

func radialGlow(_ ctx: CGContext, center: CGPoint, radius: CGFloat, _ c: NSColor) {
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                              colors: [c.cgColor, c.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}

func text(_ string: String, at point: CGPoint, size: CGFloat, weight: NSFont.Weight = .regular, color c: NSColor,
          rounded: Bool = false, kern: CGFloat = 0) {
    var font = NSFont.systemFont(ofSize: size, weight: weight)
    if rounded, let descriptor = font.fontDescriptor.withDesign(.rounded) {
        font = NSFont(descriptor: descriptor, size: size) ?? font
    }
    NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: c, .kern: kern]).draw(at: point)
}

func textWidth(_ string: String, size: CGFloat, weight: NSFont.Weight = .regular) -> CGFloat {
    NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).size().width
}

func drawImage(_ ctx: CGContext, _ image: CGImage, in rect: CGRect) {
    // CGContext draws images bottom-up; flip locally since the context is y-down.
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.maxY)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
    ctx.restoreGState()
}

func loadImage(_ url: URL) -> CGImage {
    let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(source, 0, nil)!
}

let appIcon = loadImage(root.appendingPathComponent("Design/Icon/png/AppIcon-1024.png"))
let menuBarMark: NSImage = {
    let image = NSImage(contentsOf: root.appendingPathComponent("Resources/MenuBarIcon.pdf"))!
    image.isTemplate = false
    return image
}()

// MARK: - The desktop scene

/// A stylised macOS desktop at 800×500 points.
let sceneSize = CGSize(width: 800, height: 500)

enum WindowKind { case editor, browser, chat, music }

struct SceneWindow {
    var kind: WindowKind
    var frame: CGRect
}

let sceneWindows: [SceneWindow] = [  // back to front
    SceneWindow(kind: .music, frame: CGRect(x: 560, y: 300, width: 200, height: 150)),
    SceneWindow(kind: .chat, frame: CGRect(x: 36, y: 250, width: 250, height: 200)),
    SceneWindow(kind: .browser, frame: CGRect(x: 380, y: 52, width: 380, height: 270)),
    SceneWindow(kind: .editor, frame: CGRect(x: 120, y: 82, width: 380, height: 280)),
]

func drawWallpaper(_ ctx: CGContext) {
    let rect = CGRect(origin: .zero, size: sceneSize)
    linearGradient(ctx, rect, [color(0x0B1430), color(0x1F2F7A), color(0x5B3C9E)], from: .zero, to: CGPoint(x: 800, y: 500))
    radialGlow(ctx, center: CGPoint(x: 640, y: 120), radius: 340, color(0x3D6BFF, 0.55))
    radialGlow(ctx, center: CGPoint(x: 120, y: 440), radius: 320, color(0xFF7A59, 0.35))
    radialGlow(ctx, center: CGPoint(x: 420, y: 300), radius: 260, color(0x2EC5CE, 0.22))
}

func drawWindow(_ ctx: CGContext, _ window: SceneWindow) {
    let f = window.frame
    let shape = roundedRect(f, 12)
    let dark = window.kind == .editor || window.kind == .music

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 34, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    fill(ctx, shape, dark ? color(0x1C1D23) : color(0xFBFBFD))
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    // Title bar.
    fill(ctx, CGPath(rect: CGRect(x: f.minX, y: f.minY, width: f.width, height: 28), transform: nil),
         dark ? color(0x26272E) : color(0xEFEFF3))
    for (index, hex) in [UInt32(0xFF5F57), 0xFEBC2E, 0x28C840].enumerated() {
        fill(ctx, CGPath(ellipseIn: CGRect(x: f.minX + 12 + CGFloat(index) * 16, y: f.minY + 9, width: 10, height: 10), transform: nil), color(hex))
    }
    let body = CGRect(x: f.minX, y: f.minY + 28, width: f.width, height: f.height - 28)
    switch window.kind {
    case .editor: drawEditor(ctx, body)
    case .browser: drawBrowser(ctx, body)
    case .chat: drawChat(ctx, body)
    case .music: drawMusic(ctx, body)
    }
    ctx.restoreGState()

    ctx.addPath(shape)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(dark ? 0.12 : 0.6).cgColor)
    ctx.setLineWidth(1)
    ctx.strokePath()
}

func bar(_ ctx: CGContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
    fill(ctx, roundedRect(CGRect(x: x, y: y, width: w, height: h), h / 2), c)
}

func drawEditor(_ ctx: CGContext, _ r: CGRect) {
    fill(ctx, CGPath(rect: CGRect(x: r.minX, y: r.minY, width: 70, height: r.height), transform: nil), color(0x202128))
    for i in 0..<6 { bar(ctx, r.minX + 12, r.minY + 16 + CGFloat(i) * 18, CGFloat([40, 32, 46, 28, 38, 34][i]), 6, color(0x5A5D6B)) }
    let palette: [UInt32] = [0xC678DD, 0x61AFEF, 0x98C379, 0xE5C07B, 0x7F848E, 0xE06C75, 0x56B6C2]
    var y = r.minY + 16
    let lines: [[(CGFloat, Int)]] = [
        [(46, 0), (90, 1)], [(20, 4)], [(30, 0), (60, 1), (80, 3)], [(24, 4), (110, 2)], [(24, 4), (70, 5), (40, 6)],
        [(24, 4), (130, 2)], [(30, 0)], [], [(46, 0), (76, 1), (36, 3)], [(24, 4), (90, 2), (50, 6)], [(24, 4), (60, 5)],
        [(30, 0)], [(20, 4), (140, 2)],
    ]
    for (index, line) in lines.enumerated() {
        text("\(index + 1)", at: CGPoint(x: r.minX + 80, y: y - 3.5), size: 8, color: color(0x4B4E5A))
        var x = r.minX + 100
        for (width, colorIndex) in line {
            bar(ctx, x, y, width, 6, color(palette[colorIndex], 0.9))
            x += width + 6
        }
        y += 17
    }
}

func drawBrowser(_ ctx: CGContext, _ r: CGRect) {
    bar(ctx, r.minX + 80, r.minY - 21, r.width - 160, 14, color(0xDCDDE3))
    var hero = CGRect(x: r.minX + 16, y: r.minY + 14, width: r.width - 32, height: 92)
    ctx.saveGState()
    ctx.addPath(roundedRect(hero, 8))
    ctx.clip()
    linearGradient(ctx, hero, [color(0xFF9A3C), color(0xFF5F8F), color(0x7B61FF)], from: hero.origin, to: CGPoint(x: hero.maxX, y: hero.maxY))
    ctx.restoreGState()
    hero = hero.offsetBy(dx: 0, dy: hero.height + 14)
    bar(ctx, r.minX + 16, hero.minY, 180, 10, color(0x2B2D35))
    for i in 0..<4 { bar(ctx, r.minX + 16, hero.minY + 20 + CGFloat(i) * 13, [r.width - 40, r.width - 70, r.width - 50, 140][i], 6, color(0xC9CBD3)) }
    for i in 0..<3 {
        let card = CGRect(x: r.minX + 16 + CGFloat(i) * ((r.width - 24) / 3), y: hero.minY + 76, width: (r.width - 48) / 3, height: 40)
        fill(ctx, roundedRect(card, 6), color([0xE8EDFF, 0xFFEEDC, 0xE3F7EE][i]))
    }
}

func drawChat(_ ctx: CGContext, _ r: CGRect) {
    fill(ctx, CGPath(rect: CGRect(x: r.minX, y: r.minY, width: 70, height: r.height), transform: nil), color(0xF1F1F5))
    for i in 0..<4 {
        fill(ctx, CGPath(ellipseIn: CGRect(x: r.minX + 10, y: r.minY + 12 + CGFloat(i) * 34, width: 20, height: 20), transform: nil),
             color([0x7B61FF, 0x2EC5CE, 0xFF9A3C, 0xFF5F8F][i]))
        bar(ctx, r.minX + 36, r.minY + 19 + CGFloat(i) * 34, 26, 6, color(0xC9CBD3))
    }
    let bubbles: [(Bool, CGFloat)] = [(false, 110), (true, 90), (false, 130), (true, 70), (true, 100)]
    var y = r.minY + 14
    for (mine, width) in bubbles {
        let x = mine ? r.maxX - 12 - width : r.minX + 82
        fill(ctx, roundedRect(CGRect(x: x, y: y, width: width, height: 22), 11), mine ? accent : color(0xE6E6EB))
        y += 30
    }
}

func drawMusic(_ ctx: CGContext, _ r: CGRect) {
    let art = CGRect(x: r.minX + 14, y: r.minY + 14, width: 66, height: 66)
    ctx.saveGState()
    ctx.addPath(roundedRect(art, 8))
    ctx.clip()
    linearGradient(ctx, art, [color(0x2EC5CE), color(0x7B61FF)], from: art.origin, to: CGPoint(x: art.maxX, y: art.maxY))
    ctx.restoreGState()
    bar(ctx, art.maxX + 12, art.minY + 12, 80, 8, color(0xE8E8EE))
    bar(ctx, art.maxX + 12, art.minY + 28, 56, 6, color(0x6E7180))
    bar(ctx, r.minX + 14, art.maxY + 14, r.width - 28, 4, color(0x3A3C46))
    bar(ctx, r.minX + 14, art.maxY + 14, (r.width - 28) * 0.4, 4, color(0xE8E8EE))
}

func drawMenuBar(_ ctx: CGContext) {
    fill(ctx, CGPath(rect: CGRect(x: 0, y: 0, width: sceneSize.width, height: 20), transform: nil), NSColor.black.withAlphaComponent(0.18))
    var x: CGFloat = 14
    for (index, item) in ["Code", "File", "Edit", "View", "Window"].enumerated() {
        text(item, at: CGPoint(x: x, y: 3.5), size: 10, weight: index == 0 ? .bold : .medium, color: .white)
        x += textWidth(item, size: 10, weight: index == 0 ? .bold : .medium) + 14
    }
    text("Fri 9:41", at: CGPoint(x: sceneSize.width - 56, y: 3.5), size: 10, weight: .medium, color: .white)
    // Tochka's menu bar icon, highlighted.
    fill(ctx, roundedRect(CGRect(x: sceneSize.width - 86, y: 2, width: 22, height: 16), 5), NSColor.white.withAlphaComponent(0.22))
    let mark = menuBarMark.tinted(.white)
    mark.draw(in: CGRect(x: sceneSize.width - 82, y: 3, width: 14, height: 14))
}

func drawDock(_ ctx: CGContext) {
    let dock = CGRect(x: 268, y: 462, width: 264, height: 32)
    fill(ctx, roundedRect(dock, 12), NSColor.white.withAlphaComponent(0.2))
    ctx.addPath(roundedRect(dock, 12))
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.3).cgColor)
    ctx.strokePath()
    let colors: [UInt32] = [0x3D6BFF, 0x2EC5CE, 0xFF9A3C, 0x28C840, 0xFF5F8F, 0x7B61FF, 0xFEBC2E, 0x9AA0AE]
    for (index, hex) in colors.enumerated() {
        let tile = CGRect(x: dock.minX + 8 + CGFloat(index) * 31.5, y: dock.minY + 4, width: 24, height: 24)
        ctx.saveGState()
        ctx.addPath(roundedRect(tile, 6))
        ctx.clip()
        linearGradient(ctx, tile, [color(hex), color(hex).blended(withFraction: 0.35, of: .black)!], from: tile.origin, to: CGPoint(x: tile.minX, y: tile.maxY))
        ctx.restoreGState()
    }
}

extension NSImage {
    func tinted(_ c: NSColor) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            self.draw(in: rect)
            c.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }
}

/// Wallpaper plus every window except `focused`, in z-order.
func backgroundLayer(order: [Int], focused: Int?) -> CGImage {
    render(sceneSize.width, sceneSize.height) { ctx in
        drawWallpaper(ctx)
        for index in order where index != focused { drawWindow(ctx, sceneWindows[index]) }
    }
}

/// Tochka's default look: Gaussian blur, 15% dark tint and light grain.
func blurred(_ image: CGImage, radius: CGFloat = 26) -> CGImage {
    let input = CIImage(cgImage: image)
    let blur = input.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: input.extent)
    let tint = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0.15)).cropped(to: input.extent)
    // Grey noise at low opacity, like the overlay's grain layer.
    let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!.cropped(to: input.extent)
        .applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0.03),
        ])
        .premultiplyingAlpha()
    let result = noise.composited(over: tint.composited(over: blur))
    return ciContext.createCGImage(result, from: input.extent)!
}

struct Overlay {
    var caption: String?
    var keys: [String] = []
    var cursor: CGPoint?
    var clickRing: CGFloat = 0
}

/// The full desktop: `blur` fades Tochka's overlay in (0…1) beneath the focused window.
func scene(order: [Int], focused: Int?, blur: CGFloat, overlay: Overlay = Overlay(), scale: CGFloat = 2,
           cache: inout [String: CGImage]) -> CGImage {
    let key = "\(order)-\(focused ?? -1)"
    let background = cache["bg-\(key)"] ?? backgroundLayer(order: order, focused: focused)
    cache["bg-\(key)"] = background
    var blurredBackground: CGImage?
    if blur > 0 {
        blurredBackground = cache["blur-\(key)"] ?? blurred(background)
        cache["blur-\(key)"] = blurredBackground
    }
    return render(sceneSize.width, sceneSize.height, scale: scale) { ctx in
        let full = CGRect(origin: .zero, size: sceneSize)
        drawImage(ctx, background, in: full)
        if let blurredBackground {
            ctx.setAlpha(blur)
            drawImage(ctx, blurredBackground, in: full)
            ctx.setAlpha(1)
        }
        if let focused { drawWindow(ctx, sceneWindows[focused]) }
        drawMenuBar(ctx)
        drawDock(ctx)
        drawOverlay(ctx, overlay)
    }
}

func drawOverlay(_ ctx: CGContext, _ overlay: Overlay) {
    if let caption = overlay.caption {
        let size: CGFloat = 15
        let keyWidths = overlay.keys.map { max(26, textWidth($0, size: 13, weight: .semibold) + 14) }
        let width = textWidth(caption, size: size, weight: .semibold) + keyWidths.reduce(0) { $0 + $1 + 6 } + 36
        let pill = CGRect(x: (sceneSize.width - width) / 2, y: 412, width: width, height: 36)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 18, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        fill(ctx, roundedRect(pill, 18), color(0x111522, 0.88))
        ctx.restoreGState()
        var x = pill.minX + 18
        for (key, width) in zip(overlay.keys, keyWidths) {
            let cap = CGRect(x: x, y: pill.minY + 6, width: width, height: 24)
            fill(ctx, roundedRect(cap, 6), NSColor.white.withAlphaComponent(0.16))
            text(key, at: CGPoint(x: cap.midX - textWidth(key, size: 13, weight: .semibold) / 2, y: cap.minY + 3.5), size: 13, weight: .semibold, color: .white)
            x += width + 6
        }
        text(caption, at: CGPoint(x: x, y: pill.minY + 8), size: size, weight: .semibold, color: .white)
    }
    if let cursor = overlay.cursor {
        if overlay.clickRing > 0 {
            let radius = 6 + overlay.clickRing * 16
            ctx.addEllipse(in: CGRect(x: cursor.x - radius, y: cursor.y - radius, width: radius * 2, height: radius * 2))
            ctx.setStrokeColor(accent.withAlphaComponent(1 - overlay.clickRing).cgColor)
            ctx.setLineWidth(2.5)
            ctx.strokePath()
        }
        drawCursor(ctx, at: cursor)
    }
}

func drawCursor(_ ctx: CGContext, at p: CGPoint) {
    let path = CGMutablePath()
    let points: [CGPoint] = [(0, 0), (0, 17), (4.2, 13.2), (7, 19.4), (9.8, 18.2), (7.1, 12.1), (12.6, 12.1)].map { CGPoint(x: p.x + $0.0, y: p.y + $0.1) }
    path.addLines(between: points)
    path.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 3, color: NSColor.black.withAlphaComponent(0.4).cgColor)
    fill(ctx, path, .black)
    ctx.restoreGState()
    ctx.addPath(path)
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(1.4)
    ctx.setLineJoin(.round)
    ctx.strokePath()
}

var cache: [String: CGImage] = [:]
let editor = 3, browser = 2
let baseOrder = [0, 1, 2, 3]
let browserFrontOrder = [0, 1, 3, 2]

// MARK: - Before / after

do {
    let before = scene(order: baseOrder, focused: editor, blur: 0, cache: &cache)
    let after = scene(order: baseOrder, focused: editor, blur: 1, cache: &cache)
    let splitX: CGFloat = 310 // through the middle of the focused window
    let split = render(sceneSize.width, sceneSize.height) { ctx in
        let full = CGRect(origin: .zero, size: sceneSize)
        drawImage(ctx, after, in: full)
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 0, width: splitX, height: sceneSize.height))
        drawImage(ctx, before, in: full)
        ctx.restoreGState()
        fill(ctx, CGPath(rect: CGRect(x: splitX - 1, y: 0, width: 2, height: sceneSize.height), transform: nil), .white)
        let knob = CGRect(x: splitX - 14, y: 236, width: 28, height: 28)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 8, color: NSColor.black.withAlphaComponent(0.4).cgColor)
        fill(ctx, CGPath(ellipseIn: knob, transform: nil), .white)
        ctx.restoreGState()
        text("‹ ›", at: CGPoint(x: knob.minX + 6.5, y: knob.minY + 4.5), size: 14, weight: .bold, color: accent)
        for (label, x) in [("Without Tochka", CGFloat(20)), ("With Tochka", sceneSize.width - 20 - textWidth("With Tochka", size: 12, weight: .semibold) - 20)] {
            let pill = CGRect(x: x, y: 30, width: textWidth(label, size: 12, weight: .semibold) + 20, height: 24)
            fill(ctx, roundedRect(pill, 12), color(0x111522, 0.8))
            text(label, at: CGPoint(x: pill.minX + 10, y: pill.minY + 4.5), size: 12, weight: .semibold, color: .white)
        }
    }
    savePNG(rounded(split, radius: 14), "before-after.png")
}

/// Rounds an image's corners (transparent outside).
func rounded(_ image: CGImage, radius: CGFloat) -> CGImage {
    let size = CGSize(width: CGFloat(image.width) / 2, height: CGFloat(image.height) / 2)
    return render(size.width, size.height) { ctx in
        ctx.addPath(roundedRect(CGRect(origin: .zero, size: size), radius))
        ctx.clip()
        drawImage(ctx, image, in: CGRect(origin: .zero, size: size))
    }
}

// MARK: - Banner

do {
    let size = CGSize(width: 880, height: 300)
    let thumb = scene(order: baseOrder, focused: editor, blur: 1, cache: &cache)
    let banner = render(size.width, size.height) { ctx in
        let rect = CGRect(origin: .zero, size: size)
        ctx.addPath(roundedRect(rect, 24))
        ctx.clip()
        linearGradient(ctx, rect, [color(0x0A0F22), color(0x131C46), color(0x1E2D78)], from: .zero, to: CGPoint(x: size.width, y: size.height))
        radialGlow(ctx, center: CGPoint(x: 700, y: 60), radius: 360, color(0x3D6BFF, 0.5))
        radialGlow(ctx, center: CGPoint(x: 120, y: 300), radius: 260, color(0x7B61FF, 0.25))

        // Desktop preview on the right, tilted slightly.
        ctx.saveGState()
        ctx.translateBy(x: 600, y: 160)
        ctx.rotate(by: -0.06)
        let preview = CGRect(x: -210, y: -131, width: 420, height: 262)
        ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: NSColor.black.withAlphaComponent(0.55).cgColor)
        fill(ctx, roundedRect(preview, 14), .black)
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.addPath(roundedRect(preview, 14))
        ctx.clip()
        drawImage(ctx, thumb, in: preview)
        ctx.restoreGState()

        drawImage(ctx, appIcon, in: CGRect(x: 40, y: 58, width: 88, height: 88))
        text("Tochka", at: CGPoint(x: 140, y: 64), size: 54, weight: .bold, color: .white, rounded: true, kern: -0.5)
        text("Blur everything except the window", at: CGPoint(x: 44, y: 160), size: 21, weight: .medium, color: NSColor.white.withAlphaComponent(0.92))
        text("you're working in.", at: CGPoint(x: 44, y: 187), size: 21, weight: .medium, color: NSColor.white.withAlphaComponent(0.92))
        var x: CGFloat = 44
        for label in ["macOS 26", "Native Swift", "No permissions needed"] {
            let width = textWidth(label, size: 12, weight: .semibold) + 22
            let pill = CGRect(x: x, y: 234, width: width, height: 26)
            fill(ctx, roundedRect(pill, 13), NSColor.white.withAlphaComponent(0.12))
            ctx.addPath(roundedRect(pill, 13))
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
            ctx.strokePath()
            text(label, at: CGPoint(x: pill.minX + 11, y: pill.minY + 5.5), size: 12, weight: .semibold, color: .white)
            x += width + 8
        }
    }
    savePNG(banner, "banner.png")
}

// MARK: - Animated demo

do {
    struct Frame { var image: CGImage; var delay: Double }
    var frames: [Frame] = []
    let demoScale: CGFloat = 1.0 // 800×500 px keeps the GIF small
    let rest = CGPoint(x: 300, y: 230)

    func add(_ order: [Int], _ focused: Int?, blur: CGFloat, _ overlay: Overlay, delay: Double) {
        frames.append(Frame(image: scene(order: order, focused: focused, blur: blur, overlay: overlay, scale: demoScale, cache: &cache), delay: delay))
    }
    func wiggle(_ order: [Int], _ focused: Int?, blur: CGFloat, caption: String, keys: [String] = []) {
        for step in 0..<10 {
            let x = rest.x + (step % 2 == 0 ? -38 : 38) * (step == 0 || step == 9 ? 0.5 : 1)
            add(order, focused, blur: blur, Overlay(caption: caption, keys: keys, cursor: CGPoint(x: x, y: rest.y + CGFloat(step % 3) * 3)), delay: 0.06)
        }
    }
    func fade(_ order: [Int], _ focused: Int?, from: CGFloat, to: CGFloat, caption: String?, keys: [String] = [], cursor: CGPoint) {
        for step in 1...6 {
            let t = CGFloat(step) / 6
            add(order, focused, blur: from + (to - from) * t, Overlay(caption: caption, keys: keys, cursor: cursor), delay: 0.05)
        }
    }

    // Focus off.
    add(baseOrder, editor, blur: 0, Overlay(caption: "Shake the pointer to turn focus on", cursor: rest), delay: 1.2)
    wiggle(baseOrder, editor, blur: 0, caption: "Shake the pointer to turn focus on")
    fade(baseOrder, editor, from: 0, to: 1, caption: "Everything except your window is blurred", cursor: rest)
    add(baseOrder, editor, blur: 1, Overlay(caption: "Everything except your window is blurred", cursor: rest), delay: 1.8)

    // Click the browser.
    let target = CGPoint(x: 640, y: 200)
    for step in 1...8 {
        let t = CGFloat(step) / 8
        let eased = t * t * (3 - 2 * t)
        let p = CGPoint(x: rest.x + (target.x - rest.x) * eased, y: rest.y + (target.y - rest.y) * eased)
        add(baseOrder, editor, blur: 1, Overlay(caption: "Click any window to focus it", cursor: p), delay: 0.05)
    }
    for step in 1...5 {
        let ring = CGFloat(step) / 5
        add(browserFrontOrder, browser, blur: 1, Overlay(caption: "Click any window to focus it", cursor: target, clickRing: ring), delay: 0.05)
    }
    add(browserFrontOrder, browser, blur: 1, Overlay(caption: "Click any window to focus it", cursor: target), delay: 1.6)

    // Peek.
    wiggle(browserFrontOrder, browser, blur: 1, caption: "Hold Shift and shake to peek", keys: ["⇧"])
    fade(browserFrontOrder, browser, from: 1, to: 0, caption: "Hold Shift and shake to peek", keys: ["⇧"], cursor: rest)
    add(browserFrontOrder, browser, blur: 0, Overlay(caption: "Hold Shift and shake to peek", keys: ["⇧"], cursor: rest), delay: 1.4)
    fade(browserFrontOrder, browser, from: 0, to: 1, caption: "Hold Shift and shake to peek", keys: ["⇧"], cursor: rest)
    add(browserFrontOrder, browser, blur: 1, Overlay(caption: "Hold Option and shake for just this display", keys: ["⌥"], cursor: rest), delay: 1.8)

    // Off again.
    wiggle(browserFrontOrder, browser, blur: 1, caption: "Shake again to turn it off")
    fade(browserFrontOrder, browser, from: 1, to: 0, caption: "Shake again to turn it off", cursor: rest)
    add(browserFrontOrder, browser, blur: 0, Overlay(caption: "Shake again to turn it off", cursor: rest), delay: 1.2)

    let url = out.appendingPathComponent("demo.gif")
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    for frame in frames {
        CGImageDestinationAddImage(dest, frame.image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frame.delay]] as CFDictionary)
    }
    CGImageDestinationFinalize(dest)
    print("wrote docs/images/demo.gif (\(frames.count) frames)")
}

// MARK: - Framed screenshots

func framed(_ shot: CGImage, dark: Bool, shotScale: CGFloat = 1.8) -> CGImage {
    let shotSize = CGSize(width: CGFloat(shot.width) / shotScale, height: CGFloat(shot.height) / shotScale)
    let padding: CGFloat = 44
    let size = CGSize(width: shotSize.width + padding * 2, height: shotSize.height + padding * 2)
    return render(size.width, size.height) { ctx in
        let rect = CGRect(origin: .zero, size: size)
        ctx.addPath(roundedRect(rect, 20))
        ctx.clip()
        if dark {
            linearGradient(ctx, rect, [color(0x0A0F22), color(0x1A2660)], from: .zero, to: CGPoint(x: size.width, y: size.height))
            radialGlow(ctx, center: CGPoint(x: size.width * 0.8, y: 0), radius: size.width * 0.6, color(0x3D6BFF, 0.45))
        } else {
            linearGradient(ctx, rect, [color(0xE9EEFF), color(0xF6F1FF)], from: .zero, to: CGPoint(x: size.width, y: size.height))
            radialGlow(ctx, center: CGPoint(x: size.width * 0.8, y: 0), radius: size.width * 0.6, color(0x3D6BFF, 0.22))
        }
        let shotRect = CGRect(x: padding, y: padding, width: shotSize.width, height: shotSize.height)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 16), blur: 36, color: NSColor.black.withAlphaComponent(dark ? 0.6 : 0.25).cgColor)
        fill(ctx, roundedRect(shotRect.insetBy(dx: 2, dy: 2), 16), .black)
        ctx.restoreGState()
        drawImage(ctx, shot, in: shotRect)
    }
}

for name in ["settings-general", "settings-appearance", "settings-rules", "settings-controls", "menu-panel"] {
    for theme in ["light", "dark"] {
        let url = rawShots.appendingPathComponent("\(name)-\(theme).png")
        guard FileManager.default.fileExists(atPath: url.path) else { continue }
        savePNG(framed(loadImage(url), dark: theme == "dark"), "\(name)-\(theme).png")
    }
}
