import CoreGraphics

@main
enum LayoutChecks {
    static func main() {
        let landscape: CGFloat = 16.0 / 9
        let portrait: CGFloat = 9.0 / 16
        let ratios = [landscape, landscape, landscape, landscape, landscape, portrait]
        let rules = TrayRules()
        var checked = 0

        for (area, columns) in [(CGRect(x: -1_280, y: 120, width: 1_280, height: 800), 2),
                                (CGRect(x: 0, y: 50, width: 1_512, height: 920), 3),
                                (CGRect(x: 0, y: 0, width: 2_560, height: 1_409), 4)] {
            let anchor = CGPoint(x: area.maxX - 40, y: area.minY + 45)
            let normal = TrayLayout(ratios: ratios, rules: rules, area: area, proposedAnchor: anchor,
                                    normalHeight: 216, compact: false)
            let compact = TrayLayout(ratios: ratios, rules: rules, area: area, proposedAnchor: normal.anchor,
                                     normalHeight: 216, compact: true)
            let restored = TrayLayout(ratios: ratios, rules: rules, area: area, proposedAnchor: compact.anchor,
                                      normalHeight: 216, compact: false)
            precondition(normal.frames.count == 6 && normal.bar.maxX == normal.frames[0].maxX)
            precondition(normal.anchor == compact.anchor && restored.frames == normal.frames)
            precondition(compact.frames[0].height < normal.frames[0].height)
            precondition(normal.frames[columns].minY > normal.frames[0].minY)
            for i in normal.frames.indices {
                let frame = normal.frames[i]
                precondition(area.contains(frame))
                precondition(abs(frame.width - frame.height * ratios[i]) <= 2)
                if i % columns > 0 {
                    precondition(frame.maxX < normal.frames[i - 1].minX)
                    precondition(frame.minY == normal.frames[i - 1].minY)
                } else {
                    precondition(frame.maxX == normal.anchor.x)
                }
                let ax = TrayLayout.accessibilityFrame(frame, primaryTop: 1_440)
                precondition(ax.minY == 1_440 - frame.maxY)
            }
            checked += 1
        }

        let target = CGRect(x: 2_158, y: 1_162, width: 386, height: 216)
        let actual = CGRect(x: 2_277, y: 1_223, width: 267, height: 150)
        let usable = CGRect(x: 0, y: 31, width: 2_560, height: 1_409)
        let staging = TrayLayout.stagingOrigin(actual: actual, target: target, usable: usable)
        precondition(staging == target.origin)
        let shrinkStaging = TrayLayout.stagingOrigin(actual: target, target: actual, usable: usable)
        precondition(shrinkStaging.x + target.width <= usable.maxX)

        let toolbarWidth: CGFloat = 540
        let onePlayer = TrayLayout(ratios: [portrait], rules: rules, area: usable,
                                   proposedAnchor: CGPoint(x: usable.maxX, y: usable.minY),
                                   normalHeight: 216, compact: true, minimumBarWidth: toolbarWidth)
        precondition(onePlayer.bar.width == toolbarWidth && usable.contains(onePlayer.bar))
        precondition(onePlayer.frames[0].maxX == onePlayer.bar.maxX)
        print("Passed six-player layout on \(checked) display widths, Compact/Restore, resize staging, and the wider toolbar.")
    }
}
