import CoreGraphics

struct TrayRules: Equatable {
    var narrow = 2
    var medium = 3
    var wide = 4
    var gap = 8

    func columns(for usableWidth: CGFloat) -> Int {
        if usableWidth < 1_400 { return narrow }
        if usableWidth < 1_920 { return medium }
        return wide
    }
}

struct TrayLayout {
    static let margin: CGFloat = 16
    static let barHeight: CGFloat = 34
    static let minimumBarWidth: CGFloat = 252

    let anchor: CGPoint
    let bar: CGRect
    let frames: [CGRect]
    let widestRowRatio: CGFloat

    init(ratios: [CGFloat], rules: TrayRules, area available: CGRect,
         proposedAnchor: CGPoint, normalHeight: CGFloat, compact: Bool,
         minimumBarWidth: CGFloat = Self.minimumBarWidth) {
        let area = available.insetBy(dx: Self.margin, dy: Self.margin)
        let columns = rules.columns(for: available.width)
        let rows = stride(from: 0, to: ratios.count, by: columns).map {
            Array(ratios[$0..<min($0 + columns, ratios.count)])
        }
        let baseGap = CGFloat(rules.gap)
        widestRowRatio = rows.map { $0.reduce(0, +) }.max() ?? 1

        // Compute the normal fit first so Compact can share its bottom-right corner.
        let widthFit = rows.compactMap { row -> CGFloat? in
            let sum = row.reduce(0, +)
            guard sum > 0 else { return nil }
            return (area.width - baseGap * CGFloat(row.count - 1)) / sum
        }.min() ?? normalHeight
        let heightFit = rows.isEmpty ? normalHeight
            : (area.height - Self.barHeight - baseGap * CGFloat(rows.count)) / CGFloat(rows.count)
        let normal = max(1, min(normalHeight, widthFit, heightFit))
        let minimum = ratios.map { 88 / $0 }.reduce(88, max)
        let height = compact ? min(normal, max(normal * 0.72, minimum)) : normal
        let gap = baseGap * (height / normal)
        let normalWidth = rows.map {
            $0.reduce(0, +) * normal + baseGap * CGFloat($0.count - 1)
        }.max() ?? 0
        let normalTrayWidth = max(minimumBarWidth, normalWidth)
        let normalTrayHeight = Self.barHeight + CGFloat(rows.count) * (normal + baseGap)

        let anchor = CGPoint(
            x: min(area.maxX, max(area.minX + normalTrayWidth, proposedAnchor.x)).rounded(.down),
            y: max(area.minY, min(area.maxY - normalTrayHeight, proposedAnchor.y)).rounded(.up)
        )
        self.anchor = anchor
        let width = max(minimumBarWidth, rows.map {
            $0.reduce(0, +) * height + gap * CGFloat($0.count - 1)
        }.max() ?? 0).rounded(.up)
        bar = CGRect(x: anchor.x - width, y: anchor.y, width: width, height: Self.barHeight)
        frames = rows.enumerated().flatMap { rowIndex, ratios in
            var right = anchor.x
            let bottom = (anchor.y + Self.barHeight + gap + CGFloat(rowIndex) * (height + gap)).rounded()
            return ratios.map { ratio in
                let left = right - ratio * height
                let frame = CGRect(x: left.rounded(), y: bottom,
                                   width: right.rounded() - left.rounded(),
                                   height: height.rounded())
                right = left - gap
                return frame
            }
        }
    }

    static func accessibilityFrame(_ frame: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryTop - frame.maxY, width: frame.width, height: frame.height)
    }

    static func stagingOrigin(actual: CGRect, target: CGRect, usable: CGRect) -> CGPoint {
        // AppKit may clamp a resize at its current origin. Make room for both rectangles
        // before resizing, then move to the exact target once Firefox reports the new size.
        CGPoint(x: max(usable.minX, min(target.minX, usable.maxX - max(actual.width, target.width))),
                y: max(usable.minY, min(target.minY, usable.maxY - max(actual.height, target.height))))
    }
}
