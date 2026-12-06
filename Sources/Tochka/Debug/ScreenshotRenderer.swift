#if DEBUG
import AppKit
import SwiftUI
import TochkaCore

/// Renders the real Settings pages and menu panel to PNGs for the README, using demo
/// settings held in memory (the user's saved settings are never touched).
///
/// Run a debug build with `TOCHKA_RENDER_SCREENSHOTS=<folder>`; see scripts/readme-art.sh.
@MainActor
enum ScreenshotRenderer {
    static func run(outputFolder: URL) {
        try? FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)

        var settings = AppSettings()
        settings.ignoredApps = ["com.apple.finder", "com.apple.Music"]
        settings.appGroups = [AppGroup(name: "Writing", bundleIDs: ["com.apple.TextEdit", "com.apple.Safari"])]
        settings.peekCorners = [.bottomRight]
        let prefs = Preferences(unsaved: settings)
        let engine = FocusEngine(prefs: prefs, live: false)
        let updater = Updater(prefs: prefs) // never started, so it stays offline

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .aqua ? "light" : "dark"
            for tab in SettingsTab.allCases where tab != .about {
                let navigation = SettingsNavigation()
                navigation.tab = tab
                let view = SettingsView(prefs: prefs, engine: engine, updater: updater, navigation: navigation)
                let image = renderWindow(view, size: NSSize(width: 760, height: tab == .controls || tab == .general ? 700 : 560), appearance: appearance)
                write(image, to: outputFolder.appendingPathComponent("settings-\(tab.rawValue)-\(suffix).png"))
            }

            let context = MenuPanelContext(
                ignoreTarget: ("Safari", "com.apple.Safari"),
                displays: [.init(id: 1, name: "Built-in Retina Display"), .init(id: 2, name: "Studio Display")]
            )
            let panel = MenuPanel(engine: engine, prefs: prefs, updater: updater, context: context) { _ in }
                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 18))
            let image = renderView(panel, appearance: appearance)
            write(image, to: outputFolder.appendingPathComponent("menu-panel-\(suffix).png"))
        }
    }

    /// A titled window like the real Settings window, captured including its title bar.
    private static func renderWindow(_ view: some View, size: NSSize, appearance: NSAppearance.Name) -> NSBitmapImageRep {
        let window = ActiveLookingWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: appearance)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view.environment(\.controlActiveState, .key).environment(\.isRenderingScreenshot, true))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        return capture(window: window, view: host.superview ?? host)
    }

    private static func renderView(_ view: some View, appearance: NSAppearance.Name) -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view.environment(\.controlActiveState, .key).environment(\.isRenderingScreenshot, true))
        host.appearance = NSAppearance(named: appearance)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let window = ActiveLookingWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: appearance)
        window.isReleasedWhenClosed = false
        window.contentView = host
        return capture(window: window, view: host)
    }

    private typealias CreateImageFn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    /// `CGWindowListCreateImage` is hidden from the macOS 15+ SDK but still works, and an
    /// app may always capture its own windows without Screen Recording permission.
    private static let createImage: CreateImageFn? = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage")
        .map { unsafeBitCast($0, to: CreateImageFn.self) }

    private static func capture(window: NSWindow, view: NSView) -> NSBitmapImageRep {
        // Off to the side of every display, so nothing flashes on screen.
        window.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        NSApp.activate()
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        view.layoutSubtreeIfNeeded()
        view.display()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        defer { window.orderOut(nil) }

        let optionIncludingWindow: UInt32 = 1 << 3
        let boundsIgnoreFraming: UInt32 = 1 << 0
        let bestResolution: UInt32 = 1 << 3
        if let createImage,
           let image = createImage(.null, optionIncludingWindow, UInt32(window.windowNumber), boundsIgnoreFraming | bestResolution)?
               .takeRetainedValue() {
            return NSBitmapImageRep(cgImage: image)
        }
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    private static func write(_ rep: NSBitmapImageRep, to url: URL) {
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote \(url.path)")
    }
}

/// Draws its controls in the active (accent-coloured) style even though Tochka isn't
/// the active app while rendering.
/// macOS won't let a background app activate itself, so this window answers AppKit's
/// private "should I look active?" queries directly. Debug builds only.
private final class ActiveLookingWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    @objc func _hasActiveAppearance() -> Bool { true }
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
    @objc func _hasKeyAppearance() -> Bool { true }
    @objc func _hasMainAppearance() -> Bool { true }
    @objc func _hasActiveControls() -> Bool { true }
    // Stay where we're put rather than being pulled fully on screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
#endif
