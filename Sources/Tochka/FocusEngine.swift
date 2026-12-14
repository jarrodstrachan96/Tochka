import AppKit
import Combine
import TochkaCore

/// Owns the overlay windows and keeps them positioned beneath the window(s) that should
/// stay sharp. It polls the window list (cheap, permission-free) rather than relying on
/// Accessibility notifications, polling faster while a mouse button is held so dragged
/// and resized windows are tracked smoothly.
@MainActor
final class FocusEngine: ObservableObject {
    enum Status: Equatable {
        case off
        case on
        /// Focus is on, but the front app is on the ignore list.
        case paused(appName: String)
    }

    enum PeekScope {
        case all
        case displays(Set<UInt32>)

        func contains(_ display: UInt32) -> Bool {
            switch self {
            case .all: true
            case .displays(let set): set.contains(display)
            }
        }
    }

    @Published private(set) var status: Status = .off
    @Published private(set) var toggleState = DisplayToggleState()
    /// Whether each display's menu bar is blurred, and why not, for Settings.
    @Published private(set) var menuBarStates: [UInt32: MenuBarBlurState] = [:]

    /// The most recent frontmost app that isn't Tochka, so "ignore front app" works
    /// even while Tochka's settings window is in front.
    private(set) var lastExternalApp: NSRunningApplication?

    private let prefs: Preferences
    private struct OverlayKey: Hashable {
        var display: UInt32
        /// 0 when Space IDs can't be read and one overlay joins every Space.
        var space: UInt64
    }

    private var overlays: [OverlayKey: OverlayWindow] = [:]
    /// Shown only while Mission Control is open, when the hover blur is on.
    private var missionControlOverlays: [UInt32: OverlayWindow] = [:]
    /// Blur strips over each display's menu bar, when that option is on.
    private var menuBarOverlays: [UInt32: OverlayWindow] = [:]
    private var menuBarRevealed: [UInt32: Bool] = [:]
    /// The window kept sharp on each display, remembered for Mission Control. Frozen
    /// while Mission Control is open, so its own windows can't change the answer.
    private var focusedWindows: [UInt32: UInt32] = [:]
    private var missionControlSnapshot: MissionControlMonitor.Snapshot?
    private var isMissionControlOpen: Bool { missionControlSnapshot != nil }
    private var peeks: [UUID: PeekScope] = [:]
    private var observers: [NSObjectProtocol] = []
    private var cancellables: Set<AnyCancellable> = []
    private var loopTask: Task<Void, Never>?

    private static let stageManagerBundleID = "com.apple.WindowManager"

    /// `live: false` makes an inert engine that reports focus as on but never shows
    /// overlays or watches the system (used to render screenshots).
    init(prefs: Preferences, live: Bool = true) {
        self.prefs = prefs
        toggleState.setAll(live ? prefs.settings.startEnabled : true)
        lastExternalApp = NSWorkspace.shared.frontmostApplication.flatMap { $0 == .current ? nil : $0 }
        guard live else {
            status = .on
            return
        }

        rebuildOverlays()
        observeSystem()

        prefs.$settings
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.applyStyle()
                    self?.tick()
                }
            }
            .store(in: &cancellables)

        startLoop()
    }

    var screenIDs: [UInt32] { NSScreen.screens.map(\.displayID) }

    // MARK: - Toggling

    var isAnyEnabled: Bool { toggleState.isAnyEnabled(among: screenIDs) }

    func toggleAll() {
        toggleState.toggleAll(screens: screenIDs)
        tick()
    }

    func setEnabled(_ enabled: Bool) {
        toggleState.setAll(enabled)
        tick()
    }

    func toggle(display: UInt32) {
        toggleState.toggle(display, screens: screenIDs)
        tick()
    }

    func isEnabled(display: UInt32) -> Bool {
        toggleState.isEnabled(display)
    }

    /// Adds or removes the front app (or the last one, if Tochka is in front) from the ignore list.
    func toggleIgnoreFrontApp() {
        guard let bundleID = ignoreTarget?.bundleIdentifier else { return }
        if let index = prefs.settings.ignoredApps.firstIndex(of: bundleID) {
            prefs.settings.ignoredApps.remove(at: index)
        } else {
            prefs.settings.ignoredApps.append(bundleID)
        }
    }

    var ignoreTarget: NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        return front == .current ? lastExternalApp : front
    }

    // MARK: - Peeking

    /// Temporarily hides the overlay. Call `endPeek` with the returned token to restore it.
    func beginPeek(_ scope: PeekScope) -> UUID {
        let token = UUID()
        peeks[token] = scope
        tick()
        return token
    }

    func endPeek(_ token: UUID) {
        guard peeks.removeValue(forKey: token) != nil else { return }
        tick()
    }

    private func isPeeked(_ display: UInt32) -> Bool {
        peeks.values.contains { $0.contains(display) }
    }

    // MARK: - Main loop

    private func startLoop() {
        loopTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.tick()
                try? await Task.sleep(for: self.pollInterval)
            }
        }
    }

    private var pollInterval: Duration {
        if status != .on { return .milliseconds(250) }
        // While dragging or resizing, track at display rate.
        if NSEvent.pressedMouseButtons & 1 != 0 { return .milliseconds(16) }
        return .milliseconds(60)
    }

    func tick() {
        let settings = prefs.settings
        let screens = NSScreen.screens
        let front = NSWorkspace.shared.frontmostApplication
        // Toggling or peeking while Mission Control is open fades its blur like any other.
        defer {
            if isMissionControlOpen {
                updateMissionControl(showFade: settings.fadeDuration, hideFade: settings.fadeDuration)
            }
        }

        guard toggleState.isAnyEnabled(among: screens.map(\.displayID)) else {
            setStatus(.off)
            hideAll()
            if !isMissionControlOpen { focusedWindows = [:] }
            setMenuBarStates(Dictionary(uniqueKeysWithValues: screens.map { ($0.displayID, .focusOff) }))
            return
        }
        if let front, front != .current, let bundleID = front.bundleIdentifier,
           settings.ignoredApps.contains(bundleID) {
            let name = front.localizedName ?? bundleID
            setStatus(.paused(appName: name))
            hideAll()
            setMenuBarStates(Dictionary(uniqueKeysWithValues: screens.map { ($0.displayID, .paused(appName: name)) }))
            return
        }
        setStatus(.on)

        let allWindows = WindowServer.windows()
        let overlayIDs = Set(allOverlays.map { UInt32($0.windowNumber) })
        let windows = allWindows.filter { !overlayIDs.contains($0.id) }

        var sharpBundles = Set(settings.ignoredApps)
        sharpBundles.insert(Self.stageManagerBundleID)
        if let bundleID = front?.bundleIdentifier {
            // Includes the front app itself, so every window of a grouped app stays sharp.
            sharpBundles.formUnion(settings.groupMates(of: bundleID))
        }
        var sharpPIDs = AppCatalog.pids(for: sharpBundles)
        if settings.appWideFocus, let pid = front?.processIdentifier {
            sharpPIDs.insert(pid)
        }

        let spaces = WindowServer.spaces(screens)
        let layouts = FocusLayout.compute(
            windows: windows,
            screens: screens.map(\.screenInfo),
            frontPID: front?.processIdentifier,
            sharpPIDs: sharpPIDs,
            mode: settings.highlightMode,
            fullScreenDisplays: spaces?.fullScreenDisplays ?? []
        )

        let menuBars = screens.compactMap { screen in
            MenuBarLayout.strip(screenFrame: screen.frame, visibleFrame: screen.visibleFrame).map {
                CGRect(x: $0.minX, y: NSScreen.primaryHeight - $0.maxY, width: $0.width, height: $0.height)
            }
        }
        let menuWindows = settings.blurMenuBar ? allWindows.filter {
            !overlayIDs.contains($0.id)
                && MenuBarLayout.isMenu(layer: $0.layer, frame: $0.frame, alpha: $0.alpha, menuBars: menuBars)
        } : []
        let menuApps = Self.appNames(of: menuWindows)
        let menuWindowDescriptions = menuWindows.prefix(3).map { window in
            let name = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? "process \(window.pid)"
            let f = window.frame
            return "\(name) \(Int(f.width))×\(Int(f.height)) at \(Int(f.minX)),\(Int(f.minY)), level \(window.layer)"
        }
        var menuBarStates: [UInt32: MenuBarBlurState] = [:]
        defer { setMenuBarStates(menuBarStates) }
        for screen in screens {
            let display = screen.displayID
            let reason: MenuBarBlurState? =
                !toggleState.isEnabled(display) ? .displayOff
                : isPeeked(display) ? .peeking
                : (layouts[display]?.isFullScreen ?? false) ? .fullScreen
                : nil
            menuBarStates[display] = updateMenuBar(
                on: screen, notBlurringBecause: reason,
                menuWindows: menuWindows.isEmpty ? nil : (menuApps, menuWindowDescriptions),
                sharpWindows: settings.blurMenuBar ? sharpWindows(layouts[display], allWindows: allWindows, overlayIDs: overlayIDs) : []
            )
            guard toggleState.isEnabled(display), !isPeeked(display) else {
                // Hide this display's overlays in every Space, not just the current one.
                for (key, overlay) in overlays where key.display == display {
                    overlay.hide(fade: settings.fadeDuration)
                }
                continue
            }
            let key = OverlayKey(display: display, space: spaces?.current[display]?.id ?? 0)
            let layout = layouts[display] ?? ScreenLayout(anchor: nil, holes: [])
            guard !layout.isFullScreen else {
                overlays[key]?.hide(fade: settings.fadeDuration)
                continue
            }
            // Frozen while Mission Control is open, unless Tochka was turned on there.
            if !isMissionControlOpen || focusedWindows[display] == nil { focusedWindows[display] = layout.anchor }
            let overlay = overlays[key] ?? makeOverlay(for: screen, key: key)
            overlay.backdropView.setHoles(layout.holes.map { localRect($0, on: screen) })
            order(overlay, below: layout.anchor, windows: allWindows, overlayIDs: overlayIDs)
            overlay.show(fade: settings.fadeDuration)
        }
    }

    private func setStatus(_ newStatus: Status) {
        if status != newStatus { status = newStatus }
    }

    private func hideAll() {
        for overlay in Array(overlays.values) + Array(menuBarOverlays.values) {
            overlay.hide(fade: prefs.settings.fadeDuration)
        }
        menuBarRevealed = [:]
    }

    private var allOverlays: [OverlayWindow] {
        Array(overlays.values) + Array(missionControlOverlays.values) + Array(menuBarOverlays.values)
    }

    // MARK: - Menu bar

    /// Windows that stay sharp on a display: the anchor and everything stacked above it
    /// (or, with no anchor, windows above the normal level), plus the overlay's holes.
    private func sharpWindows(_ layout: ScreenLayout?, allWindows: [WindowInfo], overlayIDs: Set<UInt32>) -> [CGRect] {
        var rects = layout?.holes ?? []
        let anchorIndex = layout?.anchor.flatMap { id in allWindows.firstIndex { $0.id == id } }
        for (index, window) in allWindows.enumerated()
        where !overlayIDs.contains(window.id) && window.alpha > 0
            && window.layer >= 0 && window.layer < NSWindow.Level.statusBar.rawValue {
            if window.layer > 0 || (anchorIndex.map { index <= $0 } ?? false) {
                rects.append(window.frame)
            }
        }
        return rects
    }

    /// The strip sits over the main overlay, which has already tinted what's under the
    /// menu bar; tinting again would make the menu bar a darker band.
    private var menuBarStyle: OverlayStyle {
        var style = currentStyle
        style.tint = nil
        return style
    }

    /// Blurs `screen`'s menu bar, or clears it. It stays sharp while the pointer is over
    /// it or a menu is open, so it's always readable when you reach for it.
    /// Returns what the menu bar is doing, for Settings. `menuWindows` is non-nil while
    /// windows at menu level are on screen.
    @discardableResult
    private func updateMenuBar(
        on screen: NSScreen, notBlurringBecause reason: MenuBarBlurState?,
        menuWindows: (apps: [String], descriptions: [String])?, sharpWindows: [CGRect]
    ) -> MenuBarBlurState {
        let display = screen.displayID
        let settings = prefs.settings
        let strip = MenuBarLayout.strip(screenFrame: screen.frame, visibleFrame: screen.visibleFrame)
        guard settings.blurMenuBar, reason == nil, let strip else {
            menuBarOverlays[display]?.hide(fade: settings.fadeDuration)
            menuBarRevealed[display] = nil
            return reason ?? .noMenuBar
        }
        let pointerOver = MenuBarLayout.isPointer(NSEvent.mouseLocation, over: strip)
        let revealed = menuWindows != nil || pointerOver
        let state: MenuBarBlurState = menuWindows.map { .menuOpen(apps: $0.apps, windows: $0.descriptions) }
            ?? (pointerOver ? .pointerOver : .blurring)
        // Revealing on hover should feel instant; turning the blur on or off follows the fade setting.
        let wasRevealed = menuBarRevealed[display]
        let fade = wasRevealed != nil && wasRevealed != revealed ? min(settings.fadeDuration, 0.12) : settings.fadeDuration
        menuBarRevealed[display] = revealed

        let overlay: OverlayWindow
        let windowFrame = MenuBarLayout.windowFrame(for: strip)
        if let existing = menuBarOverlays[display], existing.frame == windowFrame {
            overlay = existing
        } else {
            menuBarOverlays[display]?.close()
            overlay = OverlayWindow(screen: screen, spaceID: 0, joinsAllSpaces: true, menuBarFrame: windowFrame)
            // Solid over the menu bar, fading out just below it. The rest of the window is
            // there so the blur has real content to sample at its bottom edge.
            overlay.backdropView.setFeather(solidFrom: MenuBarLayout.blendDepth, depth: MenuBarLayout.featherDepth)
            overlay.backdropView.apply(style: menuBarStyle)
            overlay.setOpacity(settings.opacity)
            menuBarOverlays[display] = overlay
        }
        // Sharp windows right under the menu bar are cut out of the fade, so it never blurs them.
        let zone = MenuBarLayout.featherZone(screen: screen.cgFrame, menuBarHeight: strip.height)
        let holes = MenuBarLayout.featherHoles(sharpWindows: sharpWindows, zone: zone).map { rect in
            CGRect(x: rect.minX - windowFrame.minX, y: NSScreen.primaryHeight - rect.maxY - windowFrame.minY,
                   width: rect.width, height: rect.height)
        }
        overlay.backdropView.setHoles(holes)
        if revealed {
            overlay.hide(fade: fade)
        } else {
            if !overlay.isShown { overlay.orderFrontRegardless() }
            overlay.show(fade: fade)
        }
        return state
    }

    private func setMenuBarStates(_ states: [UInt32: MenuBarBlurState]) {
        if states != menuBarStates { menuBarStates = states }
    }

    /// The apps that own `windows`, by name, for explaining what keeps the menu bar sharp.
    private static func appNames(of windows: [WindowInfo]) -> [String] {
        var names: [String] = []
        for window in windows {
            let name = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? "process \(window.pid)"
            if !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// Puts `overlay` directly beneath `anchor` (or above every normal window when there's
    /// no anchor), skipping the call when it's already there.
    private func order(_ overlay: OverlayWindow, below anchor: UInt32?, windows: [WindowInfo], overlayIDs: Set<UInt32>) {
        let ownID = UInt32(overlay.windowNumber)
        let ownIndex = windows.firstIndex { $0.id == ownID }

        if let anchor {
            if let ownIndex, let anchorIndex = windows.firstIndex(where: { $0.id == anchor }), ownIndex > anchorIndex,
               windows[(anchorIndex + 1)..<ownIndex].allSatisfy({ overlayIDs.contains($0.id) }) {
                return
            }
            overlay.order(.below, relativeTo: Int(anchor))
        } else {
            if let ownIndex,
               !windows[..<ownIndex].contains(where: { $0.layer == 0 && !overlayIDs.contains($0.id) }) {
                return
            }
            overlay.orderFrontRegardless()
        }
    }

    /// Converts a global CoreGraphics rect to the overlay view's coordinates on `screen`.
    private func localRect(_ rect: CGRect, on screen: NSScreen) -> CGRect {
        CGRect(
            x: rect.minX - screen.frame.minX,
            y: NSScreen.primaryHeight - rect.maxY - screen.frame.minY,
            width: rect.width,
            height: rect.height
        )
    }

    // MARK: - Overlays and appearance

    /// Overlays are created lazily, the first time each Space is shown on each display.
    func rebuildOverlays() {
        for overlay in allOverlays {
            overlay.orderOut(nil)
            overlay.close()
        }
        overlays = [:]
        missionControlOverlays = [:]
        menuBarOverlays = [:]
        menuBarRevealed = [:]
        tick()
    }

    private func makeOverlay(for screen: NSScreen, key: OverlayKey) -> OverlayWindow {
        let overlay = OverlayWindow(screen: screen, spaceID: key.space, joinsAllSpaces: key.space == 0)
        overlay.backdropView.apply(style: currentStyle)
        overlay.setOpacity(prefs.settings.opacity)
        overlays[key] = overlay
        return overlay
    }

    // MARK: - Mission Control

    /// Blurs Mission Control except the hovered thumbnail (and the Spaces bar), or hides
    /// the Mission Control blur when `snapshot` is nil (closed).
    func showMissionControl(_ snapshot: MissionControlMonitor.Snapshot?) {
        let opening = missionControlSnapshot == nil && snapshot != nil
        missionControlSnapshot = snapshot
        // Fade in quickly alongside Mission Control's own animation; vanish instantly
        // when it closes, so no blur lingers over the windows as they fly back.
        updateMissionControl(
            showFade: opening ? 0.15 : prefs.settings.fadeDuration,
            hideFade: snapshot == nil ? 0 : prefs.settings.fadeDuration
        )
    }

    private func updateMissionControl(showFade: TimeInterval, hideFade: TimeInterval) {
        let snapshot = missionControlSnapshot
        // Only displays that are blurring have a focused window worth keeping sharp.
        let focused = Set(NSScreen.screens.compactMap { screen -> UInt32? in
            let display = screen.displayID
            guard toggleState.isEnabled(display), !isPeeked(display) else { return nil }
            return focusedWindows[display]
        })
        for screen in NSScreen.screens {
            let display = screen.displayID
            guard let snapshot, status == .on, toggleState.isEnabled(display), !isPeeked(display) else {
                missionControlOverlays[display]?.hide(fade: hideFade)
                continue
            }
            let overlay = missionControlOverlays[display] ?? {
                let created = OverlayWindow(screen: screen, spaceID: 0, joinsAllSpaces: true, forMissionControl: true)
                created.backdropView.apply(style: currentStyle)
                created.setOpacity(prefs.settings.opacity)
                missionControlOverlays[display] = created
                return created
            }()
            let sharp = MissionControlLayout.sharpRects(
                hovered: snapshot.hovered,
                thumbnails: snapshot.thumbnails,
                focusedWindows: focused,
                alwaysSharp: snapshot.alwaysSharp,
                on: screen.cgFrame
            )
            overlay.backdropView.setHoles(sharp.map { localRect($0, on: screen) }, cornerRadius: 10)
            if !overlay.isShown { overlay.orderFrontRegardless() }
            overlay.show(fade: showFade)
        }
    }

    /// Closes overlays belonging to Spaces that no longer exist.
    private func discardRemovedSpaces() {
        guard let all = WindowServer.spaces(NSScreen.screens)?.all, !all.isEmpty else { return }
        for (key, overlay) in overlays where key.space != 0 && !all.contains(key.space) {
            overlay.orderOut(nil)
            overlay.close()
            overlays[key] = nil
        }
    }

    private var currentStyle: OverlayStyle {
        let settings = prefs.settings
        return OverlayStyle(
            blurEnabled: settings.blurEnabled,
            blurRadius: settings.blurRadius,
            tint: prefs.tintColor,
            tintStrength: settings.tintStrength,
            grain: settings.grain,
            monochrome: settings.monochrome
        )
    }

    func applyStyle() {
        let style = currentStyle
        for overlay in Array(overlays.values) + Array(missionControlOverlays.values) {
            overlay.backdropView.apply(style: style)
            overlay.setOpacity(prefs.settings.opacity)
        }
        for overlay in menuBarOverlays.values {
            overlay.backdropView.apply(style: menuBarStyle)
            overlay.setOpacity(prefs.settings.opacity)
        }
    }

    private func observeSystem() {
        let center = NSWorkspace.shared.notificationCenter

        observers.append(center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let front = NSWorkspace.shared.frontmostApplication, front != .current {
                    self.lastExternalApp = front
                }
                self.tick()
            }
        })

        observers.append(center.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.discardRemovedSpaces()
                self?.tick()
            }
        })
        observers.append(center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        })

        // Display layout changes, sleep/wake and unlocking can all invalidate overlay windows.
        let rebuildNames: [(NotificationCenter, Notification.Name)] = [
            (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification),
            (center, NSWorkspace.didWakeNotification),
            (center, NSWorkspace.screensDidWakeNotification),
            (center, NSWorkspace.sessionDidBecomeActiveNotification),
        ]
        for (notificationCenter, name) in rebuildNames {
            observers.append(notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleRebuild() }
            })
        }
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRebuild() }
        })
    }

    private var rebuildTask: Task<Void, Never>?

    /// Rebuilds shortly after the event, once macOS has settled the new display layout.
    private func scheduleRebuild() {
        rebuildTask?.cancel()
        rebuildTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.rebuildOverlays()
        }
    }
}
