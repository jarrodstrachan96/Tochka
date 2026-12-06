import AppKit
import SwiftUI
import TochkaCore

/// What the menu bar panel needs to know that isn't observable: captured when it opens.
struct MenuPanelContext {
    struct Display: Identifiable {
        let id: UInt32
        let name: String
    }

    var ignoreTarget: (name: String, bundleID: String)?
    var displays: [Display]
}

/// The panel that drops down from the menu bar icon.
struct MenuPanel: View {
    @ObservedObject var engine: FocusEngine
    @ObservedObject var prefs: Preferences
    @ObservedObject var updater: Updater
    let context: MenuPanelContext
    let openSettings: (SettingsTab) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            updateBanner

            Text(statusDetail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)

            if context.displays.count > 1 {
                Card(padding: 10) {
                    ForEach(context.displays) { display in
                        HStack(spacing: 8) {
                            IconTile(symbol: "display", color: .blue)
                            Text(display.name).lineLimit(1)
                            Spacer(minLength: 0)
                            RowSwitch(isOn: Binding(
                                get: { engine.isEnabled(display: display.id) },
                                set: { _ in engine.toggle(display: display.id) }
                            ), small: true)
                        }
                    }
                }
            }

            Card(padding: 10) {
                SliderRow(
                    symbol: "drop.fill", color: .purple, title: prefs.settings.blurEnabled ? "Blur" : "Blur (off)",
                    value: $prefs.settings.blurRadius, range: AppSettings.blurRadiusRange,
                    format: { "\(Int($0))" }
                )
                .disabled(!prefs.settings.blurEnabled)
                SliderRow(
                    symbol: "circle.lefthalf.filled", color: .gray, title: "Dim",
                    value: $prefs.settings.tintStrength, range: 0...0.85,
                    format: { "\(Int(($0 * 100).rounded()))%" }
                )
                .disabled(prefs.settings.tint == .none)
            }

            Card(padding: 10) {
                if let target = context.ignoreTarget {
                    let ignored = prefs.settings.ignoredApps.contains(target.bundleID)
                    HStack(spacing: 8) {
                        AppIcon(bundleID: target.bundleID)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(target.name).lineLimit(1)
                            Text(ignored ? "Never blurred" : "Front app")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Button(ignored ? "Unignore" : "Ignore") { engine.toggleIgnoreFrontApp() }
                            .controlSize(.small)
                    }
                }
                HStack(spacing: 8) {
                    IconTile(symbol: "macwindow.on.rectangle", color: .teal)
                    Text("Keep whole app sharp")
                    Spacer(minLength: 0)
                    RowSwitch(isOn: $prefs.settings.appWideFocus, small: true)
                }
                HStack(spacing: 8) {
                    IconTile(symbol: "rectangle.split.2x1.fill", color: .indigo)
                    Text("Keep sharp")
                    Spacer(minLength: 0)
                    Picker("", selection: $prefs.settings.highlightMode) {
                        Text("Each display").tag(HighlightMode.perScreen)
                        Text("Active only").tag(HighlightMode.global)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .fixedSize()
                }
            }

            Divider()

            HStack(spacing: 4) {
                panelButton("paintpalette", "Appearance") { openSettings(.appearance) }
                panelButton("list.bullet.rectangle", "Rules") { openSettings(.rules) }
                panelButton("keyboard", "Controls") { openSettings(.controls) }
                panelButton("gearshape", "Settings") { openSettings(.general) }
                Spacer()
                panelButton("power", "Quit Tochka") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    /// One-click update, shown once a check has found a newer version.
    @ViewBuilder private var updateBanner: some View {
        switch updater.state {
        case .available(let release):
            Card(padding: 10) {
                HStack(spacing: 8) {
                    IconTile(symbol: "arrow.down.circle.fill", color: .green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Version \(release.version) is available")
                        Text("You have \(Updater.currentVersion)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("Update") { Task { await updater.install(release) } }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
        case .downloading(_, let progress):
            Card(padding: 10) {
                ProgressView(value: progress) { Text("Downloading update…").font(.callout) }
            }
        case .installing:
            Card(padding: 10) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Installing update…").font(.callout)
                }
            }
        default:
            EmptyView()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            SymbolImage(name: headerSymbol, size: 15)
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(headerFill, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text("Tochka").font(.headline)
                Text(statusTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(statusColor)
            }
            Spacer()
            RowSwitch(isOn: Binding(get: { engine.isAnyEnabled }, set: { engine.setEnabled($0) }), small: true)
        }
    }

    private var headerSymbol: String {
        switch engine.status {
        case .on: Brand.symbol
        case .off: "circle.dashed"
        case .paused: "pause.fill"
        }
    }

    private var headerFill: AnyShapeStyle {
        switch engine.status {
        case .on: AnyShapeStyle(Brand.gradient)
        case .off: AnyShapeStyle(Color.gray.gradient)
        case .paused: AnyShapeStyle(Color.orange.gradient)
        }
    }

    private var statusTitle: String {
        switch engine.status {
        case .on: "Focus on"
        case .off: "Focus off"
        case .paused: "Paused"
        }
    }

    private var statusColor: Color {
        switch engine.status {
        case .on: .green
        case .off: .secondary
        case .paused: .orange
        }
    }

    private var statusDetail: String {
        let settings = prefs.settings
        let toggleHint: String = if settings.shakeToggle.enabled {
            settings.shakeToggle.modifier == .none
                ? " Shake the pointer to toggle."
                : " Hold \(settings.shakeToggle.modifier.title) and shake the pointer to toggle."
        } else if let combo = settings.hotKeys.toggleFocus {
            " Press \(combo.display) to toggle."
        } else {
            ""
        }
        switch engine.status {
        case .on: return "Everything except the window you're using is blurred." + toggleHint
        case .off: return "Turn on to blur background windows." + toggleHint
        case .paused(let name): return "\(name) is on the never-blur list, so Tochka is paused while it's in front."
        }
    }

    private func panelButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .frame(width: 30, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}

/// Shows `MenuPanel` in a glass panel under the status item, closing it on an outside
/// click, Escape, or when it loses key status.
@MainActor
final class MenuPanelController {
    private let engine: FocusEngine
    private let prefs: Preferences
    private let updater: Updater
    private let openSettings: (SettingsTab) -> Void
    private var panel: MenuPanelWindow?
    private var clickMonitor: Any?
    private var closedAt: Date = .distantPast

    init(engine: FocusEngine, prefs: Preferences, updater: Updater, openSettings: @escaping (SettingsTab) -> Void) {
        self.engine = engine
        self.prefs = prefs
        self.updater = updater
        self.openSettings = openSettings
    }

    var isShown: Bool { panel != nil }

    func toggle(below button: NSStatusBarButton) {
        if isShown {
            close()
        } else if Date().timeIntervalSince(closedAt) > 0.25 {
            // Clicking the icon while the panel is open first closes it via resignKey;
            // don't immediately reopen it on the same click.
            show(below: button)
        }
    }

    func show(below button: NSStatusBarButton) {
        close()
        guard let buttonWindow = button.window else { return }

        let context = MenuPanelContext(
            ignoreTarget: engine.ignoreTarget.flatMap { app in
                app.bundleIdentifier.map { (app.localizedName ?? $0, $0) }
            },
            displays: NSScreen.screens.map { .init(id: $0.displayID, name: $0.localizedName) }
        )
        let view = MenuPanel(engine: engine, prefs: prefs, updater: updater, context: context) { [weak self] tab in
            self?.close()
            self?.openSettings(tab)
        }
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]

        let glass = NSGlassEffectView(frame: host.frame)
        glass.cornerRadius = 18
        glass.contentView = host

        let panel = MenuPanelWindow(contentRect: host.frame)
        panel.contentView = glass
        panel.onDismiss = { [weak self] in self?.close() }

        // Centre under the icon, kept inside the screen.
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = buttonWindow.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        var origin = NSPoint(x: anchor.midX - size.width / 2, y: anchor.minY - size.height - 6)
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        panel.setFrameOrigin(origin)

        panel.makeKeyAndOrderFront(nil)
        self.panel = panel

        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    func close() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        guard let panel else { return }
        self.panel = nil
        closedAt = Date()
        panel.onDismiss = nil
        panel.orderOut(nil)
    }
}

/// Borderless, non-activating panel: it can take key status (for Escape) without
/// making Tochka the active app, so the blur doesn't move.
@MainActor
final class MenuPanelWindow: NSPanel {
    var onDismiss: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onDismiss?()
    }

    override func resignKey() {
        super.resignKey()
        onDismiss?()
    }
}
