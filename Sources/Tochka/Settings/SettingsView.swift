import AppKit
import ServiceManagement
import SwiftUI
import TochkaCore

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var engine: FocusEngine
    @ObservedObject var updater: Updater
    @ObservedObject var navigation: SettingsNavigation

    var body: some View {
        HStack(spacing: 0) {
            List(selection: Binding<SettingsTab?>(
                get: { navigation.tab },
                set: { if let tab = $0, tab != navigation.tab { navigation.tab = tab } }
            )) {
                ForEach(SettingsTab.allCases) { tab in
                    Label {
                        Text(tab.title)
                    } icon: {
                        IconTile(symbol: tab.symbol, color: tab.color, size: 20)
                    }
                    .tag(tab)
                }
            }
            .listStyle(.sidebar)
            .frame(width: 190)
            .safeAreaPadding(.top, 12)

            Divider()

            Group {
                switch navigation.tab {
                case .general: GeneralSettings(prefs: prefs, engine: engine, updater: updater)
                case .appearance: AppearanceSettings(prefs: prefs)
                case .rules: RulesSettings(prefs: prefs)
                case .controls: ControlsSettings(prefs: prefs)
                case .about: AboutSettings()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Local view state. (The command-line toolchain can't expand SwiftUI's `@State` macro,
/// so views keep their state in small observable objects instead.)
@MainActor
final class Flag: ObservableObject {
    @Published var value = false
}

private func percent(_ value: Double) -> String {
    "\(Int((value * 100).rounded()))%"
}

// MARK: - General

private struct GeneralSettings: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var engine: FocusEngine
    @ObservedObject var updater: Updater
    @StateObject private var confirmingReset = Flag()

    var body: some View {
        Form {
            Section {
                SettingRow(symbol: Brand.symbol, color: Brand.accent, title: "Focus",
                           subtitle: "Blur every window except the one you're using. Click a blurred window to focus it.") {
                    RowSwitch(isOn: Binding(get: { engine.isAnyEnabled }, set: { engine.setEnabled($0) }))
                }
                SettingRow(symbol: "sunrise.fill", color: .orange, title: "Turn focus on when Tochka starts") {
                    RowSwitch(isOn: $prefs.settings.startEnabled)
                }
                LaunchAtLoginRow()
            }

            Section("Displays") {
                SettingRow(symbol: "rectangle.split.2x1.fill", color: .indigo, title: "Keep sharp",
                           subtitle: prefs.settings.highlightMode == .perScreen
                               ? "Each display keeps its top window sharp"
                               : "Only the window you're using; other displays are fully blurred") {
                    Picker("", selection: $prefs.settings.highlightMode) {
                        Text("Top window on each display").tag(HighlightMode.perScreen)
                        Text("Only the active window").tag(HighlightMode.global)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                SettingRow(symbol: "menubar.rectangle", color: .teal, title: "Blur the menu bar",
                           subtitle: "It sharpens when you move the pointer up to it or open a menu.") {
                    RowSwitch(isOn: $prefs.settings.blurMenuBar)
                }
                if prefs.settings.blurMenuBar {
                    MenuBarStatusRows(engine: engine)
                }
                let screens = NSScreen.screens
                if screens.count > 1 {
                    ForEach(screens, id: \.displayID) { screen in
                        SettingRow(symbol: "display", color: .blue, title: screen.localizedName) {
                            RowSwitch(isOn: Binding(
                                get: { engine.isEnabled(display: screen.displayID) },
                                set: { _ in engine.toggle(display: screen.displayID) }
                            ))
                        }
                    }
                }
            }

            Section("Menu bar") {
                SettingRow(symbol: "menubar.rectangle", color: .gray, title: "Clicking the icon",
                           subtitle: "Right-click or Control-click always opens the panel") {
                    Picker("", selection: $prefs.settings.menuBarClick) {
                        Text("Toggles focus").tag(MenuBarClickAction.toggleFocus)
                        Text("Opens the panel").tag(MenuBarClickAction.showMenu)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            UpdatesSection(prefs: prefs, updater: updater)

            Section {
                SettingRow(symbol: "arrow.counterclockwise", color: .red, title: "Reset all settings",
                           subtitle: "Appearance, rules, app groups and shortcuts go back to their defaults") {
                    Button("Reset…") { confirmingReset.value = true }
                }
                .confirmationDialog("Reset all Tochka settings?", isPresented: $confirmingReset.value) {
                    Button("Reset", role: .destructive) { prefs.resetAll() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Automatic updates (off by default), a manual check, and one-click install.
private struct UpdatesSection: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var updater: Updater

    var body: some View {
        Section {
            SettingRow(symbol: "arrow.triangle.2.circlepath", color: .green, title: "Update automatically",
                       subtitle: "Checks GitHub once a day and installs new versions in the background") {
                RowSwitch(isOn: $prefs.settings.autoUpdate)
            }
            statusRow
        } header: {
            Text("Updates")
        } footer: {
            if case .available(let release) = updater.state, !release.notes.isEmpty {
                Text(release.notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(6)
            }
        }
    }

    private var current: String { Updater.currentVersion.description }

    @ViewBuilder private var statusRow: some View {
        switch updater.state {
        case .idle:
            SettingRow(symbol: "checkmark.seal.fill", color: .gray, title: "Version \(current)", subtitle: lastCheckedText) {
                checkButton
            }
        case .checking:
            SettingRow(symbol: "checkmark.seal.fill", color: .gray, title: "Checking for updates…", subtitle: "Version \(current)") {
                ProgressView().controlSize(.small)
            }
        case .upToDate:
            SettingRow(symbol: "checkmark.seal.fill", color: .green, title: "Tochka is up to date",
                       subtitle: "Version \(current) · \(lastCheckedText)") {
                checkButton
            }
        case .available(let release):
            SettingRow(symbol: "arrow.down.circle.fill", color: Brand.accent, title: "Version \(release.version) is available",
                       subtitle: "You have \(current)") {
                HStack(spacing: 8) {
                    Button("Release Notes") { NSWorkspace.shared.open(release.pageURL) }
                    Button("Update and Relaunch") { Task { await updater.install(release) } }
                        .buttonStyle(.borderedProminent)
                }
            }
        case .downloading(let release, let progress):
            SettingRow(symbol: "arrow.down.circle.fill", color: Brand.accent, title: "Downloading \(release.version)…") {
                ProgressView(value: progress).frame(width: 140)
            }
        case .installing(let release):
            SettingRow(symbol: "arrow.down.circle.fill", color: Brand.accent, title: "Installing \(release.version)…",
                       subtitle: "Tochka will relaunch in a moment") {
                ProgressView().controlSize(.small)
            }
        case .failed(let message):
            SettingRow(symbol: "exclamationmark.triangle.fill", color: .orange, title: "Couldn't update", subtitle: message) {
                Button("Try Again") { Task { await updater.check() } }
            }
        }
    }

    private var checkButton: some View {
        Button("Check Now") { Task { await updater.check() } }
    }

    private var lastCheckedText: String {
        guard let date = updater.lastChecked else { return "Never checked" }
        if Date().timeIntervalSince(date) < 60 { return "Checked just now" }
        return "Checked " + RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
    }
}

@MainActor
private final class LoginItemState: ObservableObject {
    @Published var enabled = SMAppService.mainApp.status == .enabled
    @Published var errorMessage: String?

    func set(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        enabled = SMAppService.mainApp.status == .enabled
    }
}

private struct LaunchAtLoginRow: View {
    @StateObject private var state = LoginItemState()

    var body: some View {
        SettingRow(symbol: "power", color: .gray, title: "Open at login", subtitle: state.errorMessage) {
            RowSwitch(isOn: Binding(get: { state.enabled }, set: { state.set($0) }))
        }
    }
}

// MARK: - Appearance

private struct AppearanceSettings: View {
    @ObservedObject var prefs: Preferences

    private static let supportsCustomBlur = NSClassFromString("CABackdropLayer") != nil

    var body: some View {
        Form {
            Section {
                SettingRow(symbol: "drop.fill", color: .purple, title: "Blur background windows",
                           subtitle: "Turn off for a classic dimmed look. Tint, grain and black & white still apply.") {
                    RowSwitch(isOn: $prefs.settings.blurEnabled)
                }
                SliderRow(symbol: "slider.horizontal.3", color: .purple, title: "Blur strength",
                          value: $prefs.settings.blurRadius, range: AppSettings.blurRadiusRange,
                          format: { "\(Int($0))" })
                    .disabled(!prefs.settings.blurEnabled || !Self.supportsCustomBlur)
            } header: {
                Text("Blur")
            } footer: {
                if !Self.supportsCustomBlur {
                    Text("Adjustable blur strength isn't available on this version of macOS; the system blur is used.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Colour") {
                SettingRow(symbol: "paintpalette.fill", color: .pink, title: "Tint") {
                    HStack(spacing: 8) {
                        if prefs.settings.tint == .custom {
                            ColorPicker("", selection: Binding(
                                get: { Color(nsColor: NSColor(hex: prefs.settings.customTintHex) ?? .black) },
                                set: { prefs.settings.customTintHex = NSColor($0).hexString }
                            ), supportsOpacity: false)
                            .labelsHidden()
                        }
                        Picker("", selection: $prefs.settings.tint) {
                            ForEach(TintPreset.allCases, id: \.self) { preset in
                                Text(preset.title).tag(preset)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
                SliderRow(symbol: "circle.lefthalf.filled", color: .gray, title: "Tint strength",
                          value: $prefs.settings.tintStrength, range: 0...0.85, format: percent)
                    .disabled(prefs.settings.tint == .none)
                SliderRow(symbol: "camera.filters", color: .teal, title: "Black & white",
                          value: $prefs.settings.monochrome, range: 0...1, format: percent)
                SliderRow(symbol: "circle.grid.3x3.fill", color: .brown, title: "Grain",
                          value: $prefs.settings.grain, range: 0...1, format: percent)
            }

            Section("Overlay") {
                SliderRow(symbol: "square.stack.fill", color: .blue, title: "Opacity",
                          value: $prefs.settings.opacity, range: 0.2...1, format: percent)
                SliderRow(symbol: "timer", color: .orange, title: "Fade duration",
                          value: $prefs.settings.fadeDuration, range: 0...1,
                          format: { String(format: "%.2fs", $0) })
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Rules

private struct RulesSettings: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                SettingRow(symbol: "macwindow.on.rectangle", color: .teal, title: "Keep every window of the front app sharp",
                           subtitle: "Otherwise only the front window stays sharp, even if the app has others open") {
                    RowSwitch(isOn: $prefs.settings.appWideFocus)
                }
            }

            Section {
                ForEach(prefs.settings.ignoredApps, id: \.self) { bundleID in
                    AppRow(bundleID: bundleID) {
                        prefs.settings.ignoredApps.removeAll { $0 == bundleID }
                    }
                }
                HStack {
                    Spacer()
                    AddAppMenu(title: "Add App", exclude: Set(prefs.settings.ignoredApps)) { bundleID in
                        prefs.settings.ignoredApps.append(bundleID)
                    }
                }
            } header: {
                Text("Never blur")
            } footer: {
                Text("These apps are never blurred, and Tochka pauses while one is in front. Finder is included so clicking the desktop reveals it.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            ForEach($prefs.settings.appGroups) { $group in
                Section {
                    AppGroupEditor(group: $group) {
                        prefs.settings.appGroups.removeAll { $0.id == group.id }
                    }
                }
            }

            Section {
                SettingRow(symbol: "square.stack.3d.up.fill", color: .orange, title: "App groups",
                           subtitle: "Apps in a group stay sharp together when any of them is in front, like an editor and a terminal") {
                    Button("Add Group") {
                        prefs.settings.appGroups.append(AppGroup(name: "Group \(prefs.settings.appGroups.count + 1)"))
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AppGroupEditor: View {
    @Binding var group: AppGroup
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            IconTile(symbol: "square.stack.3d.up.fill", color: .orange)
            TextField("Group name", text: $group.name)
                .textFieldStyle(.plain)
                .font(.headline)
            Spacer()
            Button("Delete Group", systemImage: "trash", role: .destructive, action: onDelete)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
        if group.bundleIDs.isEmpty {
            Text("Add two or more apps that should stay sharp together.")
                .font(.caption).foregroundStyle(.secondary)
        }
        ForEach(group.bundleIDs, id: \.self) { bundleID in
            AppRow(bundleID: bundleID) {
                group.bundleIDs.removeAll { $0 == bundleID }
            }
        }
        HStack {
            Spacer()
            AddAppMenu(title: "Add App", exclude: Set(group.bundleIDs)) { bundleID in
                group.bundleIDs.append(bundleID)
            }
        }
    }
}

private struct AppRow: View {
    let bundleID: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            AppIcon(bundleID: bundleID, size: 24)
            Text(AppCatalog.name(for: bundleID))
            Spacer()
            Button("Remove", systemImage: "minus.circle.fill", action: onRemove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
        }
    }
}

private struct AddAppMenu: View {
    let title: String
    let exclude: Set<String>
    let onAdd: (String) -> Void

    var body: some View {
        Menu {
            let running = AppCatalog.runningRegularApps.filter { !exclude.contains($0.bundleIdentifier ?? "") }
            if !running.isEmpty {
                Section("Running apps") {
                    ForEach(running, id: \.processIdentifier) { app in
                        Button {
                            if let id = app.bundleIdentifier { onAdd(id) }
                        } label: {
                            Label {
                                Text(app.localizedName ?? app.bundleIdentifier ?? "App")
                            } icon: {
                                Image(nsImage: Self.menuIcon(app.icon))
                            }
                        }
                    }
                }
                Divider()
            }
            Button("Choose from Applications…") {
                if let id = AppCatalog.chooseApp(), !exclude.contains(id) { onAdd(id) }
            }
        } label: {
            Label(title, systemImage: "plus")
        }
        .fixedSize()
    }

    private static func menuIcon(_ icon: NSImage?) -> NSImage {
        let image = (icon?.copy() as? NSImage) ?? NSImage()
        image.size = NSSize(width: 16, height: 16)
        return image
    }
}

// MARK: - Controls

private struct ControlsSettings: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                SettingRow(symbol: "rectangle.3.group.fill", color: .green, title: "Toggle focus on all displays",
                           subtitle: shakeHint(prefs.settings.shakeToggle.modifier)) {
                    HStack(spacing: 8) {
                        ModifierPicker(selection: $prefs.settings.shakeToggle.modifier)
                            .disabled(!prefs.settings.shakeToggle.enabled)
                        RowSwitch(isOn: $prefs.settings.shakeToggle.enabled)
                    }
                }
                SettingRow(symbol: "display", color: .blue, title: "Toggle focus on one display",
                           subtitle: shakeHint(prefs.settings.shakeToggleDisplay.modifier) + " on the display you want") {
                    HStack(spacing: 8) {
                        ModifierPicker(selection: $prefs.settings.shakeToggleDisplay.modifier)
                            .disabled(!prefs.settings.shakeToggleDisplay.enabled)
                        RowSwitch(isOn: $prefs.settings.shakeToggleDisplay.enabled)
                    }
                }
                SettingRow(symbol: "eye.fill", color: .teal, title: "Peek",
                           subtitle: shakeHint(prefs.settings.shakePeek.modifier) + " to hide the blur for two seconds, or while you keep holding the modifier") {
                    HStack(spacing: 8) {
                        ModifierPicker(selection: $prefs.settings.shakePeek.modifier)
                            .disabled(!prefs.settings.shakePeek.enabled)
                        RowSwitch(isOn: $prefs.settings.shakePeek.enabled)
                    }
                }
                SliderRow(symbol: "dial.medium.fill", color: .gray, title: "Sensitivity",
                          value: $prefs.settings.shakeSensitivity, range: 0...1,
                          format: { $0 < 0.33 ? "Low" : ($0 < 0.66 ? "Medium" : "High") })
            } header: {
                Text("Shake the pointer")
            } footer: {
                Text("The quickest way to control Tochka: a quick wiggle of the mouse or trackpad, no keys to remember.")
                    .font(.caption).foregroundStyle(.secondary)
                if !prefs.settings.conflictingShakeModifiers.isEmpty {
                    Label("Two shake actions use the same modifier. Peek wins while focus is on, then one display, then all displays.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
            }

            Section {
                ForEach(HotKeyAction.allCases, id: \.self) { action in
                    SettingRow(symbol: action.symbol, color: action.color, title: action.title) {
                        ShortcutRecorder(combo: $prefs.settings.hotKeys[action])
                    }
                }
            } header: {
                Text("Keyboard shortcuts")
            } footer: {
                Text("Click a shortcut to record a new one, or use the bin to remove it.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            MissionControlSection(prefs: prefs, access: .shared)

            Section {
                SettingRow(symbol: "rectangle.inset.topleft.filled", color: .mint, title: "Peek from a screen corner",
                           subtitle: "Rest the pointer in a chosen corner to see under the blur. Avoid corners you use for macOS Hot Corners.") {
                    CornerPicker(selection: $prefs.settings.peekCorners)
                }
            }

            Section {
                SettingRow(symbol: "display.2", color: .blue, title: "Peeks reveal",
                           subtitle: "For shake peeks and corner peeks") {
                    Picker("", selection: $prefs.settings.gestureScope) {
                        Text("All displays").tag(GestureScope.allDisplays)
                        Text("Only the pointer's display").tag(GestureScope.pointerDisplay)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// What the menu bar blur is doing on each display, and what's stopping it if anything.
private struct MenuBarStatusRows: View {
    @ObservedObject var engine: FocusEngine

    var body: some View {
        let screens = NSScreen.screens
        ForEach(screens, id: \.displayID) { screen in
            let state = engine.menuBarStates[screen.displayID] ?? .noMenuBar
            let prefix = screens.count > 1 ? "\(screen.localizedName): " : ""
            SettingRow(
                symbol: state.isBlurring ? "checkmark.circle.fill" : "info.circle.fill",
                color: state.isBlurring ? .green : .orange,
                title: prefix + state.title,
                subtitle: state.detail
            )
        }
    }
}

/// Optional hover blur in Mission Control, which needs Accessibility access.
private struct MissionControlSection: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var access: AccessibilityAccess

    var body: some View {
        Section {
            SettingRow(symbol: "squares.below.rectangle", color: .purple, title: "Sharpen only the thumbnail under the pointer",
                       subtitle: "In Mission Control and App Exposé, the active window stays sharp and the rest stay blurred until you point at one. When this is off, every thumbnail is sharp.") {
                RowSwitch(isOn: Binding(
                    get: { prefs.settings.missionControlHover },
                    set: { on in
                        prefs.settings.missionControlHover = on
                        if on, !access.isTrusted { access.request() }
                    }
                ))
            }
            if prefs.settings.missionControlHover {
                if access.isTrusted {
                    SettingRow(symbol: "checkmark.shield.fill", color: .green, title: "Accessibility access allowed")
                } else {
                    SettingRow(symbol: "exclamationmark.shield.fill", color: .orange, title: "Needs Accessibility access",
                               subtitle: "In System Settings → Privacy & Security → Accessibility, turn on Tochka. After an update, remove it with – and add it again.") {
                        Button("Open System Settings") {
                            access.watch()
                            access.openSettings()
                        }
                    }
                }
            }
        } header: {
            Text("Mission Control")
        } footer: {
            Text("Mission Control is drawn by the Dock, so Tochka uses Accessibility to find where the thumbnails are. It only reads their positions, never what's in your windows.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// "Shake the pointer" or "Hold ⌥ Option and shake".
private func shakeHint(_ modifier: ShakeModifier) -> String {
    modifier == .none ? "Shake the pointer" : "Hold \(modifier.title) and shake"
}

private extension HotKeyAction {
    var symbol: String {
        switch self {
        case .toggleFocus: Brand.symbol
        case .toggleFocusOnDisplay: "display"
        case .ignoreFrontApp: "eye.slash.fill"
        case .openSettings: "gearshape.fill"
        }
    }

    var color: Color {
        switch self {
        case .toggleFocus: Brand.accent
        case .toggleFocusOnDisplay: .blue
        case .ignoreFrontApp: .orange
        case .openSettings: .gray
        }
    }
}

private struct ModifierPicker: View {
    @Binding var selection: ShakeModifier

    var body: some View {
        Picker("", selection: $selection) {
            ForEach(ShakeModifier.allCases, id: \.self) { modifier in
                Text(modifier.title).tag(modifier)
            }
        }
        .labelsHidden()
        .fixedSize()
    }
}

/// A small screen with a toggle in each corner.
private struct CornerPicker: View {
    @Binding var selection: Set<ScreenCorner>

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(.quaternary)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(.tertiary, lineWidth: 1)
                )
            VStack {
                HStack { dot(.topLeft); Spacer(); dot(.topRight) }
                Spacer()
                HStack { dot(.bottomLeft); Spacer(); dot(.bottomRight) }
            }
            .padding(4)
        }
        .frame(width: 96, height: 60)
    }

    private func dot(_ corner: ScreenCorner) -> some View {
        let on = selection.contains(corner)
        return Button {
            if on { selection.remove(corner) } else { selection.insert(corner) }
        } label: {
            Circle()
                .fill(on ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(.background))
                .overlay(Circle().strokeBorder(on ? .clear : Color.secondary.opacity(0.5), lineWidth: 1))
                .frame(width: 14, height: 14)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(corner.title)
    }
}

// MARK: - About

private struct AboutSettings: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    AppIconView(size: 72)
                    Text("Tochka").font(.title2.weight(.semibold))
                    Text("Version \(version)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("Blurs every window except the one you're working in.")
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }

            Section {
                SettingRow(symbol: "lock.shield.fill", color: .green, title: "No special permissions",
                           subtitle: "Tochka doesn't need Screen Recording access; the blur is drawn by macOS itself. Accessibility is only needed if you turn on the Mission Control hover blur.")
                SettingRow(symbol: "chart.bar.xaxis", color: .gray, title: "No analytics",
                           subtitle: "Tochka only goes online to check GitHub for updates: when you ask, or once a day if automatic updates are on.")
            }
        }
        .formStyle(.grouped)
    }
}
