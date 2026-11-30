// Draws the app icon: a bust inside detection corners. Original artwork, no SF Symbols.
import AppKit
let size = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
NSGradient(starting: NSColor(red: 0.10, green: 0.15, blue: 0.13, alpha: 1), ending: NSColor(red: 0.05, green: 0.08, blue: 0.07, alpha: 1))!.draw(in: tile, angle: -90)
tile.addClip()
NSColor(red: 0.24, green: 0.82, blue: 0.40, alpha: 1).setFill()
NSBezierPath(ovalIn: NSRect(x: 402, y: 500, width: 220, height: 250)).fill()
let body = NSBezierPath()
body.move(to: NSPoint(x: 236, y: 90))
body.curve(to: NSPoint(x: 512, y: 424), controlPoint1: NSPoint(x: 236, y: 320), controlPoint2: NSPoint(x: 350, y: 424))
body.curve(to: NSPoint(x: 788, y: 90), controlPoint1: NSPoint(x: 674, y: 424), controlPoint2: NSPoint(x: 788, y: 320))
body.close()
body.fill()
let corners = NSBezierPath()
corners.lineWidth = 26
corners.lineCapStyle = .round
corners.lineJoinStyle = .round
let (l, r, b, t, k) = (322.0, 702.0, 452.0, 812.0, 70.0)
for (x, y, dx, dy) in [(l, t, 1.0, -1.0), (r, t, -1.0, -1.0), (l, b, 1.0, 1.0), (r, b, -1.0, 1.0)] {
    corners.move(to: NSPoint(x: x + dx * k, y: y))
    corners.line(to: NSPoint(x: x, y: y))
    corners.line(to: NSPoint(x: x, y: y + dy * k))
}
NSColor.white.setStroke()
corners.stroke()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
