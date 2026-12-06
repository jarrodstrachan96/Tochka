/// Tracks which displays have focus mode on. Either every display is on (including
/// ones plugged in later), or an explicit set of displays is.
public struct DisplayToggleState: Equatable, Sendable {
    public private(set) var allDisplays: Bool
    public private(set) var displays: Set<UInt32>

    public init(allDisplays: Bool = false, displays: Set<UInt32> = []) {
        self.allDisplays = allDisplays
        self.displays = allDisplays ? [] : displays
    }

    public func isEnabled(_ display: UInt32) -> Bool {
        allDisplays || displays.contains(display)
    }

    public func isAnyEnabled(among screens: [UInt32]) -> Bool {
        allDisplays || screens.contains(where: displays.contains)
    }

    public mutating func setAll(_ enabled: Bool) {
        allDisplays = enabled
        displays = []
    }

    /// Turns everything off if any display is on, otherwise turns every display on.
    public mutating func toggleAll(screens: [UInt32]) {
        setAll(!isAnyEnabled(among: screens))
    }

    /// Flips a single display, leaving the others alone.
    public mutating func toggle(_ display: UInt32, screens: [UInt32]) {
        if isEnabled(display) {
            if allDisplays {
                allDisplays = false
                displays = Set(screens)
            }
            displays.remove(display)
        } else {
            displays.insert(display)
            if !screens.isEmpty, Set(screens).isSubset(of: displays) {
                setAll(true)
            }
        }
    }
}
