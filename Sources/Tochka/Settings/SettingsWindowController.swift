import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, appearance, rules, controls, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .rules: "Rules"
        case .controls: "Controls"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "paintpalette.fill"
        case .rules: "list.bullet.rectangle.fill"
        case .controls: "keyboard.fill"
        case .about: "info.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .appearance: .purple
        case .rules: .orange
        case .controls: .blue
        case .about: .indigo
        }
    }
}

@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var tab: SettingsTab = .general
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let navigation = SettingsNavigation()

    init(prefs: Preferences, engine: FocusEngine, updater: Updater) {
        // The window owns its size and SwiftUI just fills it; letting SwiftUI size the
        // window (NSHostingController sizing) can cause layout loops.
        let frame = NSRect(x: 0, y: 0, width: 760, height: 620)
        window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let host = NSHostingView(rootView: SettingsView(prefs: prefs, engine: engine, updater: updater, navigation: navigation))
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        host.frame = frame
        window.contentView = host
        window.title = "Tochka"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 680, height: 480)
        window.center()
        window.setFrameAutosaveName("TochkaSettings")
        super.init()
        window.delegate = self
    }

    func show(tab: SettingsTab? = nil) {
        if let tab { navigation.tab = tab }
        // Show in the Dock and app switcher while the window is open.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func toggle() {
        if window.isVisible, NSApp.isActive {
            window.performClose(nil)
        } else {
            show()
        }
    }

    func windowWillClose(_ notification: Notification) {
        // Back to a menu bar-only app.
        NSApp.setActivationPolicy(.accessory)
    }
}
