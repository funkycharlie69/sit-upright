import AppKit
let img = NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { r in
    NSColor(red: 0.10, green: 0.22, blue: 0.42, alpha: 1).setFill()
    NSBezierPath(roundedRect: r.insetBy(dx: 90, dy: 90), xRadius: 190, yRadius: 190).fill()
    let cfg = NSImage.SymbolConfiguration(pointSize: 480, weight: .medium).applying(.init(paletteColors: [.white]))
    if let s = NSImage(systemSymbolName: "chair.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        s.draw(in: NSRect(x: 512 - s.size.width / 2, y: 512 - s.size.height / 2, width: s.size.width, height: s.size.height))
    }
    return true
}
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
