import CoreGraphics

/// The side of the screen the island lives on.
public enum Edge: String, CaseIterable, Sendable {
    case top, bottom, left, right

    public var isVertical: Bool { self == .left || self == .right }

    /// The edge a dragged tape belongs to. Another edge must be clearly closer than this one,
    /// so that the tape does not flicker between two edges in a corner.
    public func following(_ point: CGPoint, in area: CGRect) -> Edge {
        func distance(_ edge: Edge) -> CGFloat {
            switch edge {
            case .left: return point.x - area.minX
            case .right: return area.maxX - point.x
            case .top: return area.maxY - point.y
            case .bottom: return point.y - area.minY
            }
        }
        let nearest = Edge.allCases.min { distance($0) < distance($1) }!
        return distance(nearest) + 40 < distance(self) ? nearest : self
    }

    /// Where a point falls along this edge: 0 is its left or top end, 1 its right or bottom end.
    public func position(of point: CGPoint, in area: CGRect) -> CGFloat {
        let position = isVertical ? (area.maxY - point.y) / area.height : (point.x - area.minX) / area.width
        return min(max(position, 0), 1)
    }

    public func length(in area: CGRect) -> CGFloat { isVertical ? area.height : area.width }
}

/// Frames for the handle and the island, in AppKit coordinates (origin at bottom left).
public struct IslandGeometry: Sendable {
    public var edge: Edge
    /// The screen area without the menu bar and the Dock.
    public var area: CGRect
    /// Without the tape, the handle is only a narrow strip that senses the pointer.
    public var showsTape: Bool
    /// Along the edge.
    public var handleLength: CGFloat
    /// How far the handle sits from the middle of its edge, toward the right or the bottom.
    public var handleOffset: CGFloat

    public init(edge: Edge, area: CGRect, showsTape: Bool = true, handleLength: CGFloat = 88, handleOffset: CGFloat = 0) {
        self.edge = edge
        self.area = area
        self.showsTape = showsTape
        self.handleLength = handleLength
        self.handleOffset = handleOffset
    }

    static let margin: CGFloat = 8
    private var handleThickness: CGFloat { showsTape ? 18 : 6 }
    /// Leaves the tape visible beside the open island, like a tab on a page.
    private var islandInset: CGFloat { showsTape ? handleThickness + 4 : Self.margin }

    /// Offsets that line up handles of these lengths as one group, centred on `position` (0...1)
    /// of an edge of length `available` as far as the group stays on the edge.
    public static func handleOffsets(
        lengths: [CGFloat], position: CGFloat = 0.5, available: CGFloat, gap: CGFloat = 4
    ) -> [CGFloat] {
        let total = lengths.reduce(0, +) + gap * CGFloat(max(lengths.count - 1, 0))
        let slack = max((available - total) / 2 - 1, 0)
        let center = min(max((position - 0.5) * available, -slack), slack)
        var start = center - total / 2
        return lengths.map { length in
            defer { start += length + gap }
            return (start + length / 2).rounded()
        }
    }

    public var handleFrame: CGRect {
        let size = edge.isVertical
            ? CGSize(width: handleThickness, height: handleLength)
            : CGSize(width: handleLength, height: handleThickness)
        return frame(size: size, inset: 0)
            .offsetBy(dx: edge.isVertical ? 0 : handleOffset, dy: edge.isVertical ? -handleOffset : 0)
    }

    public var islandFrame: CGRect {
        let wanted = edge.isVertical ? CGSize(width: 300, height: 440) : CGSize(width: 420, height: 340)
        let size = CGSize(
            width: min(wanted.width, area.width - islandInset * 2),
            height: min(wanted.height, area.height - islandInset * 2)
        )
        // Beside its handle, but always whole on the screen.
        var frame = frame(size: size, inset: islandInset)
        if edge.isVertical {
            let wanted = frame.minY - handleOffset
            frame.origin.y = min(max(wanted, area.minY + Self.margin), area.maxY - Self.margin - size.height).rounded(.down)
        } else {
            let wanted = frame.minX + handleOffset
            frame.origin.x = min(max(wanted, area.minX + Self.margin), area.maxX - Self.margin - size.width).rounded(.down)
        }
        return frame
    }

    /// Where the island starts its slide: nudged toward its edge.
    public var islandStartFrame: CGRect {
        let distance: CGFloat = 24
        switch edge {
        case .left: return islandFrame.offsetBy(dx: -distance, dy: 0)
        case .right: return islandFrame.offsetBy(dx: distance, dy: 0)
        case .top: return islandFrame.offsetBy(dx: 0, dy: distance)
        case .bottom: return islandFrame.offsetBy(dx: 0, dy: -distance)
        }
    }

    /// The region the pointer may be in without the island closing.
    public var keepOpenFrame: CGRect {
        islandFrame.union(handleFrame).insetBy(dx: -12, dy: -12)
    }

    private func frame(size: CGSize, inset: CGFloat) -> CGRect {
        var origin = CGPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
        switch edge {
        case .left: origin.x = area.minX + inset
        case .right: origin.x = area.maxX - size.width - inset
        case .top: origin.y = area.maxY - size.height - inset
        case .bottom: origin.y = area.minY + inset
        }
        // Whole points, or the window server widens the window to cover the fraction.
        return CGRect(x: origin.x.rounded(.down), y: origin.y.rounded(.down), width: size.width, height: size.height)
    }
}
