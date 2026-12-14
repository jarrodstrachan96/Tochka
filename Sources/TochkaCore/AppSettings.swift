import Foundation

public enum TintPreset: String, Codable, CaseIterable, Sendable {
    case none, dark, light, warm, cool, accent, custom

    public var title: String {
        switch self {
        case .none: "None"
        case .dark: "Dark"
        case .light: "Light"
        case .warm: "Warm"
        case .cool: "Cool"
        case .accent: "System accent"
        case .custom: "Custom"
        }
    }

    /// Fixed colour for presets that have one.
    public var hex: String? {
        switch self {
        case .dark: "#000000"
        case .light: "#FFFFFF"
        case .warm: "#FF9A3C"
        case .cool: "#3C8CFF"
        case .none, .accent, .custom: nil
        }
    }
}

public enum MenuBarClickAction: String, Codable, CaseIterable, Sendable {
    case toggleFocus, showMenu
}

/// Which displays a peek (shake-peek or corner peek) reveals.
public enum GestureScope: String, Codable, CaseIterable, Sendable {
    case allDisplays
    /// Only the display the pointer is on.
    case pointerDisplay
}

/// What a recognised shake does.
public enum ShakeOutcome: Equatable, Sendable {
    /// Turn focus on or off on every display.
    case toggleAll
    /// Turn focus on or off on the display under the pointer.
    case toggleDisplay
    /// Briefly hide the blur.
    case peek
}

public enum ShakeModifier: String, Codable, CaseIterable, Sendable {
    case none, shift, control, option, command

    public var title: String {
        switch self {
        case .none: "No modifier"
        case .shift: "⇧ Shift"
        case .control: "⌃ Control"
        case .option: "⌥ Option"
        case .command: "⌘ Command"
        }
    }
}

public struct ShakeAction: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var modifier: ShakeModifier

    public init(enabled: Bool, modifier: ShakeModifier) {
        self.enabled = enabled
        self.modifier = modifier
    }
}

public enum ScreenCorner: String, Codable, CaseIterable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight

    public var title: String {
        switch self {
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }
}

/// A global keyboard shortcut. `modifiers` uses Carbon modifier flags.
public struct KeyCombo: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    /// Human-readable form, e.g. "⌃⌥⌘F".
    public var display: String

    public init(keyCode: UInt32, modifiers: UInt32, display: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.display = display
    }

    // Carbon modifier bits (Carbon.HIToolbox Events.h).
    public static let cmd: UInt32 = 1 << 8
    public static let shift: UInt32 = 1 << 9
    public static let option: UInt32 = 1 << 11
    public static let control: UInt32 = 1 << 12
}

public enum HotKeyAction: String, Codable, CaseIterable, Sendable {
    case toggleFocus, toggleFocusOnDisplay, ignoreFrontApp, openSettings

    public var title: String {
        switch self {
        case .toggleFocus: "Toggle focus"
        case .toggleFocusOnDisplay: "Toggle focus on pointer's display"
        case .ignoreFrontApp: "Ignore / unignore front app"
        case .openSettings: "Open settings"
        }
    }
}

public struct HotKeyBindings: Codable, Equatable, Sendable {
    public var toggleFocus: KeyCombo?
    public var toggleFocusOnDisplay: KeyCombo?
    public var ignoreFrontApp: KeyCombo?
    public var openSettings: KeyCombo?

    private static let hyper = KeyCombo.control | KeyCombo.option | KeyCombo.cmd

    public static let defaults = HotKeyBindings(
        toggleFocus: KeyCombo(keyCode: 3, modifiers: hyper, display: "⌃⌥⌘F"), // kVK_ANSI_F
        toggleFocusOnDisplay: KeyCombo(keyCode: 2, modifiers: hyper, display: "⌃⌥⌘D"), // kVK_ANSI_D
        ignoreFrontApp: KeyCombo(keyCode: 14, modifiers: hyper, display: "⌃⌥⌘E"), // kVK_ANSI_E
        openSettings: KeyCombo(keyCode: 43, modifiers: hyper, display: "⌃⌥⌘,") // kVK_ANSI_Comma
    )

    public init(toggleFocus: KeyCombo?, toggleFocusOnDisplay: KeyCombo?, ignoreFrontApp: KeyCombo?, openSettings: KeyCombo?) {
        self.toggleFocus = toggleFocus
        self.toggleFocusOnDisplay = toggleFocusOnDisplay
        self.ignoreFrontApp = ignoreFrontApp
        self.openSettings = openSettings
    }

    public subscript(action: HotKeyAction) -> KeyCombo? {
        get {
            switch action {
            case .toggleFocus: toggleFocus
            case .toggleFocusOnDisplay: toggleFocusOnDisplay
            case .ignoreFrontApp: ignoreFrontApp
            case .openSettings: openSettings
            }
        }
        set {
            switch action {
            case .toggleFocus: toggleFocus = newValue
            case .toggleFocusOnDisplay: toggleFocusOnDisplay = newValue
            case .ignoreFrontApp: ignoreFrontApp = newValue
            case .openSettings: openSettings = newValue
            }
        }
    }

    enum CodingKeys: String, CodingKey {
        case toggleFocus, toggleFocusOnDisplay, ignoreFrontApp, openSettings
    }

    /// A missing key falls back to the default; an explicit null means "no shortcut".
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = HotKeyBindings.defaults
        func value(_ key: CodingKeys, _ fallback: KeyCombo?) throws -> KeyCombo? {
            c.contains(key) ? try c.decodeIfPresent(KeyCombo.self, forKey: key) : fallback
        }
        toggleFocus = try value(.toggleFocus, d.toggleFocus)
        toggleFocusOnDisplay = try value(.toggleFocusOnDisplay, d.toggleFocusOnDisplay)
        ignoreFrontApp = try value(.ignoreFrontApp, d.ignoreFrontApp)
        openSettings = try value(.openSettings, d.openSettings)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(toggleFocus, forKey: .toggleFocus)
        try c.encode(toggleFocusOnDisplay, forKey: .toggleFocusOnDisplay)
        try c.encode(ignoreFrontApp, forKey: .ignoreFrontApp)
        try c.encode(openSettings, forKey: .openSettings)
    }
}

/// Apps whose windows stay sharp together, e.g. an editor and a terminal.
public struct AppGroup: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var bundleIDs: [String]

    public init(id: UUID = UUID(), name: String, bundleIDs: [String] = []) {
        self.id = id
        self.name = name
        self.bundleIDs = bundleIDs
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    // General
    public var startEnabled = true
    public var highlightMode: HighlightMode = .perScreen
    /// Blur the menu bar too, until the pointer moves up to it.
    public var blurMenuBar = false
    public var menuBarClick: MenuBarClickAction = .toggleFocus
    /// Check GitHub daily and install new releases automatically. Off by default, so
    /// Tochka never goes online unless asked to.
    public var autoUpdate = false

    // Appearance
    public var blurEnabled = true
    public var blurRadius: Double = 24
    public var tint: TintPreset = .dark
    public var customTintHex = "#1E2A3A"
    public var tintStrength: Double = 0.15
    public var grain: Double = 0.2
    public var monochrome: Double = 0
    public var opacity: Double = 1
    public var fadeDuration: Double = 0.25

    // Rules
    public var ignoredApps: [String] = ["com.apple.finder"]
    public var appWideFocus = false
    public var appGroups: [AppGroup] = []

    // Controls
    public var hotKeys: HotKeyBindings = .defaults
    /// Plain shake: toggles every display.
    public var shakeToggle = ShakeAction(enabled: true, modifier: .none)
    /// Shake while holding a modifier: toggles only the pointer's display.
    public var shakeToggleDisplay = ShakeAction(enabled: true, modifier: .option)
    public var shakePeek = ShakeAction(enabled: true, modifier: .shift)
    public var shakeSensitivity: Double = 0.5
    public var gestureScope: GestureScope = .allDisplays
    public var peekCorners: Set<ScreenCorner> = []
    /// In Mission Control, blur every thumbnail except the one under the pointer.
    /// Needs Accessibility access, so it's off by default.
    public var missionControlHover = false

    public static let blurRadiusRange: ClosedRange<Double> = 2...60

    public init() {}

    enum CodingKeys: String, CodingKey {
        case startEnabled, highlightMode, menuBarClick, autoUpdate, blurMenuBar
        case blurEnabled, blurRadius, tint, customTintHex, tintStrength, grain, monochrome, opacity, fadeDuration
        case ignoredApps, appWideFocus, appGroups
        case hotKeys, shakeToggle, shakeToggleDisplay, shakePeek, shakeSensitivity, gestureScope, peekCorners
        case missionControlHover
    }

    /// Every key is optional so settings saved by older versions still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        startEnabled = v(.startEnabled, d.startEnabled)
        highlightMode = v(.highlightMode, d.highlightMode)
        blurMenuBar = v(.blurMenuBar, d.blurMenuBar)
        menuBarClick = v(.menuBarClick, d.menuBarClick)
        autoUpdate = v(.autoUpdate, d.autoUpdate)
        blurEnabled = v(.blurEnabled, d.blurEnabled)
        blurRadius = v(.blurRadius, d.blurRadius)
        tint = v(.tint, d.tint)
        customTintHex = v(.customTintHex, d.customTintHex)
        tintStrength = v(.tintStrength, d.tintStrength)
        grain = v(.grain, d.grain)
        monochrome = v(.monochrome, d.monochrome)
        opacity = v(.opacity, d.opacity)
        fadeDuration = v(.fadeDuration, d.fadeDuration)
        ignoredApps = v(.ignoredApps, d.ignoredApps)
        appWideFocus = v(.appWideFocus, d.appWideFocus)
        appGroups = v(.appGroups, d.appGroups)
        hotKeys = v(.hotKeys, d.hotKeys)
        shakeToggle = v(.shakeToggle, d.shakeToggle)
        shakeToggleDisplay = v(.shakeToggleDisplay, d.shakeToggleDisplay)
        shakePeek = v(.shakePeek, d.shakePeek)
        shakeSensitivity = v(.shakeSensitivity, d.shakeSensitivity)
        gestureScope = v(.gestureScope, d.gestureScope)
        peekCorners = v(.peekCorners, d.peekCorners)
        missionControlHover = v(.missionControlHover, d.missionControlHover)
    }

    public var anyShakeEnabled: Bool {
        shakeToggle.enabled || shakeToggleDisplay.enabled || shakePeek.enabled
    }

    /// Decides what a shake does, given the modifier held. Peeking only makes sense while
    /// focus is on, so when it's off a peek shake falls through to the other actions.
    public func shakeOutcome(for modifier: ShakeModifier, focusOn: Bool) -> ShakeOutcome? {
        if shakePeek.enabled, shakePeek.modifier == modifier, focusOn { return .peek }
        if shakeToggleDisplay.enabled, shakeToggleDisplay.modifier == modifier { return .toggleDisplay }
        if shakeToggle.enabled, shakeToggle.modifier == modifier { return .toggleAll }
        return nil
    }

    /// Enabled shake actions that share a modifier with another one.
    public var conflictingShakeModifiers: Set<ShakeModifier> {
        let used = [shakeToggle, shakeToggleDisplay, shakePeek].filter(\.enabled).map(\.modifier)
        return Set(used.filter { m in used.filter { $0 == m }.count > 1 })
    }

    /// Bundle IDs that stay sharp alongside `bundleID` because they share an app group.
    public func groupMates(of bundleID: String) -> Set<String> {
        var mates = Set<String>()
        for group in appGroups where group.bundleIDs.contains(bundleID) {
            mates.formUnion(group.bundleIDs)
        }
        return mates
    }
}
