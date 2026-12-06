import AppKit
import TochkaCore

/// Watches pointer movement for shake gestures and corner peeks. Global mouse-move
/// monitoring needs no special permission (only key events do).
@MainActor
final class GestureMonitor {
    private let engine: FocusEngine
    private let prefs: Preferences
    private var detector = ShakeDetector()
    private var monitors: [Any] = []

    private var activeCorner: (display: UInt32, corner: ScreenCorner)?
    private var cornerTask: Task<Void, Never>?
    private var cornerPeekToken: UUID?

    /// Minimum time a shake-peek stays revealed.
    private let peekDuration: Duration = .seconds(2)
    /// How long the pointer must rest in a corner before peeking.
    private let cornerDwell: Duration = .milliseconds(250)

    init(engine: FocusEngine, prefs: Preferences) {
        self.engine = engine
        self.prefs = prefs
    }

    func start() {
        guard monitors.isEmpty else { return }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.pointerMoved() }
            return event
        }) {
            monitors.append(local)
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private func pointerMoved() {
        let settings = prefs.settings
        let location = NSEvent.mouseLocation

        if settings.anyShakeEnabled {
            detector.sensitivity = settings.shakeSensitivity
            if detector.add(x: location.x, time: ProcessInfo.processInfo.systemUptime) {
                handleShake(settings)
            }
        }
        updateCorner(at: location, settings: settings)
    }

    // MARK: - Shake

    /// The single modifier held right now, `.none` for no modifiers, or nil for a combination.
    private static var heldModifier: ShakeModifier? {
        let flags = NSEvent.modifierFlags.intersection([.shift, .control, .option, .command])
        switch flags {
        case []: return ShakeModifier.none
        case .shift: return .shift
        case .control: return .control
        case .option: return .option
        case .command: return .command
        default: return nil
        }
    }

    private func handleShake(_ settings: AppSettings) {
        guard let modifier = Self.heldModifier,
              let outcome = settings.shakeOutcome(for: modifier, focusOn: engine.status == .on)
        else { return }
        let display = NSScreen.underPointer?.displayID

        switch outcome {
        case .toggleAll:
            engine.toggleAll()
        case .toggleDisplay:
            if let display { engine.toggle(display: display) }
        case .peek:
            let scoped = settings.gestureScope == .pointerDisplay
            peek(scope: scoped ? .displays(Set([display].compactMap { $0 })) : .all, holding: modifier)
        }
    }

    /// Reveals for at least `peekDuration`, and for as long as the modifier stays held.
    private func peek(scope: FocusEngine.PeekScope, holding modifier: ShakeModifier) {
        let token = engine.beginPeek(scope)
        Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: self.peekDuration)
            while modifier != .none, Self.heldModifier == modifier {
                try? await Task.sleep(for: .milliseconds(100))
            }
            self.engine.endPeek(token)
        }
    }

    // MARK: - Corners

    private func updateCorner(at location: NSPoint, settings: AppSettings) {
        guard !settings.peekCorners.isEmpty,
              let screen = NSScreen.underPointer,
              let corner = Self.corner(of: screen.frame, at: location),
              settings.peekCorners.contains(corner)
        else {
            leaveCorner()
            return
        }
        if let activeCorner, activeCorner.display == screen.displayID, activeCorner.corner == corner {
            return
        }
        leaveCorner()
        activeCorner = (screen.displayID, corner)
        let scope: FocusEngine.PeekScope = settings.gestureScope == .pointerDisplay ? .displays([screen.displayID]) : .all
        cornerTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: self.cornerDwell)
            guard !Task.isCancelled, self.engine.status == .on else { return }
            self.cornerPeekToken = self.engine.beginPeek(scope)
        }
    }

    private func leaveCorner() {
        guard activeCorner != nil else { return }
        activeCorner = nil
        cornerTask?.cancel()
        cornerTask = nil
        if let token = cornerPeekToken {
            cornerPeekToken = nil
            engine.endPeek(token)
        }
    }

    private static func corner(of frame: NSRect, at point: NSPoint) -> ScreenCorner? {
        let margin: CGFloat = 4
        let left = point.x <= frame.minX + margin
        let right = point.x >= frame.maxX - margin
        let bottom = point.y <= frame.minY + margin
        let top = point.y >= frame.maxY - margin
        switch (left, right, top, bottom) {
        case (true, _, true, _): return .topLeft
        case (_, true, true, _): return .topRight
        case (true, _, _, true): return .bottomLeft
        case (_, true, _, true): return .bottomRight
        default: return nil
        }
    }
}
