// Draws the app icon: xcrun swift Resources/make-icon.swift <output.png>
import AppKit

let n = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ h: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func vertical(_ colors: [CGColor], _ stops: [CGFloat], from top: CGFloat, to bottom: CGFloat) {
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)!,
                         start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom),
                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: rgb(0x000000, 0.32))
c.addPath(shape); c.setFillColor(rgb(0x2B2553)); c.fillPath()
c.restoreGState()

c.addPath(shape); c.clip()
vertical([rgb(0x2B2553), rgb(0x7D3F78), rgb(0xE9785F), rgb(0xFFC27A)], [0, 0.38, 0.72, 1], from: 924, to: 400)

// Sun with rings spreading outwards: the picture that moves.
let sun = CGPoint(x: 512, y: 540)
for (i, r) in [CGFloat(205), 285, 370, 460].enumerated() {
    c.setStrokeColor(rgb(0xFFE3B5, 0.50 - CGFloat(i) * 0.11)); c.setLineWidth(15)
    c.strokeEllipse(in: CGRect(x: sun.x - r, y: sun.y - r, width: 2 * r, height: 2 * r))
}
c.setFillColor(rgb(0xFFF0CF)); c.fillEllipse(in: CGRect(x: sun.x - 132, y: sun.y - 132, width: 264, height: 264))

// Three flowing ridges, far to near.
let ridges: [(base: CGFloat, amp: CGFloat, waves: CGFloat, phase: CGFloat, top: Int, bottom: Int)] = [
    (500, 44, 1.25, 0.4, 0xB4527A, 0x8A3F74), (388, 54, 1.05, 2.5, 0x6A3470, 0x4B2A66), (258, 50, 0.9, 5.2, 0x2F2358, 0x171436),
]
for r in ridges {
    let p = CGMutablePath(); p.move(to: CGPoint(x: 90, y: 90))
    for x in stride(from: CGFloat(90), through: 934, by: 4) {
        let t = (x - 90) / 844 * 2 * .pi * r.waves + r.phase
        p.addLine(to: CGPoint(x: x, y: r.base + r.amp * sin(t) + r.amp * 0.28 * sin(2.1 * t + 1)))
    }
    p.addLine(to: CGPoint(x: 934, y: 90)); p.closeSubpath()
    c.saveGState(); c.addPath(p); c.clip()
    vertical([rgb(r.top), rgb(r.bottom)], [0, 1], from: r.base + r.amp, to: r.base - 170)
    c.restoreGState()
}
let png = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
