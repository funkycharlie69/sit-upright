import AVFoundation
import AppKit
import ServiceManagement
import Vision

func uptime() -> Double { ProcessInfo.processInfo.systemUptime }

// MARK: - Camera

final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera")
    private var device: AVCaptureDevice?
    private var lastFrame = 0.0, interval = 2.0, wanted = false, landmarks = false
    /// Attached once, before the camera first starts: attaching or detaching it while the camera starts
    /// on its own queue crashes AVFoundation. Hidden means disabled, on that queue.
    weak var preview: AVCaptureVideoPreviewLayer?
    private var previewOn = false
    func showPreview(_ on: Bool) { queue.async { self.previewOn = on; self.applyPreview() } }
    private func applyPreview() {
        guard let c = preview?.connection else { return }
        if c.isEnabled != previewOn { c.isEnabled = previewOn }
        if c.isVideoMirroringSupported, !c.isVideoMirrored {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = true
        }
    }
    var onSighting: ((Sighting?, CGFloat) -> Void)?   // and the image aspect ratio

    func set(interval: Double, landmarks: Bool) {
        queue.async { self.interval = interval; self.landmarks = landmarks }
    }
    func start() {
        queue.async {
            self.wanted = true
            if self.session.inputs.isEmpty { self.configure() }
            self.applyPreview()
            if !self.session.inputs.isEmpty, !self.session.isRunning {
                self.session.startRunning()
                self.slowDown()
            }
        }
    }
    func stop() { queue.async { self.wanted = false; self.session.stopRunning() } }
    /// Camera plugged in, unplugged, or failed.
    func reload() {
        queue.async {
            guard self.wanted else { return }
            self.session.stopRunning()
            self.session.inputs.forEach(self.session.removeInput)
            self.session.outputs.forEach(self.session.removeOutput)
            self.start()
        }
    }
    private func configure() {
        // Built-in first, then USB. Never the iPhone.
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external],
                                                     mediaType: .video, position: .unspecified).devices
        guard let device = found.first(where: { $0.deviceType == .builtInWideAngleCamera }) ?? found.first,
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
        if session.canAddInput(input) { session.addInput(input) }
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        self.device = device
    }
    /// Starting the session can reset the frame rate, so this runs after it.
    private func slowDown() {
        guard let device else { return }
        // Slowest rate the camera supports, but not below 4 fps.
        if let range = device.activeFormat.videoSupportedFrameRateRanges.min(by: { $0.minFrameRate < $1.minFrameRate }),
           (try? device.lockForConfiguration()) != nil {
            let fps = min(max(4, range.minFrameRate), range.maxFrameRate)
            let duration = fps == range.minFrameRate ? range.maxFrameDuration
                         : CMTime(value: 1000, timescale: Int32(fps * 1000))
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            device.unlockForConfiguration()
            NSLog("Sit Upright: camera at %.1f fps (supports %.1f-%.1f)", 1 / device.activeVideoMinFrameDuration.seconds,
                  range.minFrameRate, range.maxFrameRate)
        }
    }
    func captureOutput(_ o: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from c: AVCaptureConnection) {
        let now = uptime()
        guard now - lastFrame >= interval * 0.9 else { return }
        lastFrame = now
        let seen = Sighting.detect(VNImageRequestHandler(cmSampleBuffer: buffer, orientation: .up), landmarks: landmarks)
        let size = CMSampleBufferGetFormatDescription(buffer).map(CMVideoFormatDescriptionGetDimensions)
        let aspect = size.map { CGFloat($0.width) / CGFloat($0.height) } ?? 4 / 3
        DispatchQueue.main.async { self.onSighting?(seen, aspect) }
    }
}

// MARK: - Panels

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
        if color == .white { slider.appearance = NSAppearance(named: .darkAqua) }
        slider.numberOfTickMarks = 5
        slider.allowsTickMarkValuesOnly = true
        slider.widthAnchor.constraint(equalToConstant: width).isActive = true
        slider.setAccessibilityLabel("Sensitivity")
        self.init(views: [label("Popup: only big slouches"), slider, label("small ones too")])
        spacing = 10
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
        layer?.cornerRadius = 12
        layer?.backgroundColor = primary ? NSColor.white.cgColor : NSColor.white.withAlphaComponent(0.2).cgColor
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 20, weight: .semibold),
            .foregroundColor: primary ? NSColor.black : NSColor.white])
        target = self
        self.action = #selector(fire)
        heightAnchor.constraint(equalToConstant: 56).isActive = true
        widthAnchor.constraint(equalToConstant: attributedTitle.size().width + 56).isActive = true
    }
    @objc private func fire() { action_() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Floats over everything, full-screen apps included, without taking keyboard focus.
func makePanel(_ title: String, _ detail: String, color: NSColor, scale: Double, tiny: Bool = false, extra: NSView? = nil, buttons: [BigButton]) -> NSPanel {
    let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
    let size = NSSize(width: max(680, screen.width * scale), height: max(340, screen.height * scale))
    let frame = tiny ? NSRect(x: screen.maxX - 156, y: screen.maxY - 52, width: 140, height: 36)   // top right corner
                     : NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2, width: size.width, height: size.height)
    let panel = NSPanel(contentRect: frame,
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .screenSaver
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
    view.wantsLayer = true
    view.layer?.backgroundColor = color.cgColor
    view.layer?.cornerRadius = tiny ? 10 : 28
    let heading = NSTextField(labelWithString: title)
    heading.tag = 1
    heading.font = .systemFont(ofSize: tiny ? 15 : max(44, size.width / 15), weight: .bold)
    heading.textColor = .white
    let text = NSTextField(labelWithString: detail)
    text.tag = 2
    text.alignment = .center
    text.maximumNumberOfLines = 2
    text.font = .systemFont(ofSize: 20)
    text.textColor = .white
    let row = NSStackView(views: buttons)
    row.spacing = 16
    let stack = NSStackView(views: tiny ? [heading] : [heading, text, extra, row].compactMap { $0 })
    stack.orientation = .vertical
    stack.spacing = 22
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                                 stack.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
    panel.contentView = view
    return panel
}

// MARK: - Live view

/// Mirrored camera picture with the silhouette, face points, shoulder line and hands on top.
final class LiveView: NSView {
    private let person = CALayer(), lineLayer = CAShapeLayer(), dots = CAShapeLayer(), hands = CAShapeLayer()
    static let size = NSSize(width: 144, height: 108)
    var preview: AVCaptureVideoPreviewLayer?

    init(session: AVCaptureSession?) {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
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
        [lineLayer, dots, hands].forEach { layer?.addSublayer($0) }
        show(nil, aspect: 4 / 3, slouching: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ([preview, lineLayer, dots, hands] as [CALayer?]).forEach { $0?.frame = bounds }
        CATransaction.commit()
    }

    // Double arrows near the edges.
    private static let edge: CGFloat = 6
    override var mouseDownCanMoveWindow: Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { setCursor(event) }
    override func mouseEntered(with event: NSEvent) { setCursor(event) }
    override func cursorUpdate(with event: NSEvent) { setCursor(event) }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }
    private func setCursor(_ event: NSEvent) {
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
    func show(_ s: Sighting?, aspect: CGFloat, slouching: Bool?, big: Bool = true) {
        let verdict = (slouching.map { !$0 ? NSColor.systemGreen : big ? .systemRed : .systemOrange } ?? .systemGray).usingColorSpace(.deviceRGB)!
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
            let r = max(0.8, bounds.width / 180)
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
        lineLayer.path = line
        dots.path = points
        hands.path = joints
        lineLayer.strokeColor = color
        dots.fillColor = color
        CATransaction.commit()
    }
}

// MARK: - App

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let camera = Camera()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SitUpright/learned.json")
    private var learner = Learner(), nagger = Nagger()
    private var recent: [(t: Double, p: Posture)] = []
    private var nagPanel: NSPanel?, askPanel: NSPanel?
    private var beforeAsking: Posture?
    private var livePanel: NSWindow?
    private lazy var liveView = LiveView(session: camera.session)
    private var trainer: Trainer?, trainPanel: NSPanel?, offeredTraining = false
    private var introPanel: NSPanel?, choicePanel: NSPanel?, choiceUntil = 0.0
    private var quiet = Quiet(), detecting = false, lookedAt = 0.0
    private let detector = DispatchQueue(label: "activity", qos: .utility)
    /// "open --args -autoPause NO" ignores calls and videos (for demos: a screen recording uses the microphone).
    private let autoPause: Bool = {
        UserDefaults.standard.register(defaults: ["autoPause": true])
        return UserDefaults.standard.bool(forKey: "autoPause")
    }()
    private var sensitivity: Int {
        get { UserDefaults.standard.object(forKey: "sensitivity") as? Int ?? 2 }
        set { UserDefaults.standard.set(newValue, forKey: "sensitivity"); nagger.sensitivity = newValue }
    }
    /// During calls: false = camera off and nothing on screen, true = live view and tiny popup.
    private var duringCalls: Bool {
        get { UserDefaults.standard.bool(forKey: "duringCalls") }
        set { UserDefaults.standard.set(newValue, forKey: "duringCalls") }
    }
    /// During videos: nil = never chosen (camera off), false = camera off, true = tiny popup.
    private var tiny: Bool? {
        get { UserDefaults.standard.object(forKey: "tinyPopup") as? Bool }
        set { UserDefaults.standard.set(newValue, forKey: "tinyPopup") }
    }
    private var liveOn: Bool = {
        UserDefaults.standard.register(defaults: ["liveView": true])
        return UserDefaults.standard.bool(forKey: "liveView")
    }()
    private var askedAt = 0.0
    private var paused = false, locked = false, asleep = false, blocked = false
    private var status = "Starting"

    func applicationDidFinishLaunching(_ n: Notification) {
        if let data = try? Data(contentsOf: file) {
            if let saved = try? JSONDecoder().decode(Learner.self, from: data) { learner = saved }
            else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("bad-\(Int(Date().timeIntervalSince1970))")) }
        }
        nagger.sensitivity = sensitivity
        item.menu = NSMenu()
        item.menu?.delegate = self
        setStatus("Starting", "chair.fill")

        let ws = NSWorkspace.shared.notificationCenter, dn = DistributedNotificationCenter.default()
        func on(_ c: NotificationCenter, _ name: String, _ f: @escaping () -> Void) {
            c.addObserver(forName: .init(name), object: nil, queue: .main) { _ in f() }
        }
        on(ws, NSWorkspace.screensDidSleepNotification.rawValue) { self.asleep = true; self.refresh() }
        on(ws, NSWorkspace.screensDidWakeNotification.rawValue) { self.asleep = false; self.refresh() }
        on(dn, "com.apple.screenIsLocked") { self.locked = true; self.refresh() }
        on(dn, "com.apple.screenIsUnlocked") { self.locked = false; self.refresh() }
        // Cameras only: headphones and microphones send these too.
        for n in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) {
                if ($0.object as? AVCaptureDevice)?.hasMediaType(.video) == true { self.camera.reload() }
            }
        }
        on(.default, AVCaptureSession.runtimeErrorNotification.rawValue) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.camera.reload() }
        }
        camera.preview = liveView.preview
        camera.onSighting = { [weak self] in self?.saw($0, aspect: $1) }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in self.lookAround(); self.tick() }.tolerance = 0.3
        AVCaptureDevice.requestAccess(for: .video) { ok in
            DispatchQueue.main.async { self.blocked = !ok; self.refresh() }
        }
    }

    private var busy: Bool { quiet.label != nil }
    private var running: Bool { !paused && !locked && !asleep && !blocked && !hushed }
    /// A call or a video is on, and the settings say to stay off.
    private var hushed: Bool { busy && (quiet.call ? !duringCalls : tiny != true) }

    /// Calls and videos. Off the main thread, in case the audio system is slow to answer.
    private func lookAround() {
        guard autoPause, !detecting, uptime() - lookedAt >= 1.8 else { return }   // every other tick
        lookedAt = uptime()
        detecting = true
        let inCall = quiet.call
        detector.async {
            let seen = Activity.now(inCall: inCall)
            DispatchQueue.main.async {
                self.detecting = false
                let now = uptime()
                let wasCall = self.quiet.call
                guard self.quiet.update(seen, now: now) else { return }
                if self.busy { self.goQuiet() } else if self.quiet.lasted >= 60, !wasCall { self.offerChoice(now) }
                self.refresh()
            }
        }
    }
    /// Everything on screen goes away. A training or first start that was cut short is offered again later.
    private func goQuiet() {
        closeAsk()
        if trainer != nil || introPanel != nil { stopTraining(); offeredTraining = false }
        closeChoice()
        showNag(false)
    }
    /// After the first video, once: what to do next time. Until then, camera off.
    private func offerChoice(_ now: Double) {
        guard tiny == nil, !paused, !locked, !asleep, !blocked, choicePanel == nil else { return }
        choiceUntil = now + 60
        choicePanel = App.choice { self.tiny = $0; self.closeChoice(); self.refresh() }
        choicePanel?.orderFrontRegardless()
    }
    private func closeChoice() { choicePanel?.orderOut(nil); choicePanel = nil }
    static func choice(_ done: @escaping (Bool) -> Void) -> NSPanel {
        makePanel("I paused during that", "Next video: stay off, or show a tiny popup when you slouch?\nFor calls, see the menu.",
                  color: NSColor(red: 0.10, green: 0.22, blue: 0.42, alpha: 0.97), scale: 0.45,
                  buttons: [BigButton("Stay off", primary: true, action: { done(false) }),
                            BigButton("Tiny popup", primary: false, action: { done(true) })])
    }
    private func refresh() {
        recent = []
        if running { camera.start() } else { camera.stop() }
        tick()
    }
    private func saw(_ s: Sighting?, aspect: CGFloat) {
        guard running else { return }
        if let s { recent.append((uptime(), s.posture)) }
        tick()
        // Last second only, so the colour reacts right away.
        (livePanel?.contentView as? LiveView)?.show(s, aspect: aspect, slouching: current(1).flatMap { learner.isSlouching($0) },
                                                      big: current(1).flatMap { learner.amount($0) }.map { nagger.isBig($0, already: nagger.visible) } ?? false)
    }
    private func current(_ seconds: Double) -> Posture? {
        let t = uptime()
        return Posture.median(recent.filter { t - $0.t <= seconds }.map(\.p))
    }

    private func tick() {
        let now = uptime()
        recent.removeAll { now - $0.t > 7 }
        let posture = current(nagger.visible ? 1.5 : 6) ?? current(6)
        let slouching = posture.flatMap { learner.isSlouching($0) }, amount = posture.flatMap { learner.amount($0) }
        let big = amount.map { nagger.isBig($0, already: nagger.visible) } ?? false

        if choicePanel != nil, now >= choiceUntil || paused || locked || asleep { closeChoice() }   // ignored: asked again next time
        if introPanel != nil {
            nagger.update(nil, now: now)
            if !running { stopTraining(); offeredTraining = false }
        } else if trainer != nil {
            nagger.update(nil, now: now)
            if running { trainStep(now) } else { stopTraining() }
        } else if askPanel != nil {
            // Ignored question: give up after a minute.
            if !running || (posture == nil && now - askedAt > 20) || now - askedAt > 60 {
                closeAsk()
            }
            nagger.update(nil, now: now)
        } else {
            nagger.update(running ? amount : nil, now: now)
            // Never asks by itself. Only the training is offered, once per launch, until a slouch is learned.
            if running, !busy, choicePanel == nil, posture != nil, !nagger.visible, !offeredTraining,
               !learner.slouched.contains(where: { $0.neck != nil }) { showIntro() }
        }
        showNag(nagger.visible)
        showLive(liveOn && !paused && !blocked && (!busy || quiet.call && duringCalls))
        livePanel?.sharingType = busy ? .none : .readOnly   // asks macOS to keep it out of recordings during a call
        if !running { (livePanel?.contentView as? LiveView)?.show(nil, aspect: 4 / 3, slouching: nil) }
        // Covered by other windows: nothing to draw, so save the work.
        let watched = livePanel?.occlusionState.contains(.visible) ?? false
        camera.set(interval: watched ? 0.2 : nagger.visible || askPanel != nil || trainer != nil ? 0.25 : 2, landmarks: watched)

        if blocked { setStatus("Camera blocked", "video.slash") }
        else if paused { setStatus("Paused", "pause.circle") }
        else if hushed { setStatus("Paused: \(quiet.label!)", "pause.circle") }
        else if posture == nil { setStatus("Can't see you", "person.slash") }
        else if slouching == nil { setStatus("Not trained yet, see the menu", "questionmark.circle") }
        else if big { setStatus("Slouching", "exclamationmark.triangle.fill") }
        else if slouching! { setStatus("Slouching a little", "chair.fill") }
        else { setStatus("Upright", "chair.fill") }
    }
    private func setStatus(_ text: String, _ symbol: String) {
        guard text != status || item.button?.image == nil else { return }
        status = text
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        if item.button?.image == nil { item.button?.title = "Posture" }
        item.button?.toolTip = "Sit Upright: \(text)"
    }

    // MARK: live view

    private func showLive(_ show: Bool) {
        if show, livePanel == nil {
            let view = liveView
            camera.showPreview(true)
            // An ordinary window: other windows can cover it.
            // Titled, with the title bar hidden, so that macOS shows its resize arrows.
            let panel = NSWindow(contentRect: view.frame, styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            panel.title = "Sit Upright"
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.titlebarSeparatorStyle = .none
            for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { panel.standardWindowButton(b)?.isHidden = true }
            // "open --args -liveOnTop YES" keeps it above everything, full-screen apps included (for demos).
            let onTop = UserDefaults.standard.bool(forKey: "liveOnTop")
            panel.level = onTop ? .floating : .normal
            panel.collectionBehavior = onTop ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.canJoinAllSpaces]
            panel.contentAspectRatio = LiveView.size
            panel.contentMinSize = NSSize(width: 96, height: 72)
            panel.contentMaxSize = NSSize(width: 960, height: 720)
            panel.isReleasedWhenClosed = false
            panel.isMovableByWindowBackground = true
            panel.backgroundColor = .black
            panel.contentView = view
            let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            panel.setFrameOrigin(NSPoint(x: screen.maxX - view.frame.width - 16, y: screen.minY + 16))
            panel.setFrameUsingName("liveView")   // where it was last left, and how big
            panel.setFrameAutosaveName("liveView")
            panel.orderFrontRegardless()
            livePanel = panel
        } else if !show, let p = livePanel {
            camera.showPreview(false)
            p.contentView = nil
            p.orderOut(nil)
            p.setFrameAutosaveName("")
            livePanel = nil
        }
    }
    @objc private func toggleLive() {
        liveOn.toggle()
        UserDefaults.standard.set(liveOn, forKey: "liveView")
        tick()
    }

    // MARK: popup

    private func showNag(_ show: Bool) {
        if show, nagPanel == nil {
            nagPanel = busy ? App.tinyNag { self.nagger.close(now: uptime()); self.tick() } : App.nag(close: { self.nagger.close(now: uptime()); self.tick() },
                               wrong: { if let p = self.current(1.5) { self.learn(p, true) }
                                        self.nagger.close(now: uptime()); self.tick() })
            nagPanel?.orderFrontRegardless()
        } else if !show, let p = nagPanel { p.orderOut(nil); nagPanel = nil }
    }
    /// Calls and videos, if chosen. Asks macOS to keep it out of recordings; sharing one window or one app
    /// leaves it out, sharing the whole screen can show it.
    static func tinyNag(close: @escaping () -> Void) -> NSPanel {
        let panel = makePanel("Sit upright", "", color: NSColor(red: 0.75, green: 0.13, blue: 0.13, alpha: 0.96), scale: 0,
                              tiny: true, buttons: [])
        panel.sharingType = .none
        panel.contentView?.addGestureRecognizer(Click(close))
        return panel
    }
    static func nag(close: @escaping () -> Void, wrong: @escaping () -> Void) -> NSPanel {
        makePanel("Sit upright", "This closes by itself when you do.", color: NSColor(red: 0.75, green: 0.13, blue: 0.13, alpha: 0.96),
                  scale: 0.65, buttons: [BigButton("Close", primary: true, action: close),
                                         BigButton("I am upright, learn this", primary: false, action: wrong)])
    }

    // MARK: question

    private func ask() {
        guard askPanel == nil, trainer == nil, introPanel == nil, !busy else { return }
        nagger.update(nil, now: uptime())
        showNag(false)
        beforeAsking = current(6)
        askedAt = uptime()
        askPanel = App.question(yes: { self.answer(wasSlouched: false) }, now: { self.answer(wasSlouched: true) },
                                skip: { self.closeAsk(); self.tick() })
        askPanel?.orderFrontRegardless()
        tick()
    }
    static func question(yes: @escaping () -> Void, now: @escaping () -> Void, skip: @escaping () -> Void) -> NSPanel {
        makePanel("Are you sitting upright?", "If not, sit upright first, then click \u{201C}Now I am\u{201D}.",
                  color: NSColor(red: 0.10, green: 0.22, blue: 0.42, alpha: 0.97), scale: 0.45,
                  buttons: [BigButton("Yes", primary: true, action: yes), BigButton("Now I am", primary: true, action: now),
                            BigButton("Not now", primary: false, action: skip)])
    }
    private func answer(wasSlouched: Bool) {
        guard let p = current(1.5) else { return }   // face not visible: keep asking
        if wasSlouched, let before = beforeAsking { learn(before, false) }
        learn(p, true)                               // last, so it wins if the two are identical
        closeAsk()
        tick()
    }
    private func closeAsk() { askPanel?.orderOut(nil); askPanel = nil; beforeAsking = nil }
    private func learn(_ p: Posture, _ isUpright: Bool) {
        learner.learn(p, isUpright: isUpright)
        save()
    }
    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(learner).write(to: file, options: .atomic)
        } catch { NSLog("Sit Upright: save failed: \(error)") }
    }

    // MARK: guided training

    /// First start: nothing begins until they have read this and clicked.
    private func showIntro() {
        guard introPanel == nil, trainer == nil else { return }
        offeredTraining = true
        introPanel = App.intro(sensitivity, changed: { self.sensitivity = $0 }, start: { self.begin(first: true) }, later: { self.stopTraining() })
        introPanel?.orderFrontRegardless()
        tick()
    }
    static func intro(_ sensitivity: Int, changed: @escaping (Int) -> Void, start: @escaping () -> Void, later: @escaping () -> Void) -> NSPanel {
        makePanel("Show me your posture", "5 rounds: sit upright, then slouch. Each time you have 7 seconds to\nread and move, then hold still for 4. Your mouse isn't needed.",
                  color: NSColor(red: 0.10, green: 0.22, blue: 0.42, alpha: 0.97), scale: 0.45,
                  extra: SensitivitySlider(sensitivity, color: .white, size: 17, width: 220, changed: changed),
                  buttons: [BigButton("Start", primary: true, action: start), BigButton("Later", primary: false, action: later)])
    }
    @objc private func startTraining() { begin(first: false) }
    private func begin(first: Bool) {
        guard trainer == nil, !busy else { return }
        offeredTraining = true
        closeAsk()
        closeChoice()
        closeIntro()
        trainer = Trainer(now: uptime(), first: first)
        trainPanel = App.training { self.stopTraining() }
        trainPanel?.orderFrontRegardless()
        tick()
    }
    static func training(stop: @escaping () -> Void) -> NSPanel {
        makePanel("Sit upright", "Sit upright the way you want to\nGet ready", color: NSColor(red: 0.10, green: 0.40, blue: 0.22, alpha: 0.97),
                  scale: 0.45, buttons: [BigButton("Stop", primary: false, action: stop)])
    }
    private func trainStep(_ now: Double) {
        guard var t = trainer else { return }
        let example = t.update(current(1), now: now)
        trainer = t
        if let example {
            learn(example.posture, example.upright)
            NSSound(named: "Tink")?.play()
        }
        if t.done { stopTraining(); return }
        guard let view = trainPanel?.contentView else { return }
        let poses = ["Lean toward the screen", "Round your back", "Slide down in the chair", "Push your head forward", "Slump the way you usually do"]
        let pose = t.wantsUpright ? "Sit upright the way you want to" : poses[(t.round - 1) % poses.count]
        let state = current(1) == nil ? "I can't see your face"
                  : t.needsDifference ? "too close to the last pose, change more"
                  : t.reading(now) ? "get into position: \(t.countdown(now))" : "hold still: \(t.countdown(now))"
        (view.viewWithTag(1) as? NSTextField)?.stringValue = t.wantsUpright ? "Sit upright" : "Slouch"
        (view.viewWithTag(2) as? NSTextField)?.stringValue = "\(pose)\nRound \(t.round) of \(t.rounds), \(state)"
        view.layer?.backgroundColor = (t.wantsUpright ? NSColor(red: 0.10, green: 0.40, blue: 0.22, alpha: 0.97)
                                                      : NSColor(red: 0.62, green: 0.30, blue: 0.05, alpha: 0.97)).cgColor
    }
    private func closeIntro() { introPanel?.orderOut(nil); introPanel = nil }
    private func stopTraining() {
        trainer = nil
        closeIntro()
        trainPanel?.orderOut(nil)
        trainPanel = nil
    }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ sel: Selector?, on: Bool = false) {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = self
            i.state = on ? .on : .off
            menu.addItem(i)
        }
        add(status, nil)
        add("Learned: \(learner.upright.count) upright, \(learner.slouched.count) slouched", nil)
        menu.addItem(.separator())
        if blocked { add("Allow the camera in System Settings", #selector(openSettings)) }
        else {
            if running, !busy, current(6) != nil { add("Ask me now", #selector(askNow)) }
            if running, !busy, trainer == nil, introPanel == nil { add("Train: 10 upright, 10 slouched", #selector(startTraining)) }
            add(paused ? "Resume" : "Pause (camera off)", #selector(togglePause))
        }
        let box = SensitivitySlider(sensitivity, color: .labelColor, size: 12, width: 110) { self.sensitivity = $0 }
        box.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 6, right: 14)
        box.frame.size = box.fittingSize
        let sliderItem = NSMenuItem()
        sliderItem.view = box
        menu.addItem(sliderItem)
        add("Stay on during calls (tiny popup)", #selector(toggleCalls), on: duringCalls)
        add("Tiny popup during videos", #selector(toggleTiny), on: tiny == true)
        add("Live view", #selector(toggleLive), on: liveOn)
        add("Open at login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        add("Forget everything learned", #selector(forget))
        menu.addItem(.separator())
        add("Buy me a coffee ☕", #selector(openCoffee))
        let quit = NSMenuItem(title: "Quit Sit Upright", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }
    @objc private func askNow() { ask() }
    @objc private func toggleCalls() { duringCalls.toggle(); showNag(false); refresh() }
    @objc private func toggleTiny() { tiny = tiny != true; showNag(false); refresh() }
    @objc private func togglePause() { paused.toggle(); refresh() }
    /// Opens Stripe's payment page in the browser. The app itself connects to nothing.
    @objc private func openCoffee() {
        NSWorkspace.shared.open(URL(string: "https://buy.stripe.com/4gM28s1cVb3D8hfdBgasg0e")!)
    }
    @objc private func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
    }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
    }
    @objc private func forget() {
        let a = NSAlert()
        a.messageText = "Forget everything learned?"
        a.addButton(withTitle: "Forget")
        a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        learner = Learner()
        save()
        closeAsk()
        stopTraining()
        offeredTraining = false
        tick()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if let i = CommandLine.arguments.firstIndex(of: "--render"), CommandLine.arguments.count > i + 1 {
    // Draws both panels to PNG files and exits. No camera.
    for (name, panel) in [("popup", App.nag(close: {}, wrong: {})), ("question", App.question(yes: {}, now: {}, skip: {})),
                          ("training", App.training {}), ("intro", App.intro(2, changed: { _ in }, start: {}, later: {})),
                          ("choice", App.choice { _ in }), ("tiny", App.tinyNag {})] {
        let v = panel.contentView!
        v.layoutSubtreeIfNeeded()
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]).appendingPathComponent(name + ".png"))
    }
    // Optional photo: live view in green and red.
    if CommandLine.arguments.count > i + 2, let img = NSImage(contentsOfFile: CommandLine.arguments[i + 2]),
       let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
        let aspect = CGFloat(cg.width) / CGFloat(cg.height)
        let seen = Sighting.detect(VNImageRequestHandler(cgImage: cg), landmarks: true)
        for (name, slouching) in [("live-green", false), ("live-red", true)] {
            let v = LiveView(session: nil), k: CGFloat = 5
            v.layout()
            v.show(seen, aspect: aspect, slouching: slouching)
            let ctx = CGContext(data: nil, width: 720, height: 540, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.scaleBy(x: k, y: k)
            let o = mirrored(CGPoint(x: 1, y: 0), aspect: aspect, in: v.bounds.size)
            let e = mirrored(CGPoint(x: 0, y: 1), aspect: aspect, in: v.bounds.size)
            ctx.saveGState()
            ctx.translateBy(x: o.x + e.x, y: 0); ctx.scaleBy(x: -1, y: 1)
            ctx.draw(cg, in: CGRect(x: o.x, y: o.y, width: e.x - o.x, height: e.y - o.y))
            ctx.restoreGState()
            v.layer!.backgroundColor = nil
            v.layer!.render(in: ctx)
            try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
                .write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]).appendingPathComponent(name + ".png"))
        }
    }
} else {
    let delegate = App()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
