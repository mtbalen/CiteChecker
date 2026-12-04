// Draws CiteChecker's icon (Resources/AppIcon.icns): the scales of justice, cream with gold pans, in a thin gold ring
// on a deep navy tile.
// Run: swift scripts/make-icon.swift (needs iconutil, which comes with macOS).
import AppKit

func draw(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * s, y: y * s) }
    func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: (x - w / 2) * s, y: (y - h / 2) * s, width: w * s, height: h * s))
    }
    func shape(_ points: [(CGFloat, CGFloat)]) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: p(points[0].0, points[0].1))
        for point in points.dropFirst() { path.line(to: p(point.0, point.1)) }
        path.close()
        return path
    }
    let white = NSColor(srgbRed: 0.95, green: 0.94, blue: 0.91, alpha: 1)
    let gold = NSColor(srgbRed: 0.80, green: 0.66, blue: 0.38, alpha: 1)

    // The tile: deep navy, lit a little from above. Apple's grid leaves a margin of about 100 points at 1024.
    let tile = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(colors: [NSColor(srgbRed: 0.17, green: 0.23, blue: 0.36, alpha: 1),
                        NSColor(srgbRed: 0.07, green: 0.09, blue: 0.16, alpha: 1)])!.draw(in: tilePath, angle: -90)
    NSGraphicsContext.saveGraphicsState()
    tilePath.addClip()

    // A thin gold ring, as on a seal.
    gold.withAlphaComponent(0.85).setStroke()
    let ring = oval(512, 512, 640, 640)
    ring.lineWidth = 10 * s
    ring.stroke()

    // The scales: a pillar on a foot, a finial, a beam, and a gold pan hung from each end by two cords.
    white.setFill()
    white.setStroke()
    NSBezierPath(rect: NSRect(x: 500 * s, y: 300 * s, width: 24 * s, height: 390 * s)).fill()
    NSBezierPath(roundedRect: NSRect(x: 410 * s, y: 280 * s, width: 204 * s, height: 30 * s), xRadius: 10 * s,
                 yRadius: 10 * s).fill()
    oval(512, 702, 44, 44).fill()
    let beam = NSBezierPath()
    beam.move(to: p(330, 650))
    beam.line(to: p(694, 650))
    beam.lineWidth = 20 * s
    beam.lineCapStyle = .round
    beam.stroke()
    for x in [345, 679] as [CGFloat] {
        let cords = NSBezierPath()
        cords.move(to: p(x, 650))
        cords.line(to: p(x - 75, 470))
        cords.move(to: p(x, 650))
        cords.line(to: p(x + 75, 470))
        cords.lineWidth = 6 * s
        cords.stroke()
        let pan = NSBezierPath()
        pan.move(to: p(x - 95, 470))
        pan.curve(to: p(x + 95, 470), controlPoint1: p(x - 80, 400), controlPoint2: p(x + 80, 400))
        pan.close()
        gold.setFill()
        pan.fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try! draw(CGFloat(points * scale)).representation(using: .png, properties: [:])!
            .write(to: set.appendingPathComponent(name))
    }
}
let out = root.appendingPathComponent("Resources/AppIcon.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", set.path, "-o", out.path]
try! iconutil.run()
iconutil.waitUntilExit()
try! draw(512).representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent("Resources/AppIcon.png"))
print(out.path)
