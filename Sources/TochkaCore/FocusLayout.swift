import CoreGraphics

/// One on-screen window, as reported by the window server. Frames are in global
/// "CoreGraphics" coordinates (origin at the top-left of the primary display, y down).
public struct WindowInfo: Equatable, Sendable {
    public var id: UInt32
    public var pid: Int32
    public var layer: Int
    public var frame: CGRect
    public var alpha: Double

    public init(id: UInt32, pid: Int32, layer: Int = 0, frame: CGRect, alpha: Double = 1) {
        self.id = id
        self.pid = pid
        self.layer = layer
        self.frame = frame
        self.alpha = alpha
    }

    /// Ordinary app windows: normal level, visible, and big enough to be a real window
    /// (apps often keep tiny or transparent helper windows on screen).
    public var isRegularWindow: Bool {
        layer == 0 && alpha > 0.01 && frame.width >= 40 && frame.height >= 40
    }
}

public struct ScreenInfo: Equatable, Sendable {
    public var id: UInt32
    /// Screen bounds in global CoreGraphics coordinates.
    public var frame: CGRect

    public init(id: UInt32, frame: CGRect) {
        self.id = id
        self.frame = frame
    }
}

public enum HighlightMode: String, Codable, CaseIterable, Sendable {
    /// Each display keeps its own top window sharp.
    case perScreen
    /// Only the active window is sharp; other displays are fully blurred.
    case global
}

/// What one display's overlay should do: sit directly below `anchor` (or above every
/// normal window when nil) and cut `holes` for sharp windows further down the stack.
/// When `isFullScreen` is set, an app has taken the display over and there's no overlay.
public struct ScreenLayout: Equatable, Sendable {
    public var anchor: UInt32?
    /// Disjoint rectangles in global CoreGraphics coordinates.
    public var holes: [CGRect]
    public var isFullScreen: Bool

    public init(anchor: UInt32?, holes: [CGRect], isFullScreen: Bool = false) {
        self.anchor = anchor
        self.holes = holes
        self.isFullScreen = isFullScreen
    }
}

public enum FocusLayout {
    /// - Parameters:
    ///   - windows: on-screen windows ordered front to back, excluding Tochka's overlays.
    ///   - frontPID: process ID of the frontmost app.
    ///   - sharpPIDs: apps whose windows should never be blurred (ignored apps, the
    ///     front app's group, the front app itself when app-wide focus is on).
    ///   - fullScreenDisplays: displays macOS reports as showing a fullscreen Space.
    public static func compute(
        windows: [WindowInfo],
        screens: [ScreenInfo],
        frontPID: Int32?,
        sharpPIDs: Set<Int32>,
        mode: HighlightMode,
        fullScreenDisplays: Set<UInt32> = []
    ) -> [UInt32: ScreenLayout] {
        let focused = frontPID.flatMap { pid in
            windows.first { $0.pid == pid && $0.isRegularWindow }
        }

        var result: [UInt32: ScreenLayout] = [:]
        for screen in screens {
            let inFullScreenSpace = fullScreenDisplays.contains(screen.id)
            let owner = fullScreenOwner(of: screen, screens: screens, windows: windows, inFullScreenSpace: inFullScreenSpace)
            // Global mode still blurs another app's fullscreen display.
            if inFullScreenSpace || owner != nil, mode == .perScreen || owner == nil || owner == frontPID {
                result[screen.id] = ScreenLayout(anchor: nil, holes: [], isFullScreen: true)
                continue
            }
            let anchor = anchorWindow(on: screen, screens: screens, windows: windows, focused: focused, mode: mode)
            let holes = sharpHoles(on: screen, windows: windows, below: anchor, sharpPIDs: sharpPIDs)
            result[screen.id] = ScreenLayout(anchor: anchor?.id, holes: holes)
        }
        return result
    }

    static func anchorWindow(
        on screen: ScreenInfo,
        screens: [ScreenInfo],
        windows: [WindowInfo],
        focused: WindowInfo?,
        mode: HighlightMode
    ) -> WindowInfo? {
        switch mode {
        case .global:
            guard let focused, focused.frame.intersects(screen.frame) else { return nil }
            return focused
        case .perScreen:
            if let focused, homeScreen(of: focused, among: screens) == screen.id {
                return focused
            }
            return windows.first { $0.isRegularWindow && homeScreen(of: $0, among: screens) == screen.id }
        }
    }

    /// The app that has taken `screen` over, such as a fullscreen video. In a fullscreen
    /// Space that's the app on top. Otherwise it's an app whose window covers the whole
    /// display; apps often keep a separate toolbar window above the content, so every
    /// window of the topmost app is checked, not just the first.
    static func fullScreenOwner(
        of screen: ScreenInfo,
        screens: [ScreenInfo],
        windows: [WindowInfo],
        inFullScreenSpace: Bool = false
    ) -> Int32? {
        let onScreen = windows.filter { $0.isRegularWindow && homeScreen(of: $0, among: screens) == screen.id }
        guard let top = onScreen.first else { return nil }
        if inFullScreenSpace { return top.pid }
        let fullArea = screen.frame.insetBy(dx: 1, dy: 1)
        for window in onScreen {
            guard window.pid == top.pid else { break }
            if window.frame.contains(fullArea) { return top.pid }
        }
        return nil
    }

    /// The display showing most of the window. Uses visible area rather than the window's
    /// centre, which can be off every display when a window is dragged partly off screen.
    static func homeScreen(of window: WindowInfo, among screens: [ScreenInfo]) -> UInt32? {
        var best: (id: UInt32, area: CGFloat)?
        for screen in screens {
            let area = window.frame.intersection(screen.frame).area
            if area > 0, area > (best?.area ?? 0) {
                best = (screen.id, area)
            }
        }
        return best?.id
    }

    static func sharpHoles(
        on screen: ScreenInfo,
        windows: [WindowInfo],
        below anchor: WindowInfo?,
        sharpPIDs: Set<Int32>
    ) -> [CGRect] {
        guard !sharpPIDs.isEmpty else { return [] }

        // Only windows below the anchor sit under the overlay; everything above it is already sharp.
        let startIndex: Int
        if let anchor, let index = windows.firstIndex(where: { $0.id == anchor.id }) {
            startIndex = index + 1
        } else {
            startIndex = 0
        }

        var holes: [CGRect] = []
        var occluders: [CGRect] = []
        for window in windows[startIndex...] where window.layer == 0 {
            if window.isRegularWindow, sharpPIDs.contains(window.pid) {
                let visible = window.frame.intersection(screen.frame)
                if !visible.isNull, visible.area > 0 {
                    holes += Region.subtract(occluders, from: visible).filter { $0.width >= 2 && $0.height >= 2 }
                }
            }
            if window.alpha > 0.01 {
                occluders.append(window.frame)
            }
        }
        return holes
    }
}
