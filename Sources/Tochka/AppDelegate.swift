import AppKit
import Combine
import TochkaCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = Preferences.shared
    private var engine: FocusEngine!
    private var statusItem: StatusItemController!
    private var gestures: GestureMonitor!
    private var settingsWindow: SettingsWindowController!
    private var updater: Updater!
    private let missionControl = MissionControlMonitor()
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        engine = FocusEngine(prefs: prefs)
        restoreFocusAfterUpdate()
        updater = Updater(prefs: prefs)
        updater.willRelaunch = { [weak self] in
            guard let self else { return }
            UserDefaults.standard.set(self.engine.isAnyEnabled, forKey: Self.resumeFocusKey)
        }
        updater.start()
        settingsWindow = SettingsWindowController(prefs: prefs, engine: engine, updater: updater)
        statusItem = StatusItemController(engine: engine, prefs: prefs, updater: updater) { [weak self] tab in self?.settingsWindow.show(tab: tab) }
        gestures = GestureMonitor(engine: engine, prefs: prefs)
        gestures.start()

        HotKeyCenter.shared.onResume = { [weak self] in self?.registerHotKeys() }
        registerHotKeys()
        prefs.$settings
            .map(\.hotKeys)
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.registerHotKeys() } }
            .store(in: &cancellables)

        NSApp.mainMenu = Self.makeMainMenu()

        // Mission Control hover blur: runs only while enabled and Accessibility is allowed.
        missionControl.onChange = { [weak self] snapshot in self?.engine.showMissionControl(snapshot) }
        let access = AccessibilityAccess.shared
        prefs.$settings
            .map(\.missionControlHover)
            .removeDuplicates()
            .combineLatest(access.$isTrusted.removeDuplicates())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled, trusted in
                MainActor.assumeIsolated {
                    mcLog.notice("hover enabled=\(enabled) trusted=\(trusted)")
                    guard let self else { return }
                    if enabled, trusted {
                        self.missionControl.start()
                    } else {
                        self.missionControl.stop()
                        if enabled { access.watch() }
                    }
                }
            }
            .store(in: &cancellables)

        let firstLaunchKey = "hasLaunchedBefore"
        if !UserDefaults.standard.bool(forKey: firstLaunchKey) {
            UserDefaults.standard.set(true, forKey: firstLaunchKey)
            openSettings()
        }
    }

    /// Opening the app again (Finder, Spotlight, Dock) shows Settings, since there's no Dock icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    @objc func openSettings() {
        settingsWindow.show()
    }

    @objc func checkForUpdates() {
        settingsWindow.show(tab: .general)
        Task { await updater.check() }
    }

    private static let resumeFocusKey = "updates.resumeFocus"

    /// After an update relaunch, put focus back the way it was rather than using the
    /// "turn focus on when Tochka starts" setting.
    private func restoreFocusAfterUpdate() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: Self.resumeFocusKey) != nil else { return }
        engine.setEnabled(defaults.bool(forKey: Self.resumeFocusKey))
        defaults.removeObject(forKey: Self.resumeFocusKey)
    }

    private func registerHotKeys() {
        let center = HotKeyCenter.shared
        center.unregisterAll()
        let bindings = prefs.settings.hotKeys
        for action in HotKeyAction.allCases {
            guard let combo = bindings[action] else { continue }
            center.register(combo) { [weak self] in self?.perform(action) }
        }
    }

    private func perform(_ action: HotKeyAction) {
        switch action {
        case .toggleFocus:
            engine.toggleAll()
        case .toggleFocusOnDisplay:
            if let display = NSScreen.underPointer?.displayID {
                engine.toggle(display: display)
            }
        case .ignoreFrontApp:
            engine.toggleIgnoreFrontApp()
        case .openSettings:
            settingsWindow.toggle()
        }
    }

    /// Tochka has no visible menu bar, but the main menu still provides standard
    /// key equivalents (⌘W, ⌘Q, copy/paste) while its windows are in front.
    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Tochka", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(AppDelegate.checkForUpdates), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(AppDelegate.openSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Tochka", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        return main
    }
}
