import AVFoundation
import AppKit

// MARK: - Style

enum Style {
    static let green = NSColor(red: 0.24, green: 0.82, blue: 0.40, alpha: 1)
    static let orange = NSColor(red: 1.00, green: 0.62, blue: 0.16, alpha: 1)
    static let red = NSColor(red: 0.95, green: 0.27, blue: 0.23, alpha: 1)
    static var flat = false   // --render: a plain background, because blur cannot be drawn to a file

    static func headline(_ size: CGFloat) -> NSFont {
        let f = NSFont.systemFont(ofSize: size, weight: .bold)
        return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? f
    }
    static func label(_ text: String, _ font: NSFont, alpha: CGFloat = 1) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.font = font
        l.textColor = NSColor.white.withAlphaComponent(alpha)
        l.isSelectable = false
        return l
    }
    static func stack(_ views: [NSView], vertical: Bool = true, spacing: CGFloat, align: NSLayoutConstraint.Attribute? = nil) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = vertical ? .vertical : .horizontal
        s.spacing = spacing
        if let align { s.alignment = align }
        return s
    }
}

// MARK: - Cards

/// Frosted glass, floating over everything, full-screen apps included, without taking keyboard focus.
func makeCard(size: NSSize, tint: NSColor? = nil, radius: CGFloat = 24, corner: Bool = false) -> (panel: NSPanel, view: NSView) {
    let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
    let origin = corner ? NSPoint(x: screen.maxX - size.width - 16, y: screen.maxY - size.height - 16)
                        : NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
    let panel = NSPanel(contentRect: NSRect(origin: origin, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .screenSaver
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.appearance = NSAppearance(named: .vibrantDark)
    let glass = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
    glass.material = .hudWindow
    glass.blendingMode = .behindWindow
    glass.state = .active
    let mask = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) {
        NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill()
        return true
    }
    mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
    glass.maskImage = mask
    let view = NSView(frame: glass.bounds)
    view.wantsLayer = true
    view.layer?.cornerRadius = radius
    view.layer?.cornerCurve = .continuous
    view.layer?.borderWidth = 1
    view.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
    let base = NSColor(red: 0.10, green: 0.11, blue: 0.11, alpha: 1)
    let color = tint ?? base.withAlphaComponent(0.55)
    view.layer?.backgroundColor = (Style.flat ? base.blended(withFraction: color.alphaComponent, of: color.withAlphaComponent(1))! : color).cgColor
    if Style.flat { panel.contentView = view } else {
        glass.addSubview(view)
        panel.contentView = glass
    }
    return (panel, view)
}

/// Quick fade in, so it does not startle. Closing is always instant.
func present(_ panel: NSPanel) {
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
}

func center(_ content: NSView, in view: NSView) {
    content.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(content)
    NSLayoutConstraint.activate([content.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                                 content.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
}

/// Headline, one line, and a row of big buttons of the same width.
func messageCard(_ title: String, _ detail: String, scale: Double, tint: NSColor? = nil, buttons: [BigButton]) -> NSPanel {
    let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
    let width = max(560, screen.width * scale)
    let (panel, view) = makeCard(size: NSSize(width: width, height: width * 0.52), tint: tint)
    let heading = Style.label(title, Style.headline(buttons.count > 2 ? 38 : width / 8.5))
    let text = Style.label(detail, .systemFont(ofSize: 18), alpha: 0.8)
    let row = Style.stack(buttons, vertical: false, spacing: 12)
    row.distribution = .fillEqually
    row.widthAnchor.constraint(equalToConstant: min(width - 80, buttons.count > 2 ? 520 : 440)).isActive = true
    let stack = Style.stack([heading, text, row], spacing: 10, align: .centerX)
    stack.setCustomSpacing(30, after: text)
    center(stack, in: view)
    return panel
}

/// The red pill for calls and videos. Asks macOS to keep it out of recordings; sharing one window or one app
/// leaves it out, sharing the whole screen can show it.
func pill(_ title: String, tint: NSColor, click: @escaping () -> Void) -> NSPanel {
    let (panel, view) = makeCard(size: NSSize(width: 136, height: 34), tint: tint, radius: 17, corner: true)
    let dot = NSView()
    dot.wantsLayer = true
    dot.layer?.backgroundColor = NSColor.white.cgColor
    dot.layer?.cornerRadius = 4
    dot.widthAnchor.constraint(equalToConstant: 8).isActive = true
    dot.heightAnchor.constraint(equalToConstant: 8).isActive = true
    center(Style.stack([dot, Style.label(title, Style.headline(15))], vertical: false, spacing: 8, align: .centerY), in: view)
    panel.sharingType = .none
    view.addGestureRecognizer(Click(click))
    return panel
}

/// First start and training: what the camera sees on the left, what to do on the right.
final class LessonCard {
    static let picture = NSSize(width: 440, height: 330), column: CGFloat = 320
    let panel: NSPanel
    private let caption = Style.label("", .systemFont(ofSize: 14, weight: .semibold), alpha: 0.6)
    private let heading = Style.label("", Style.headline(40))
    private let text = Style.label("", .systemFont(ofSize: 17), alpha: 0.85)
    private let ring = Ring(), dots = Dots()

    init(live: LiveView, content: ((LessonCard) -> [NSView])) {
        let pad: CGFloat = 28, gap: CGFloat = 32
        let card = makeCard(size: NSSize(width: pad * 2 + Self.picture.width + gap + Self.column, height: pad * 2 + Self.picture.height))
        panel = card.panel
        live.frame = NSRect(origin: NSPoint(x: pad, y: pad), size: Self.picture)
        live.autoresizingMask = []
        live.layer?.cornerRadius = 14
        card.view.addSubview(live)
        let views = content(self), stack = Style.stack(views, spacing: 14, align: .leading)
        stack.setCustomSpacing(26, after: views[views.count - 2])
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.view.leadingAnchor, constant: pad + Self.picture.width + gap),
            stack.widthAnchor.constraint(equalToConstant: Self.column),
            stack.centerYAnchor.constraint(equalTo: card.view.centerYAnchor)])
        [heading, text].forEach { $0.preferredMaxLayoutWidth = Self.column }
    }
    static func training(live: LiveView, rounds: Int, stop: @escaping () -> Void) -> LessonCard {
        LessonCard(live: live) {
            let row = Style.stack([$0.ring, $0.text], vertical: false, spacing: 18, align: .centerY)
            $0.text.preferredMaxLayoutWidth = column - Ring.side - 18
            $0.dots.count = rounds
            return [$0.dots, $0.caption, $0.heading, row, BigButton("Stop", primary: false, action: stop)]
        }
    }
    static func intro(live: LiveView, sensitivity: Int, changed: @escaping (Int) -> Void,
                      start: @escaping () -> Void, later: @escaping () -> Void) -> LessonCard {
        LessonCard(live: live) {
            $0.heading.stringValue = "Show me\nyour posture"
            $0.heading.font = Style.headline(36)
            $0.text.stringValue = "5 rounds: sit upright, then slouch. You get 7 seconds to read and move, then hold still for 4. No mouse needed."
            let row = Style.stack([BigButton("Start", primary: true, action: start), BigButton("Later", primary: false, action: later)], vertical: false, spacing: 12)
            row.distribution = .fillEqually
            row.widthAnchor.constraint(equalToConstant: column).isActive = true
            return [$0.heading, $0.text, SensitivitySlider(sensitivity, color: .white, size: 12, width: 96, changed: changed), row]
        }
    }
    func update(caption: String, title: String, text: String, number: Int, left: Double, round: Int, color: NSColor) {
        self.caption.stringValue = caption
        heading.stringValue = title
        heading.textColor = color
        self.text.stringValue = text
        ring.show(number, left: left, color: color)
        dots.show(round, color: color)
    }
}

/// A countdown: the number, inside a ring that empties.
final class Ring: NSView {
    static let side: CGFloat = 76
    private let track = CAShapeLayer(), arc = CAShapeLayer(), number = Style.label("", Style.headline(28))
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side))
        wantsLayer = true
        widthAnchor.constraint(equalToConstant: Self.side).isActive = true
        heightAnchor.constraint(equalToConstant: Self.side).isActive = true
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: Self.side / 2, y: Self.side / 2), radius: Self.side / 2 - 4, startAngle: .pi / 2, endAngle: -1.5 * .pi, clockwise: true)
        for l in [track, arc] {
            l.path = path
            l.fillColor = nil
            l.lineWidth = 6
            l.lineCap = .round
            layer?.addSublayer(l)
        }
        track.strokeColor = NSColor.white.withAlphaComponent(0.12).cgColor
        center(number, in: self)
    }
    required init?(coder: NSCoder) { fatalError() }
    func show(_ n: Int, left: Double, color: NSColor) {
        number.stringValue = "\(n)"
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.strokeColor = color.cgColor
        arc.strokeEnd = left
        CATransaction.commit()
    }
}

/// One dot per round.
final class Dots: NSStackView {
    var count = 0 {
        didSet {
            spacing = 7
            for _ in 0..<count {
                let d = NSView()
                d.wantsLayer = true
                d.layer?.cornerRadius = 4
                d.widthAnchor.constraint(equalToConstant: 8).isActive = true
                d.heightAnchor.constraint(equalToConstant: 8).isActive = true
                addArrangedSubview(d)
            }
        }
    }
    func show(_ round: Int, color: NSColor) {
        for (i, d) in arrangedSubviews.enumerated() {
            d.layer?.backgroundColor = (i + 1 < round ? NSColor.white : i + 1 == round ? color : NSColor.white.withAlphaComponent(0.2)).cgColor
        }
    }
}

// MARK: - Controls

/// How big a slouch must be to open the popup: 5 steps.
final class SensitivitySlider: NSStackView {
    private var changed: (Int) -> Void = { _ in }
    convenience init(_ value: Int, color: NSColor, size: CGFloat, width: CGFloat, changed: @escaping (Int) -> Void) {
        func label(_ t: String) -> NSTextField {
            let l = NSTextField(labelWithString: t)
            l.font = .systemFont(ofSize: size)
            l.textColor = color
            return l
        }
        let slider = NSSlider(value: Double(value), minValue: 0, maxValue: 4, target: nil, action: nil)
        slider.numberOfTickMarks = 5
        slider.allowsTickMarkValuesOnly = true
        slider.widthAnchor.constraint(equalToConstant: width).isActive = true
        slider.setAccessibilityLabel("Sensitivity")
        self.init(views: [label("Popup: big slouches"), slider, label("small ones too")])
        spacing = 8
        self.changed = changed
        slider.target = self
        slider.action = #selector(moved)
    }
    @objc private func moved(_ s: NSSlider) { changed(Int(s.doubleValue.rounded())) }
}

final class Click: NSClickGestureRecognizer {
    private var run: () -> Void = {}
    convenience init(_ run: @escaping () -> Void) {
        self.init(target: nil, action: nil)
        self.run = run
        target = self
        action = #selector(fire)
    }
    @objc private func fire() { run() }
}

final class BigButton: NSButton {
    private var action_: () -> Void = {}
    convenience init(_ title: String, primary: Bool, action: @escaping () -> Void) {
        self.init(frame: .zero)
        action_ = action
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.white.withAlphaComponent(primary ? 1 : 0.18).cgColor
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 18, weight: .semibold),
            .foregroundColor: primary ? NSColor.black : NSColor.white])
        target = self
        self.action = #selector(fire)
        heightAnchor.constraint(equalToConstant: 56).isActive = true
        widthAnchor.constraint(greaterThanOrEqualToConstant: attributedTitle.size().width + 48).isActive = true
    }
    @objc private func fire() { action_() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Live view

/// Mirrored camera picture with the silhouette, face points, shoulder line and hands on top.
final class LiveView: NSView {
    private let lamp = CALayer(), person = CALayer(), lineLayer = CAShapeLayer(), dots = CAShapeLayer(), hands = CAShapeLayer()
    static let size = NSSize(width: 144, height: 108)
    var preview: AVCaptureVideoPreviewLayer?

    init(session: AVCaptureSession?) {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        layer?.masksToBounds = true
        if let session {
            let p = AVCaptureVideoPreviewLayer(session: session)
            p.videoGravity = .resizeAspectFill
            layer?.addSublayer(p)
            preview = p
        }
        person.transform = CATransform3DMakeScale(-1, 1, 1)   // mirrored, like the picture
        layer?.addSublayer(person)
        lineLayer.fillColor = nil
        lineLayer.lineWidth = 1.5
        hands.fillColor = NSColor.systemBlue.cgColor
        [lineLayer, dots, hands].forEach { $0.opacity = 0.8 }
        lamp.frame = CGRect(x: 0, y: 0, width: 8, height: 8)
        lamp.cornerRadius = 4
        lamp.zPosition = 1
        layer?.addSublayer(lamp)
        [lineLayer, dots, hands].forEach { layer?.addSublayer($0) }
        show(nil, aspect: 4 / 3, slouching: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ([preview, lineLayer, dots, hands] as [CALayer?]).forEach { $0?.frame = bounds }
        lamp.position = CGPoint(x: 12, y: bounds.height - 12)
        CATransaction.commit()
    }

    // Double arrows near the edges.
    private static let edge: CGFloat = 6
    /// In its own window, not inside the training card.
    private var alone: Bool { window?.contentView === self }
    override var mouseDownCanMoveWindow: Bool { alone }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { setCursor(event) }
    override func mouseEntered(with event: NSEvent) { setCursor(event) }
    override func cursorUpdate(with event: NSEvent) { setCursor(event) }
    override func mouseExited(with event: NSEvent) { if alone { NSCursor.arrow.set() } }
    private func setCursor(_ event: NSEvent) {
        guard alone else { return }
        Self.position(convert(event.locationInWindow, from: nil), in: bounds)
            .map { NSCursor.frameResize(position: $0, directions: .all).set() } ?? NSCursor.arrow.set()
    }
    static func position(_ p: NSPoint, in b: NSRect) -> NSCursor.FrameResizePosition? {
        let left = p.x < b.minX + edge, right = p.x > b.maxX - edge, bottom = p.y < b.minY + edge, top = p.y > b.maxY - edge
        switch (left, right, bottom, top) {
        case (true, _, true, _): return .bottomLeft
        case (true, _, _, true): return .topLeft
        case (_, true, true, _): return .bottomRight
        case (_, true, _, true): return .topRight
        case (true, _, _, _): return .left
        case (_, true, _, _): return .right
        case (_, _, true, _): return .bottom
        case (_, _, _, true): return .top
        default: return nil
        }
    }

    /// Green upright, orange a little slouched (silent), red a big slouch.
    func show(_ s: Sighting?, aspect: CGFloat, slouching: Bool?, big: Bool = true, tint: NSColor? = nil) {
        let verdict = (tint ?? slouching.map { !$0 ? Style.green : big ? Style.red : Style.orange } ?? .systemGray).usingColorSpace(.deviceRGB)!
        let color = verdict.cgColor
        let bottomLeft = mirrored(CGPoint(x: 1, y: 0), aspect: aspect, in: bounds.size)
        let topRight = mirrored(CGPoint(x: 0, y: 1), aspect: aspect, in: bounds.size)
        let fill = s?.silhouette?.image(red: verdict.redComponent, green: verdict.greenComponent, blue: verdict.blueComponent, alpha: 0.4)
        let line = CGMutablePath(), points = CGMutablePath(), joints = CGMutablePath()
        if let s {
            func dot(_ p: CGPoint, _ r: CGFloat, in points: CGMutablePath) {
                let c = mirrored(p, aspect: aspect, in: bounds.size)
                points.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
            let r = max(0.8, bounds.width / 300)
            s.points.forEach { dot($0, r, in: points) }
            s.shoulders.forEach { dot($0, r * 3, in: points) }
            s.hands.forEach { dot($0, r * 1.5, in: joints) }
            if s.shoulders.count == 2 {
                line.addLines(between: s.shoulders.map { mirrored($0, aspect: aspect, in: bounds.size) })
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        person.frame = CGRect(x: bottomLeft.x, y: bottomLeft.y, width: topRight.x - bottomLeft.x, height: topRight.y - bottomLeft.y)
        person.contents = fill
        lineLayer.lineWidth = max(1.5, bounds.width / 260)
        lineLayer.path = line
        dots.path = points
        hands.path = joints
        lineLayer.strokeColor = color
        dots.fillColor = color
        lamp.backgroundColor = color
        CATransaction.commit()
    }
}
