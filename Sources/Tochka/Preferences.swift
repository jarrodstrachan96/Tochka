import AppKit
import Combine
import TochkaCore

/// The app's settings, persisted to UserDefaults as one JSON blob.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    private static let key = "settings.v1"

    /// False for throwaway instances (screenshot rendering) that must not touch saved settings.
    private let persists: Bool

    @Published var settings: AppSettings {
        didSet {
            guard persists, settings != oldValue else { return }
            if let data = try? JSONEncoder().encode(settings) {
                UserDefaults.standard.set(data, forKey: Self.key)
            }
        }
    }

    /// A copy that holds `settings` in memory only.
    init(unsaved settings: AppSettings) {
        persists = false
        self.settings = settings
    }

    private init() {
        persists = true
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
    }

    func resetAll() {
        settings = AppSettings()
    }

    /// The tint colour (without strength applied), or nil when tint is off.
    var tintColor: NSColor? {
        switch settings.tint {
        case .none: nil
        case .accent: .controlAccentColor
        case .custom: NSColor(hex: settings.customTintHex)
        default: settings.tint.hex.flatMap(NSColor.init(hex:))
        }
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        let r = Int((c.redComponent * 255).rounded())
        let g = Int((c.greenComponent * 255).rounded())
        let b = Int((c.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
