// Finder uses the same point coordinates for both resolutions.
import AppKit

func draw() {
    let canvas = NSRect(x: 0, y: 0, width: 660, height: 420)
    func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    let gold = color(0xffcd81)
    NSGradient(colors: [color(0xff776b), color(0x8f396f), color(0x291a49), color(0x120f2c)])!
        .draw(in: canvas, angle: 90)
    func title(_ string: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, tint: NSColor) {
        let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                   .foregroundColor: tint]
        string.draw(at: NSPoint(x: 330 - string.size(withAttributes: style).width / 2, y: y), withAttributes: style)
    }
    title("Andrew’s Visualizer", y: 341, size: 32, weight: .bold, tint: color(0xfff5ea))
    title("Drag the app into Applications", y: 313, size: 16, weight: .medium, tint: gold)
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 287, y: 224))
    arrow.line(to: NSPoint(x: 373, y: 224))
    arrow.move(to: NSPoint(x: 353, y: 244))
    arrow.line(to: NSPoint(x: 373, y: 224))
    arrow.line(to: NSPoint(x: 353, y: 204))
    arrow.lineWidth = 5
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    gold.setStroke()
    arrow.stroke()

    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(ovalIn: NSRect(x: 274, y: 2, width: 112, height: 112)).addClip()
    gold.setFill()
    for y in stride(from: 10, through: 80, by: 10) {
        NSRect(x: 274, y: y, width: 112, height: y == 80 ? 36 : 2 + y / 12).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    // A pixel skyline framing the striped sun on the app icon.
    for layer in 0...1 {
        for i in 0..<33 {
            let x = i * 20
            let h = 12 + (i * 37 + layer * 23) % (16 + abs(i - 16) * 5) * (3 - layer) / 3
            color(layer == 0 ? 0x622457 : 0x160f32).setFill()
            NSRect(x: x, y: 0, width: 20, height: h).fill()
            if layer == 1 {
                gold.setFill()
                for y in stride(from: 5, to: h - 4, by: 7) {
                    for j in 0...2 where (i * 7 + j * 3 + y) % 5 < 2 {
                        NSRect(x: x + 3 + j * 6, y: y, width: 2, height: 3).fill()
                    }
                }
            }
        }
    }
}
for scale in 1...2 {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 660 * scale, pixelsHigh: 420 * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: 660, height: 420)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    let suffix = scale == 1 ? ".png" : "@2x.png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + suffix))
}
