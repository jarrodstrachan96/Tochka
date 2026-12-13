import AppKit
import ApplicationServices

/// Tochka's Accessibility permission, which only the Mission Control hover blur uses.
@MainActor
final class AccessibilityAccess: ObservableObject {
    static let shared = AccessibilityAccess()

    @Published private(set) var isTrusted = AXIsProcessTrusted()
    private var pollTimer: Timer?

    private init() {}

    /// Shows macOS's Accessibility prompt, which also adds Tochka to the list in
    /// System Settings so the user only has to turn on its switch. macOS has no
    /// in-place Allow button for this permission.
    func request() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
        watch()
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// macOS sends no notification when access changes, so poll until it's granted.
    func watch() {
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let trusted = AXIsProcessTrusted()
                if trusted != self.isTrusted { self.isTrusted = trusted }
                if trusted {
                    self.pollTimer?.invalidate()
                    self.pollTimer = nil
                }
            }
        }
    }
}
