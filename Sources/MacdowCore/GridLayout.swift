import CoreGraphics

/// The sizes of the switcher for one display.
///
/// Corner radii are derived, not chosen: each rounded shape is concentric with the one it sits in,
/// so the gap between an inner corner and the corner around it is the same all the way round.
public struct GridMetrics: Equatable, Sendable {
    public var thumbnailHeight: CGFloat
    public var iconSize: CGFloat
    public var fontSize: CGFloat
    public var panelRadius: CGFloat = 30
    /// Space between the panel edge and the tiles.
    public var panelPadding: CGFloat = 14
    /// Space between a tile's edge and its content.
    public var tileInset: CGFloat = 8
    public var tileSpacing: CGFloat = 4
    /// Space between the title row and the thumbnail.
    public var titleGap: CGFloat = 6

    public init(thumbnailHeight: CGFloat, iconSize: CGFloat, fontSize: CGFloat) {
        self.thumbnailHeight = thumbnailHeight
        self.iconSize = iconSize
        self.fontSize = fontSize
    }

    /// Thumbnails are a share of the display's shorter side, so the switcher has the same
    /// proportions on a laptop panel, a large monitor and a rotated one. Text uses the sizes of the
    /// system's body, title 3 and title 2 styles.
    public static func metrics(for size: SwitcherSize, screen: CGSize) -> GridMetrics {
        let shortSide = max(min(screen.width, screen.height), 400)
        switch size {
        case .small: return GridMetrics(thumbnailHeight: (shortSide * 0.115).rounded(), iconSize: 16, fontSize: 13)
        case .medium: return GridMetrics(thumbnailHeight: (shortSide * 0.155).rounded(), iconSize: 20, fontSize: 15)
        case .large: return GridMetrics(thumbnailHeight: (shortSide * 0.21).rounded(), iconSize: 24, fontSize: 17)
        }
    }

    public var titleHeight: CGFloat { max(iconSize, (fontSize * 1.3).rounded(.up)) }
    public var tileHeight: CGFloat { tileInset * 2 + titleHeight + titleGap + thumbnailHeight }
    public var tileRadius: CGFloat { max(panelRadius - panelPadding, 0) }
    public var thumbnailRadius: CGFloat { max(tileRadius - tileInset, 0) }
}

public struct GridLayout: Equatable, Sendable {
    /// Tile frames in a top-left-origin coordinate space, in entry order.
    public var frames: [CGRect]
    /// Entry indices per row, top to bottom.
    public var rows: [[Int]]
    public var contentSize: CGSize
    public var thumbnailHeight: CGFloat
    public var maxThumbnailWidth: CGFloat

    /// Lays tiles out left to right in rows of equal height, wrapping at `maxSize.width` and centring
    /// each row. `aspectRatios` holds width / height per entry; nil means a square icon tile.
    ///
    /// A tile is as tall whether two or twenty windows are listed. Content taller than
    /// `maxSize.height` is reported as is and left to the caller to scroll.
    public static func compute(aspectRatios: [CGFloat?], maxSize: CGSize, metrics m: GridMetrics) -> GridLayout {
        let innerWidth = max(maxSize.width - m.panelPadding * 2, 100)
        let tileHeight = m.tileHeight
        let thumbHeight = m.thumbnailHeight
        // From a square to twice as wide as tall: a tall narrow window still gets a tile wide enough
        // for a few words of its title, and a very wide one does not take a whole row.
        let minThumbWidth = thumbHeight
        let maxThumbWidth = min(thumbHeight * 2, innerWidth - m.tileInset * 2)
        var rows = [[Int]]()
        var widths = [CGFloat]()
        var rowWidths = [CGFloat]()
        var x = CGFloat(0)
        for (index, ratio) in aspectRatios.enumerated() {
            let ideal = ratio.map { thumbHeight * min(max($0, 0.1), 10) } ?? thumbHeight
            let width = min(max(ideal.rounded(), minThumbWidth), maxThumbWidth) + m.tileInset * 2
            widths.append(width)
            let needed = rows.isEmpty || rows[rows.count - 1].isEmpty ? width : x + m.tileSpacing + width
            if rows.isEmpty || (needed > innerWidth && !rows[rows.count - 1].isEmpty) {
                rows.append([index])
                rowWidths.append(width)
                x = width
            } else {
                rows[rows.count - 1].append(index)
                x = needed
                rowWidths[rowWidths.count - 1] = x
            }
        }
        let widest = rowWidths.max() ?? 0
        var frames = [CGRect](repeating: .zero, count: aspectRatios.count)
        for (rowIndex, row) in rows.enumerated() {
            var cursor = m.panelPadding + ((widest - rowWidths[rowIndex]) / 2).rounded()
            let y = m.panelPadding + CGFloat(rowIndex) * (tileHeight + m.tileSpacing)
            for index in row {
                frames[index] = CGRect(x: cursor, y: y, width: widths[index], height: tileHeight)
                cursor += widths[index] + m.tileSpacing
            }
        }
        let rowCount = CGFloat(max(rows.count, 1))
        let contentSize = CGSize(width: widest + m.panelPadding * 2,
                                 height: rowCount * tileHeight + (rowCount - 1) * m.tileSpacing + m.panelPadding * 2)
        return GridLayout(frames: frames, rows: rows, contentSize: contentSize,
                          thumbnailHeight: thumbHeight, maxThumbnailWidth: maxThumbWidth)
    }

    public enum Direction: Sendable { case next, previous, up, down }

    /// The index the selection moves to. Horizontal moves wrap around the whole list; vertical moves
    /// go to the horizontally nearest tile in the neighbouring row and wrap between first and last row.
    public func move(from index: Int, _ direction: Direction) -> Int {
        let count = frames.count
        guard count > 0 else { return 0 }
        let current = min(max(index, 0), count - 1)
        switch direction {
        case .next: return (current + 1) % count
        case .previous: return (current - 1 + count) % count
        case .up, .down:
            guard rows.count > 1, let row = rows.firstIndex(where: { $0.contains(current) }) else { return current }
            let target = (row + (direction == .down ? 1 : -1) + rows.count) % rows.count
            let x = frames[current].midX
            return rows[target].min { abs(frames[$0].midX - x) < abs(frames[$1].midX - x) } ?? current
        }
    }
}
