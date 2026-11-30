// Draws the app icon: a bust with an arrow going up above the head. Original artwork, no SF Symbols.
import AppKit
let size = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
NSGradient(starting: NSColor(red: 0.10, green: 0.15, blue: 0.13, alpha: 1), ending: NSColor(red: 0.05, green: 0.08, blue: 0.07, alpha: 1))!.draw(in: tile, angle: -90)
tile.addClip()
NSColor(red: 0.24, green: 0.82, blue: 0.40, alpha: 1).setFill()
NSBezierPath(ovalIn: NSRect(x: 410, y: 396, width: 204, height: 226)).fill()
let body = NSBezierPath()
body.move(to: NSPoint(x: 236, y: 90))
body.curve(to: NSPoint(x: 512, y: 352), controlPoint1: NSPoint(x: 236, y: 260), controlPoint2: NSPoint(x: 350, y: 352))
body.curve(to: NSPoint(x: 788, y: 90), controlPoint1: NSPoint(x: 674, y: 352), controlPoint2: NSPoint(x: 788, y: 260))
body.close()
body.fill()
let arrow = NSBezierPath()
arrow.lineWidth = 50
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 512, y: 686))
arrow.line(to: NSPoint(x: 512, y: 838))
arrow.move(to: NSPoint(x: 428, y: 758))
arrow.line(to: NSPoint(x: 512, y: 842))
arrow.line(to: NSPoint(x: 596, y: 758))
NSColor.white.setStroke()
arrow.stroke()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
