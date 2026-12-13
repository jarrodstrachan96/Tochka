import CoreGraphics

/// Pure helpers for the Mission Control hover blur.
public enum MissionControlLayout {
    /// The Space a thumbnail belongs to, from Mission Control's identifiers such as
    /// "com.apple.mail.space.1". Nil if the identifier doesn't carry one.
    public static func spaceID(fromThumbnailIdentifier identifier: String) -> UInt64? {
        guard let range = identifier.range(of: ".space.", options: .backwards) else { return nil }
        return UInt64(identifier[range.upperBound...])
    }

    /// Whether a thumbnail is one you can see: Mission Control also lists windows from
    /// other Spaces (such as a fullscreen app's) with invisible frames behind the real
    /// thumbnails. Thumbnails without a Space, or when Spaces can't be read, are kept.
    public static func isVisibleThumbnail(identifier: String, currentSpaces: Set<UInt64>) -> Bool {
        guard !currentSpaces.isEmpty, let space = spaceID(fromThumbnailIdentifier: identifier) else { return true }
        return currentSpaces.contains(space)
    }

    /// The thumbnail under `point`; the smallest one if several overlap.
    public static func hoveredThumbnail(at point: CGPoint, in thumbnails: [CGRect]) -> CGRect? {
        thumbnails.filter { $0.contains(point) }.min { $0.area < $1.area }
    }

    /// Rectangles to keep sharp on `screen`, clipped to it: the hovered thumbnail, the
    /// thumbnails of the windows Tochka was keeping sharp, and areas like the Spaces bar.
    /// Duplicates are dropped; overlapping rectangles are fine (the mask unions them).
    public static func sharpRects(
        hovered: CGRect?,
        thumbnails: [UInt32: CGRect] = [:],
        focusedWindows: Set<UInt32> = [],
        alwaysSharp: [CGRect],
        on screen: CGRect
    ) -> [CGRect] {
        let focused = focusedWindows.sorted().compactMap { thumbnails[$0] }
        var result: [CGRect] = []
        for rect in [hovered].compactMap({ $0 }) + focused + alwaysSharp {
            let clipped = rect.intersection(screen)
            guard !clipped.isNull, clipped.width >= 2, clipped.height >= 2, !result.contains(clipped) else { continue }
            result.append(clipped)
        }
        return result
    }
}
