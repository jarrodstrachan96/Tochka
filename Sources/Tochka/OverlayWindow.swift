import AppKit

/// A click-through, full-screen window that blurs everything stacked below it.
/// The engine keeps it ordered directly beneath the window that should stay sharp.
///
/// Each Space gets its own overlay, which lives in that Space like an ordinary window:
/// when you switch Spaces it slides in with that Space's windows, already in place.
/// `joinsAllSpaces` is the fallback when Space IDs can't be read.
@MainActor
final class OverlayWindow: NSWindow {
    let displayID: UInt32
    let spaceID: UInt64
    let backdropView: BackdropView

    /// Whether the overlay should currently be showing (it may still be fading).
    private(set) var isShown = false
    private var fadeGeneration = 0
    private var targetOpacity: CGFloat = 1

    /// `forMissionControl`: an overlay that stays visible while Mission Control is open
    /// (the normal ones hide there), used to blur thumbnails other than the hovered one.
    /// `menuBarFrame`: an overlay that covers only the menu bar, just above it.
    init(screen: NSScreen, spaceID: UInt64, joinsAllSpaces: Bool, forMissionControl: Bool = false, menuBarFrame: NSRect? = nil) {
        displayID = screen.displayID
        self.spaceID = spaceID
        let frame = menuBarFrame ?? screen.frame
        backdropView = BackdropView(frame: NSRect(origin: .zero, size: frame.size))
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)

        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .normal
        animationBehavior = .none
        // Transient: hidden while Mission Control or App Exposé is open, so every window
        // thumbnail is sharp there. The blur returns once a window is picked.
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        if menuBarFrame != nil {
            // Above the menu bar (and its icons) but below open menus. The menu bar is the
            // same in every Space; fullscreen Spaces and Mission Control don't show it.
            level = .statusBar
            collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        } else if forMissionControl {
            collectionBehavior = [.stationary, .canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        } else if joinsAllSpaces {
            collectionBehavior.insert(.canJoinAllSpaces)
        }
        alphaValue = 0
        contentView = backdropView
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func setOpacity(_ opacity: CGFloat) {
        guard opacity != targetOpacity else { return }
        targetOpacity = opacity
        if isShown {
            alphaValue = opacity
        }
    }

    /// Fades the overlay in. The caller orders it into place first.
    func show(fade: TimeInterval) {
        guard !isShown else { return }
        isShown = true
        fadeGeneration += 1
        animateAlpha(to: targetOpacity, duration: fade)
    }

    /// Fades the overlay out, then removes it from the screen.
    func hide(fade: TimeInterval) {
        guard isShown else { return }
        isShown = false
        fadeGeneration += 1
        let generation = fadeGeneration
        animateAlpha(to: 0, duration: fade) { [weak self] in
            guard let self, self.fadeGeneration == generation else { return }
            self.orderOut(nil)
        }
    }

    private func animateAlpha(to value: CGFloat, duration: TimeInterval, completion: (@MainActor () -> Void)? = nil) {
        if duration <= 0 {
            alphaValue = value
            completion?()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animator().alphaValue = value
        } completionHandler: {
            MainActor.assumeIsolated { completion?() }
        }
    }
}
