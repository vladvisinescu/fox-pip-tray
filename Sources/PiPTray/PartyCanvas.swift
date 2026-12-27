import AppKit
import QuartzCore

final class PartyCanvas: NSView {
    private let wall = CALayer()
    private var ids: [CGWindowID] = []
    private var images: [CGWindowID: CGImage] = [:]
    private var tiles: [CGWindowID: [CALayer]] = [:]
    private var renderedSize = CGSize.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        wall.masksToBounds = true
        layer?.insertSublayer(wall, at: 0)
    }

    required init?(coder: NSCoder) { nil }

    func setSources(_ ids: [CGWindowID]) {
        guard ids != self.ids else { return }
        self.ids = ids
        images = images.filter { ids.contains($0.key) }
        rebuild()
    }

    func updateFrame(_ frame: CGImage, for id: CGWindowID) {
        images[id] = frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for tile in tiles[id, default: []] { tile.contents = frame }
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        if bounds.size != renderedSize { rebuild() }
    }

    private func rebuild() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        renderedSize = bounds.size
        wall.frame = bounds
        wall.sublayers = []
        tiles.removeAll()
        let sources = ids.compactMap { id in images[id].map { (id: id, image: $0) } }
        guard !sources.isEmpty, bounds.width > 0, bounds.height > 0 else { return }

        let rows = max(4, min(8, Int((bounds.height / 200).rounded())))
        let targetHeight = bounds.height / CGFloat(rows)
        let aspects = sources.map { CGFloat($0.image.width) / CGFloat($0.image.height) }.sorted()
        let typicalAspect = min(1.75, max(0.65, aspects[aspects.count / 2]))
        let columns = max(3, min(12, Int((bounds.width / (targetHeight * typicalAspect)).rounded())))
        let cellWidth = bounds.width / CGFloat(columns)
        let gap = min(4, cellWidth * 0.06)
        let tileWidth = cellWidth - gap
        let scale = window?.backingScaleFactor ?? 1

        var bag: [Int] = []
        var previous: Int?
        var directions = (0..<columns).map { _ in Bool.random() }
        if directions.allSatisfy({ $0 == directions[0] }) {
            directions[Int.random(in: directions.indices)].toggle()
        }
        for (column, up) in directions.enumerated() {
            let track = CALayer()
            track.anchorPoint = .zero
            track.position = CGPoint(x: CGFloat(column) * cellWidth, y: 0)
            wall.addSublayer(track)

            var columnTiles: [(source: Int, frame: CGRect)] = []
            var height: CGFloat = 0
            while height < bounds.height {
                if bag.isEmpty {
                    bag = Array(sources.indices).shuffled()
                    if bag.count > 1, bag.last == previous { bag.swapAt(0, bag.count - 1) }
                }
                let index = bag.removeLast()
                previous = index
                let image = sources[index].image
                let tileHeight = tileWidth * CGFloat(image.height) / CGFloat(image.width)
                let frame = CGRect(x: gap / 2, y: height + gap / 2, width: tileWidth, height: tileHeight)
                columnTiles.append((index, frame))
                height += tileHeight + gap
            }
            track.bounds = CGRect(x: 0, y: 0, width: cellWidth, height: height)

            // Repeat below the column so it wraps at the same position in either direction.
            for (index, frame) in columnTiles {
                let source = sources[index]
                for offset in [-height, 0] {
                    let tile = CALayer()
                    tile.frame = frame.offsetBy(dx: 0, dy: offset)
                    tile.contents = source.image
                    tile.contentsGravity = .resizeAspect
                    tile.contentsScale = scale
                    track.addSublayer(tile)
                    tiles[source.id, default: []].append(tile)
                }
            }

            let motion = CABasicAnimation(keyPath: "position.y")
            motion.fromValue = up ? 0 : height
            motion.toValue = up ? height : 0
            motion.duration = Double(height) / Double.random(in: 7...14)
            motion.beginTime = track.convertTime(CACurrentMediaTime(), from: nil)
                - Double.random(in: 0..<motion.duration)
            motion.timingFunction = CAMediaTimingFunction(name: .linear)
            motion.repeatCount = .infinity
            track.add(motion, forKey: "drift")
        }
    }
}
