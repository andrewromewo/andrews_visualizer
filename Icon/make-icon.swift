// Draws the app icon: a dancer in front of a striped sun. Run Icon/make-icon.sh to rebuild it.
import AppKit

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

func draw(size: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    func gradient(_ colors: [CGColor], from: CGPoint, to: CGPoint) {
        c.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!, start: from, end: to, options: [])
    }

    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.35))
    c.addPath(tile); c.setFillColor(color(0x1A1240)); c.fillPath()
    c.restoreGState()
    c.addPath(tile); c.clip()
    gradient([color(0x17103A), color(0x5A1F63), color(0xE0366F)], from: p(512, 924), to: p(512, 100))

    // Sun, cut into stripes toward the bottom.
    let sun = CGRect(x: 512 - 318, y: 548 - 318, width: 636, height: 636)
    c.saveGState()
    c.setShadow(offset: .zero, blur: 90, color: color(0xFF5C8A, 0.9))
    c.addEllipse(in: sun); c.setFillColor(color(0xFF7A6B)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    let bands = CGMutablePath()
    var y: CGFloat = 866, gap: CGFloat = 0
    while y > 220 {
        let height: CGFloat = y > 520 ? 346 : 46
        bands.addRect(CGRect(x: 180, y: y - height, width: 664, height: height))
        gap += 6
        y -= height + gap
    }
    c.setFillColor(color(0xC22F68)); c.fillEllipse(in: sun)
    c.addPath(bands); c.clip()
    c.addEllipse(in: sun); c.clip()
    gradient([color(0xFFE08A), color(0xFFA35E), color(0xFF4F78)], from: p(512, 866), to: p(512, 230))
    c.restoreGState()

    // Equalizer dance floor.
    let bars: [(CGFloat, Int)] = [(70, 0x39D5F2), (118, 0x39D5F2), (88, 0x7B8CFF), (60, 0xB57BFF), (74, 0xFF6FB5),
                                  (58, 0xFFB35C), (92, 0xFFD36B), (124, 0xFFD36B), (78, 0xFF8A5C)]
    for (i, bar) in bars.enumerated() {
        c.setFillColor(color(bar.1))
        c.addPath(CGPath(roundedRect: CGRect(x: 146 + CGFloat(i) * 82.5, y: 60, width: 62, height: 60 + bar.0),
                         cornerWidth: 14, cornerHeight: 14, transform: nil))
        c.fillPath()
    }

    // The dancer: each limb is a smooth curve that tapers from one width to another.
    c.setFillColor(color(0x140C33))
    func limb(_ points: [CGPoint], _ widths: [CGFloat]) {
        for i in 0..<points.count - 1 {
            let a = points[max(i - 1, 0)], b = points[i], d = points[i + 1], e = points[min(i + 2, points.count - 1)]
            for step in 0...80 {
                let t = CGFloat(step) / 80
                func curve(_ a: CGFloat, _ b: CGFloat, _ d: CGFloat, _ e: CGFloat) -> CGFloat {
                    let m = (d - a) * 0.32, n = (e - b) * 0.32, t2 = t * t, t3 = t2 * t
                    return (2 * t3 - 3 * t2 + 1) * b + (t3 - 2 * t2 + t) * m + (3 * t2 - 2 * t3) * d + (t3 - t2) * n
                }
                let r = (widths[i] * (1 - t) + widths[i + 1] * t) / 2
                c.fillEllipse(in: CGRect(x: curve(a.x, b.x, d.x, e.x) - r, y: curve(a.y, b.y, d.y, e.y) - r, width: r * 2, height: r * 2))
            }
        }
    }
    c.saveGState()                                                                  // head, tipped back
    c.translateBy(x: 462, y: 752); c.rotate(by: 0.28)
    c.fillEllipse(in: CGRect(x: -45, y: -56, width: 90, height: 112))
    c.restoreGState()
    limb([p(470, 710), p(486, 650)], [36, 44])                                      // neck
    limb([p(438, 634), p(556, 652)], [46, 46])                                      // shoulders
    limb([p(496, 622), p(516, 540), p(486, 462)], [118, 84, 112])                   // chest, waist, hips
    limb([p(556, 652), p(652, 706), p(700, 818), p(716, 850)], [48, 40, 28, 24])    // arm to the sky
    limb([p(438, 634), p(338, 604), p(262, 690), p(240, 716)], [48, 40, 28, 24])    // arm thrown back
    limb([p(464, 450), p(436, 330), p(360, 206), p(318, 196)], [82, 58, 34, 26])    // standing leg
    limb([p(512, 452), p(652, 418), p(640, 272), p(686, 242)], [84, 60, 34, 26])    // kicking leg
    return c.makeImage()!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        let png = NSBitmapImageRep(cgImage: draw(size: points * scale)).representation(using: .png, properties: [:])!
        try png.write(to: folder.appendingPathComponent(name))
    }
}
