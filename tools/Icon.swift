// Draw the icon at each macOS size with Core Graphics, without external assets.
import AppKit

func color(_ n: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat(n >> 8 & 255) / 255,
            blue: CGFloat(n & 255) / 255, alpha: 1)
}

func icon(_ size: Int) -> Data {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size) / 1024
    c.translateBy(x: 0, y: CGFloat(size))
    c.scaleBy(x: scale, y: -scale)
    func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(x:x,y:y,width:w,height:h), cornerWidth:r, cornerHeight:r, transform:nil)
    }
    func shape(_ pts: [(CGFloat,CGFloat)], _ hex: Int, radius: CGFloat = 0) {
        c.beginPath()
        c.addLines(between: pts.map { CGPoint(x:$0.0,y:$0.1) })
        c.closePath()
        c.setFillColor(color(hex))
        c.setStrokeColor(color(hex))
        c.setLineJoin(.round)
        c.setLineWidth(radius * 2)
        c.drawPath(using: radius > 0 ? .fillStroke : .fill)
    }
    func gradient(_ path: CGPath, _ a: Int, _ b: Int) {
        c.saveGState()
        c.addPath(path)
        c.clip()
        let box = path.boundingBox
        c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [color(a),color(b)] as CFArray,
                                       locations: nil)!, start: box.origin, end: CGPoint(x: box.maxX, y: box.maxY), options: [])
        c.restoreGState()
    }
    let base = rounded(100,100,824,824,190)
    c.saveGState()
    c.setShadow(offset: CGSize(width:0,height:-10), blur:22, color:CGColor(gray:0,alpha:0.32))
    c.addPath(base)
    c.fillPath()
    c.restoreGState()
    gradient(base,0x353363,0x100F2E)
    // A folded paper fox, with a bright player in the foreground.
    for side in 0...1 {
        c.saveGState()
        if side == 1 { c.translateBy(x:984,y:0); c.scaleBy(x:-1,y:1) }
        shape([(230,244),(430,363),(270,509)],0xFF9545,radius:16)
        shape([(263,299),(398,380),(284,466)],0x9E2947,radius:5)
        shape([(223,552),(370,349),(493,347),(493,753)],side == 0 ? 0xFF9439 : 0xFF6832,radius:9)
        shape([(212,555),(369,347),(493,748)],side == 0 ? 0xFF692E : 0xEB422D)
        shape([(212,555),(332,538),(494,655),(494,759)],side == 0 ? 0xFFF9E5 : 0xFFE5C8)
        shape([(341,497),(415,523),(408,546),(380,542)],0x261939,radius:6)
        c.restoreGState()
    }
    shape([(452,688),(532,688),(492,738)],0x241733,radius:10)
    let player = rounded(577,583,260,197,47)
    c.addPath(player)
    c.setStrokeColor(color(0x1B1638))
    c.setLineWidth(36)
    c.strokePath()
    gradient(player,0x74F4E6,0x27BADC)
    shape([(686,644),(686,719),(748,681)],0x17203F,radius:11)
    return NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png,properties:[:])!
}

let dest = URL(fileURLWithPath:CommandLine.arguments[1])
for n in [16,32,128,256,512] {
    for factor in 1...2 {
        let suffix = factor == 1 ? "" : "@2x"
        try icon(n*factor).write(to: dest.appendingPathComponent("icon_\(n)x\(n)\(suffix).png"))
    }
}
