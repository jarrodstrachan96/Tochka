import CoreGraphics

/// Whether a display's menu bar is being blurred, and if not, why. Shown in Settings
/// so it's clear what's stopping the menu bar blur.
public enum MenuBarBlurState: Equatable, Sendable {
    case blurring
    case focusOff
    case paused(appName: String)
    case displayOff
    case peeking
    case fullScreen
    /// The menu bar is hidden automatically, or the display has no menu bar of its own.
    case noMenuBar
    case pointerOver
    /// Windows at menu level are on screen, from these apps. `windows` describes them
    /// (size, position, level), to help pin down what they are.
    case menuOpen(apps: [String], windows: [String] = [])

    public var isBlurring: Bool { self == .blurring }

    public var title: String {
        switch self {
        case .blurring: "Blurring the menu bar"
        case .focusOff: "Not blurring: focus is off"
        case .paused(let app): "Not blurring: paused while \(app) is in front"
        case .displayOff: "Not blurring: focus is off on this display"
        case .peeking: "Not blurring: peeking"
        case .fullScreen: "Not blurring: a fullscreen app is showing"
        case .noMenuBar: "Not blurring: there's no menu bar to blur"
        case .pointerOver: "Sharp while the pointer is over it"
        case .menuOpen(let apps, _): "Kept sharp by \(Self.list(apps))"
        }
    }

    public var detail: String? {
        switch self {
        case .blurring, .focusOff, .displayOff:
            nil
        case .paused:
            "That app is on your Never blur list, so Tochka pauses while it's in front."
        case .peeking:
            "The blur comes back when the peek ends."
        case .fullScreen:
            "macOS hides the menu bar in fullscreen apps."
        case .noMenuBar:
            "Either \u{201C}Automatically hide and show the menu bar\u{201D} is set to Always in System Settings \u{2192} Control Center, or this display has no menu bar of its own (\u{201C}Displays have separate Spaces\u{201D} is off in Desktop & Dock)."
        case .pointerOver:
            "It blurs again when you move the pointer away."
        case .menuOpen(let apps, let windows):
            "The menu bar stays sharp while a menu or menu bar popover is open, and \(Self.list(apps)) has a window that looks like one. If no menu is open, that app is what's preventing the blur."
                + (windows.isEmpty ? "" : " Window: " + windows.joined(separator: "; ") + ".")
        }
    }

    private static func list(_ apps: [String]) -> String {
        switch apps.count {
        case 0: "an open menu"
        case 1: apps[0]
        case 2: "\(apps[0]) and \(apps[1])"
        default: apps.dropLast().joined(separator: ", ") + " and " + apps.last!
        }
    }
}

/// Pure helpers for blurring the menu bar.
public enum MenuBarLayout {
    /// The menu bar's strip at the top of a screen, in Cocoa coordinates (bottom-left
    /// origin), or nil when the screen shows no menu bar (hidden automatically, or a
    /// secondary display without one).
    public static func strip(screenFrame: CGRect, visibleFrame: CGRect) -> CGRect? {
        let height = screenFrame.maxY - visibleFrame.maxY
        guard height >= 10, height <= 80 else { return nil }
        return CGRect(x: screenFrame.minX, y: screenFrame.maxY - height, width: screenFrame.width, height: height)
    }

    /// How far the strip's window reaches below the menu bar. Only the menu bar part is
    /// shown, but blurring the area below too makes the bottom edge blend into the main
    /// blur, instead of fading to black at the window's edge.
    public static let blendDepth: CGFloat = 96

    /// How far the strip's blur fades out below the menu bar.
    public static let featherDepth: CGFloat = 20

    /// The band below the menu bar the feather covers, in CoreGraphics coordinates
    /// (top-left origin), given the screen's CoreGraphics frame and the menu bar height.
    public static func featherZone(screen: CGRect, menuBarHeight: CGFloat) -> CGRect {
        CGRect(x: screen.minX, y: screen.minY + menuBarHeight, width: screen.width, height: featherDepth)
    }

    /// The parts of sharp windows the feather would cover, so they can be cut out of it
    /// and stay crisp.
    public static func featherHoles(sharpWindows: [CGRect], zone: CGRect) -> [CGRect] {
        sharpWindows
            .map { $0.intersection(zone) }
            .filter { !$0.isNull && $0.width >= 1 && $0.height >= 1 }
    }

    /// The strip's window frame: the menu bar plus `blendDepth` below it.
    public static func windowFrame(for strip: CGRect) -> CGRect {
        CGRect(x: strip.minX, y: strip.minY - blendDepth, width: strip.width, height: strip.height + blendDepth)
    }

    /// Whether the pointer is over the strip. The top edge counts, since the pointer
    /// rests there when pushed against the top of the screen.
    public static func isPointer(_ point: CGPoint, over strip: CGRect) -> Bool {
        point.x >= strip.minX && point.x < strip.maxX && point.y >= strip.minY && point.y <= strip.maxY
    }

    /// Whether a window is an open menu or menu bar popover (status bar to pop-up menu
    /// levels), which keeps the menu bar sharp while you use it. Windows that sit inside
    /// a menu bar are its icons, not menus: on some Macs, Control Center draws the
    /// system icons (Wi-Fi, battery, clock) as their own windows at the status bar level.
    /// `menuBars` are the menu bar strips in CoreGraphics coordinates (top-left origin).
    public static func isMenu(layer: Int, frame: CGRect, alpha: Double = 1, menuBars: [CGRect] = []) -> Bool {
        guard (25...101).contains(layer), alpha > 0, frame.width > 4, frame.height > 4 else { return false }
        let insideMenuBar = menuBars.contains { bar in
            frame.intersects(bar) && frame.minY >= bar.minY - 1 && frame.maxY <= bar.maxY + 1
        }
        return !insideMenuBar
    }
}

/// Pure helpers for the Mission Control hover blur.
public enum MissionControlLayout {
    /// The Space a thumbnail belongs to, from Mission Control's identifiers such as
    /// "com.apple.mail.space.1". Nil if the identifier doesn't carry one.
    public static func spaceID(fromThumbnailIdentifier identifier: String) -> UInt64? {
        guard let range = identifier.range(of: ".space.", options: .backwards) else { return nil }
        return UInt64(identifier[range.upperBound...])
    }

    /// Whether a thumbnail is one you can see: Mission Control also lists windows from
    /// other Spaces (such as a fullscreen app's) with invisible frames behind the real
    /// thumbnails. Thumbnails without a Space, or when Spaces can't be read, are kept.
    public static func isVisibleThumbnail(identifier: String, currentSpaces: Set<UInt64>) -> Bool {
        guard !currentSpaces.isEmpty, let space = spaceID(fromThumbnailIdentifier: identifier) else { return true }
        return currentSpaces.contains(space)
    }

    /// The thumbnail under `point`; the smallest one if several overlap.
    public static func hoveredThumbnail(at point: CGPoint, in thumbnails: [CGRect]) -> CGRect? {
        thumbnails.filter { $0.contains(point) }.min { $0.area < $1.area }
    }

    /// Rectangles to keep sharp on `screen`, clipped to it: the hovered thumbnail, the
    /// thumbnails of the windows Tochka was keeping sharp, and areas like the Spaces bar.
    /// Duplicates are dropped; overlapping rectangles are fine (the mask unions them).
    public static func sharpRects(
        hovered: CGRect?,
        thumbnails: [UInt32: CGRect] = [:],
        focusedWindows: Set<UInt32> = [],
        alwaysSharp: [CGRect],
        on screen: CGRect
    ) -> [CGRect] {
        let focused = focusedWindows.sorted().compactMap { thumbnails[$0] }
        var result: [CGRect] = []
        for rect in [hovered].compactMap({ $0 }) + focused + alwaysSharp {
            let clipped = rect.intersection(screen)
            guard !clipped.isNull, clipped.width >= 2, clipped.height >= 2, !result.contains(clipped) else { continue }
            result.append(clipped)
        }
        return result
    }
}
