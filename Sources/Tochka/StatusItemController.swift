import AppKit
import Combine
import TochkaCore

/// The menu bar icon. Left-click toggles focus (or shows the panel, per settings);
/// right-click or Control-click always shows the panel.
@MainActor
final class StatusItemController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let engine: FocusEngine
    private let prefs: Preferences
    private let panel: MenuPanelController
    private var cancellables: Set<AnyCancellable> = []

    init(engine: FocusEngine, prefs: Preferences, updater: Updater, openSettings: @escaping (SettingsTab) -> Void) {
        self.engine = engine
        self.prefs = prefs
        panel = MenuPanelController(engine: engine, prefs: prefs, updater: updater, openSettings: openSettings)
        super.init()

        if let button = item.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        engine.$status
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                MainActor.assumeIsolated { self?.updateIcon(status) }
            }
            .store(in: &cancellables)
        updateIcon(engine.status)
    }

    private func updateIcon(_ status: FocusEngine.Status) {
        let description = switch status {
        case .on: "Tochka: focus on"
        case .off: "Tochka: focus off"
        case .paused: "Tochka: paused for ignored app"
        }
        let image: NSImage? = if case .paused = status {
            Self.pausedIcon
        } else {
            Self.icon
        }
        image?.accessibilityDescription = description
        item.button?.image = image
        // Dimmed while off, the same way macOS shows inactive menu bar items.
        item.button?.appearsDisabled = status == .off
        item.button?.toolTip = description
    }

    private static let iconSize = NSSize(width: 18, height: 18)

    /// The Tochka mark from Resources/MenuBarIcon.pdf (template, so macOS tints it).
    private static let icon: NSImage? = {
        guard let mark = Brand.markImage?.copy() as? NSImage else {
            let fallback = NSImage(systemSymbolName: "smallcircle.filled.circle", accessibilityDescription: nil)
            fallback?.isTemplate = true
            return fallback
        }
        mark.size = iconSize
        mark.isTemplate = true
        return mark
    }()

    /// The mark with a small pause badge cut into its lower-right corner.
    private static let pausedIcon: NSImage? = {
        guard let base = icon else { return nil }
        let image = NSImage(size: iconSize, flipped: false) { rect in
            base.draw(in: rect)
            let badge = NSRect(x: rect.maxX - 9, y: rect.minY, width: 9, height: 9)
            // Knock out a ring around the badge so it reads against the mark.
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSBezierPath(ovalIn: badge.insetBy(dx: -1.5, dy: -1.5)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: badge).fill()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            let bar = NSSize(width: 1.4, height: 4)
            NSBezierPath(rect: NSRect(x: badge.midX - 2.1, y: badge.midY - bar.height / 2, width: bar.width, height: bar.height)).fill()
            NSBezierPath(rect: NSRect(x: badge.midX + 0.7, y: badge.midY - bar.height / 2, width: bar.width, height: bar.height)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    @objc private func clicked() {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
            || prefs.settings.menuBarClick == .showMenu
        if wantsMenu {
            showMenu()
        } else {
            engine.toggleAll()
        }
    }

    private func showMenu() {
        guard let button = item.button else { return }
        panel.toggle(below: button)
    }
}
