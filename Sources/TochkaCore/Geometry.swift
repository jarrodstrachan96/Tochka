import CoreGraphics

public enum Region {
    /// Returns `rect` minus `cut` as up to four disjoint rectangles.
    public static func subtract(_ cut: CGRect, from rect: CGRect) -> [CGRect] {
        let overlap = rect.intersection(cut)
        guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { return [rect] }

        var pieces: [CGRect] = []
        // Full-width strips above and below the overlap.
        if overlap.minY > rect.minY {
            pieces.append(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: overlap.minY - rect.minY))
        }
        if overlap.maxY < rect.maxY {
            pieces.append(CGRect(x: rect.minX, y: overlap.maxY, width: rect.width, height: rect.maxY - overlap.maxY))
        }
        // Side strips, limited to the overlap's height so they don't intersect the strips above.
        if overlap.minX > rect.minX {
            pieces.append(CGRect(x: rect.minX, y: overlap.minY, width: overlap.minX - rect.minX, height: overlap.height))
        }
        if overlap.maxX < rect.maxX {
            pieces.append(CGRect(x: overlap.maxX, y: overlap.minY, width: rect.maxX - overlap.maxX, height: overlap.height))
        }
        return pieces
    }

    /// Returns `rect` minus every rectangle in `cuts`, as disjoint rectangles.
    public static func subtract(_ cuts: [CGRect], from rect: CGRect) -> [CGRect] {
        var pieces = [rect]
        for cut in cuts {
            pieces = pieces.flatMap { subtract(cut, from: $0) }
            if pieces.isEmpty { break }
        }
        return pieces
    }
}

extension CGRect {
    public var center: CGPoint { CGPoint(x: midX, y: midY) }

    public var area: CGFloat { isNull ? 0 : width * height }
}
