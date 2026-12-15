import Foundation
import CoreGraphics
import ImageIO

let dest = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func ink(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    func p(_ n: Int) -> CGFloat { CGFloat((hex >> n) & 255) / 255 }
    return CGColor(colorSpace: space, components: [p(16), p(8), p(0), alpha])!
}
for nominal in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = nominal * scale
        let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
        let rect = CGRect(x: 96, y: 96, width: 832, height: 832)
        let tile = CGPath(roundedRect: rect, cornerWidth: 188, cornerHeight: 188, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: .init(width: 0, height: -12), blur: 20, color: ink(0x001d32, 0.26))
        ctx.addPath(tile); ctx.setFillColor(ink(0x133758)); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(tile); ctx.clip()
        let gradient = CGGradient(colorsSpace: space, colors: [ink(0x167486), ink(0x113359), ink(0x0b1c39)] as CFArray,
                                  locations: [0, 0.55, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 225,y: 928), end: CGPoint(x: 720,y: 110), options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
        ctx.setLineCap(.round); ctx.setLineJoin(.round)
        ctx.setLineWidth(n < 64 ? 72 : 54)
        for radius: CGFloat in [480, 334] {
            ctx.setStrokeColor(ink(0xf1ffff, radius == 480 ? 1 : 0.88))
            ctx.addArc(center: CGPoint(x: 512, y: 291), radius: radius, startAngle: 0.29 * .pi, endAngle: 0.71 * .pi, clockwise: false)
            ctx.strokePath()
        }
        let line = [CGPoint(x: 232, y: 384), CGPoint(x: 371, y: 384), CGPoint(x: 437, y: 503),
                    CGPoint(x: 532, y: 259), CGPoint(x: 618, y: 442), CGPoint(x: 660, y: 384), CGPoint(x: 783, y: 384)]
        ctx.setStrokeColor(ink(0x55efcf)); ctx.addLines(between: line); ctx.strokePath()
        ctx.setFillColor(ink(0xadffeb)); ctx.fillEllipse(in: CGRect(x: 732,y: 333,width: 102,height: 102))
        let file = "icon_\(nominal)x\(nominal)" + (scale == 2 ? "@2x" : "") + ".png"
        let url = dest.appendingPathComponent(file)
        let target = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(target, ctx.makeImage()!, nil)
        guard CGImageDestinationFinalize(target) else { exit(1) }
    }
}
