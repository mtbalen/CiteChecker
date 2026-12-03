// Draws CiteChecker's icon (Resources/AppIcon.icns): a tuxedo cat's head, as on a seal (black, with a white blaze
// and shirt front, amber eyes, a pink nose), in a thin gold ring on a deep navy tile.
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
    let black = NSColor(srgbRed: 0.05, green: 0.06, blue: 0.08, alpha: 1)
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

    // The cat's head, a silhouette: ears, a broad crown narrowing to the chin.
    NSGraphicsContext.saveGraphicsState()
    oval(512, 512, 620, 620).addClip()
    black.setFill()
    let head = NSBezierPath()
    head.move(to: p(512, 318))
    head.curve(to: p(296, 430), controlPoint1: p(410, 318), controlPoint2: p(300, 352))   // the left cheek
    head.curve(to: p(338, 600), controlPoint1: p(292, 500), controlPoint2: p(312, 560))
    head.line(to: p(352, 752))                                                           // the left ear
    head.line(to: p(462, 664))
    head.curve(to: p(562, 664), controlPoint1: p(495, 676), controlPoint2: p(529, 676))   // the crown
    head.line(to: p(672, 752))                                                           // the right ear
    head.line(to: p(686, 600))
    head.curve(to: p(728, 430), controlPoint1: p(712, 560), controlPoint2: p(732, 500))
    head.curve(to: p(512, 318), controlPoint1: p(724, 352), controlPoint2: p(614, 318))   // the right cheek
    head.close()
    head.fill()
    // A faint rim, so the black head stands off the navy.
    NSColor(white: 1, alpha: 0.10).setStroke()
    head.lineWidth = 5 * s
    head.stroke()
    // Shoulders, and the white shirt front below the chin.
    oval(512, 150, 560, 330).fill()
    white.setFill()
    let bib = NSBezierPath()
    bib.move(to: p(462, 300))
    bib.curve(to: p(512, 175), controlPoint1: p(470, 245), controlPoint2: p(492, 200))
    bib.curve(to: p(562, 300), controlPoint1: p(532, 200), controlPoint2: p(554, 245))
    bib.close()
    bib.fill()
    // The blaze: a narrow white stripe down the face, widening over the muzzle.
    let blaze = NSBezierPath()
    blaze.move(to: p(512, 640))
    blaze.curve(to: p(476, 440), controlPoint1: p(498, 560), controlPoint2: p(480, 480))
    blaze.curve(to: p(442, 378), controlPoint1: p(456, 420), controlPoint2: p(442, 400))
    blaze.curve(to: p(512, 326), controlPoint1: p(442, 345), controlPoint2: p(476, 326))
    blaze.curve(to: p(582, 378), controlPoint1: p(548, 326), controlPoint2: p(582, 345))
    blaze.curve(to: p(548, 440), controlPoint1: p(582, 400), controlPoint2: p(568, 420))
    blaze.curve(to: p(512, 640), controlPoint1: p(544, 480), controlPoint2: p(526, 560))
    blaze.close()
    blaze.fill()
    NSGraphicsContext.restoreGraphicsState()

    // A small pink nose at the top of the muzzle: a rounded triangle, point down.
    let nose = NSBezierPath()
    nose.move(to: p(470, 440))
    nose.curve(to: p(554, 440), controlPoint1: p(492, 456), controlPoint2: p(532, 456))
    nose.curve(to: p(512, 388), controlPoint1: p(552, 420), controlPoint2: p(528, 394))
    nose.curve(to: p(470, 440), controlPoint1: p(496, 394), controlPoint2: p(472, 420))
    nose.close()
    NSColor(srgbRed: 0.86, green: 0.56, blue: 0.60, alpha: 1).setFill()
    nose.fill()

    // Eyes: almond shapes in amber, with narrow pupils.
    for (x, lean) in [(420.0, 1.0), (604.0, -1.0)] as [(CGFloat, CGFloat)] {
        let eye = NSBezierPath()
        eye.move(to: p(x - 46, 492 + 6 * lean))
        eye.curve(to: p(x + 46, 492 - 6 * lean), controlPoint1: p(x - 22, 532), controlPoint2: p(x + 24, 532))
        eye.curve(to: p(x - 46, 492 + 6 * lean), controlPoint1: p(x + 24, 456), controlPoint2: p(x - 22, 456))
        eye.close()
        NSColor(srgbRed: 0.93, green: 0.72, blue: 0.27, alpha: 1).setFill()
        eye.fill()
        black.setFill()
        oval(x, 492, 12, 58).fill()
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
