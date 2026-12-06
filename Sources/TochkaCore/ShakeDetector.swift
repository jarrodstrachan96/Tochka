import Foundation

/// Detects a quick side-to-side "shake" of the pointer from a stream of positions.
public struct ShakeDetector: Sendable {
    /// 0 (needs a big, vigorous shake) ... 1 (triggers easily).
    public var sensitivity: Double {
        didSet { sensitivity = min(max(sensitivity, 0), 1) }
    }

    /// Reversals must all fall inside this window.
    public var timeWindow: TimeInterval = 0.75
    /// Minimum time between two triggers.
    public var cooldown: TimeInterval = 1.0

    private var lastX: Double?
    private var direction = 0
    private var travel: Double = 0
    private var reversals: [TimeInterval] = []
    private var lastTrigger: TimeInterval = -.infinity

    public init(sensitivity: Double = 0.5) {
        self.sensitivity = min(max(sensitivity, 0), 1)
    }

    /// Horizontal travel needed between two direction changes.
    var minimumTravel: Double { 140 - 100 * sensitivity }

    /// Direction changes needed to count as a shake.
    var requiredReversals: Int { sensitivity >= 0.66 ? 3 : (sensitivity >= 0.33 ? 4 : 5) }

    public mutating func reset() {
        lastX = nil
        direction = 0
        travel = 0
        reversals.removeAll()
    }

    /// Feeds one pointer position. Returns true when a shake is recognised.
    public mutating func add(x: Double, time: TimeInterval) -> Bool {
        defer { lastX = x }
        guard let lastX else { return false }

        let dx = x - lastX
        guard abs(dx) > 0.5 else { return false }
        let newDirection = dx > 0 ? 1 : -1

        if newDirection == direction {
            travel += abs(dx)
        } else {
            // Short wiggles don't count, but don't break the chain either: the time window does that.
            if direction != 0, travel >= minimumTravel {
                reversals.append(time)
            }
            direction = newDirection
            travel = abs(dx)
        }

        reversals.removeAll { time - $0 > timeWindow }

        if reversals.count >= requiredReversals, time - lastTrigger >= cooldown {
            lastTrigger = time
            reversals.removeAll()
            return true
        }
        return false
    }
}
