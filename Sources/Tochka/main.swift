import AppKit

#if DEBUG
/// Renders README screenshots once launched, then quits (see ScreenshotRenderer).
final class ScreenshotDelegate: NSObject, NSApplicationDelegate {
    let folder: URL
    init(folder: URL) { self.folder = folder }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            ScreenshotRenderer.run(outputFolder: folder)
        }
        exit(0)
    }
}

/// Reports itself active so controls draw in their accent colours while rendering in
/// the background (macOS won't let a background app activate itself).
final class ScreenshotApplication: NSApplication {
    override var isActive: Bool { true }
}

if let folder = ProcessInfo.processInfo.environment["TOCHKA_RENDER_SCREENSHOTS"] {
    let renderApp = ScreenshotApplication.shared
    let renderer = ScreenshotDelegate(folder: URL(fileURLWithPath: folder))
    renderApp.delegate = renderer
    renderApp.setActivationPolicy(.regular)
    renderApp.run()
}
#endif

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
