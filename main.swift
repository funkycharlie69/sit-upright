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
    var onSighting: ((Sighting?, CGFloat) -> Void)?   // and the image aspect ratio

    func set(interval: Double, landmarks: Bool) {
        queue.async { self.interval = interval; self.landmarks = landmarks }
    }
    func start() {
        queue.async {
            self.wanted = true
            if self.session.inputs.isEmpty { self.configure() }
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
func makePanel(_ title: String, _ detail: String, color: NSColor, scale: Double, buttons: [BigButton]) -> NSPanel {
    let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
    let size = NSSize(width: max(680, screen.width * scale), height: max(340, screen.height * scale))
    let panel = NSPanel(contentRect: NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2,
                                            width: size.width, height: size.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .screenSaver
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    let view = NSView(frame: NSRect(origin: .zero, size: size))
    view.wantsLayer = true
    view.layer?.backgroundColor = color.cgColor
    view.layer?.cornerRadius = 28
    let heading = NSTextField(labelWithString: title)
    heading.tag = 1
    heading.font = .systemFont(ofSize: max(44, size.width / 15), weight: .bold)
    heading.textColor = .white
    let text = NSTextField(labelWithString: detail)
    text.tag = 2
    text.alignment = .center
    text.maximumNumberOfLines = 2
    text.font = .systemFont(ofSize: 20)
    text.textColor = .white
    let row = NSStackView(views: buttons)
    row.spacing = 16
    let stack = NSStackView(views: [heading, text, row])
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

/// Mirrored camera picture with the face box (what the verdict uses) and landmarks on top.
final class LiveView: NSView {
    private let person = CALayer(), boxLayer = CAShapeLayer(), dots = CAShapeLayer(), hands = CAShapeLayer()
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
        boxLayer.fillColor = nil
        boxLayer.lineWidth = 1.5
        hands.fillColor = NSColor.systemBlue.cgColor
        [boxLayer, dots, hands].forEach { layer?.addSublayer($0) }
        show(nil, aspect: 4 / 3, slouching: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ([preview, boxLayer, dots, hands] as [CALayer?]).forEach { $0?.frame = bounds }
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

    func show(_ s: Sighting?, aspect: CGFloat, slouching: Bool?) {
        if let c = preview?.connection, c.isVideoMirroringSupported, !c.isVideoMirrored {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = true
        }
        let verdict = (slouching.map { $0 ? NSColor.systemRed : .systemGreen } ?? .systemGray).usingColorSpace(.deviceRGB)!
        let color = verdict.cgColor
        let bottomLeft = mirrored(CGPoint(x: 1, y: 0), aspect: aspect, in: bounds.size)
        let topRight = mirrored(CGPoint(x: 0, y: 1), aspect: aspect, in: bounds.size)
        let fill = s?.silhouette?.image(red: verdict.redComponent, green: verdict.greenComponent, blue: verdict.blueComponent, alpha: 0.4)
        let box = CGMutablePath(), points = CGMutablePath(), joints = CGMutablePath()
        if let s {
            let a = mirrored(CGPoint(x: s.box.minX, y: s.box.minY), aspect: aspect, in: bounds.size)
            let b = mirrored(CGPoint(x: s.box.maxX, y: s.box.maxY), aspect: aspect, in: bounds.size)
            box.addRect(CGRect(x: min(a.x, b.x), y: a.y, width: abs(a.x - b.x), height: b.y - a.y))
            func dot(_ p: CGPoint, _ r: CGFloat, in points: CGMutablePath) {
                let c = mirrored(p, aspect: aspect, in: bounds.size)
                points.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
            let r = max(0.8, bounds.width / 180)
            s.points.forEach { dot($0, r, in: points) }
            s.shoulders.forEach { dot($0, r * 3, in: points) }
            s.hands.forEach { dot($0, r * 1.5, in: joints) }
            if s.shoulders.count == 2 {
                box.addLines(between: s.shoulders.map { mirrored($0, aspect: aspect, in: bounds.size) })
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        person.frame = CGRect(x: bottomLeft.x, y: bottomLeft.y, width: topRight.x - bottomLeft.x, height: topRight.y - bottomLeft.y)
        person.contents = fill
        boxLayer.path = box
        dots.path = points
        hands.path = joints
        boxLayer.strokeColor = color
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
    private var trainer: Trainer?, trainPanel: NSPanel?, offeredTraining = false
    private var liveOn: Bool = {
        UserDefaults.standard.register(defaults: ["liveView": true])
        return UserDefaults.standard.bool(forKey: "liveView")
    }()
    private var askedAt = 0.0, nextAsk = 0.0
    private var paused = false, locked = false, asleep = false, blocked = false
    private var status = "Starting"

    func applicationDidFinishLaunching(_ n: Notification) {
        if let data = try? Data(contentsOf: file) {
            if let saved = try? JSONDecoder().decode(Learner.self, from: data) { learner = saved }
            else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("bad-\(Int(Date().timeIntervalSince1970))")) }
        }
        scheduleAsk(launch: true)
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
        on(.default, AVCaptureDevice.wasConnectedNotification.rawValue) { self.camera.reload() }
        on(.default, AVCaptureDevice.wasDisconnectedNotification.rawValue) { self.camera.reload() }
        on(.default, AVCaptureSession.runtimeErrorNotification.rawValue) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.camera.reload() }
        }
        camera.onSighting = { [weak self] in self?.saw($0, aspect: $1) }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in self.tick() }.tolerance = 0.3
        AVCaptureDevice.requestAccess(for: .video) { ok in
            DispatchQueue.main.async { self.blocked = !ok; self.refresh() }
        }
    }

    private var running: Bool { !paused && !locked && !asleep && !blocked }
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
        (livePanel?.contentView as? LiveView)?.show(s, aspect: aspect, slouching: current(1).flatMap { learner.isSlouching($0) })
    }
    private func current(_ seconds: Double) -> Posture? {
        let t = uptime()
        return Posture.median(recent.filter { t - $0.t <= seconds }.map(\.p))
    }

    private func tick() {
        let now = uptime()
        recent.removeAll { now - $0.t > 7 }
        let posture = current(nagger.visible ? 1.5 : 6) ?? current(6)
        let slouching = posture.flatMap { learner.isSlouching($0) }

        if trainer != nil {
            nagger.update(slouching: nil, now: now)
            if running { trainStep(now) } else { stopTraining() }
        } else if askPanel != nil {
            // Ignored question: give up after a minute, unless nothing has been learned yet.
            if !running || (posture == nil && now - askedAt > 20) || (now - askedAt > 60 && !learner.upright.isEmpty) {
                closeAsk()
                nextAsk = now + (learner.upright.isEmpty ? 0 : 300)
            }
            nagger.update(slouching: nil, now: now)
        } else {
            nagger.update(slouching: running ? slouching : nil, now: now)
            if running, posture != nil, !nagger.visible, now >= nextAsk {
                // No slouch learned with shoulders yet: start with the guided training, once.
                if !offeredTraining, !learner.slouched.contains(where: { $0.neck != nil }) { startTraining() } else { ask() }
            }
        }
        showNag(nagger.visible)
        showLive(liveOn && !paused && !blocked)
        if !running { (livePanel?.contentView as? LiveView)?.show(nil, aspect: 4 / 3, slouching: nil) }
        // Covered by other windows: nothing to draw, so save the work.
        let watched = livePanel?.occlusionState.contains(.visible) ?? false
        camera.set(interval: watched ? 0.2 : nagger.visible || askPanel != nil || trainer != nil ? 0.25 : 2, landmarks: watched)

        if blocked { setStatus("Camera blocked", "video.slash") }
        else if paused { setStatus("Paused", "pause.circle") }
        else if posture == nil { setStatus("Can't see you", "person.slash") }
        else if slouching == nil { setStatus("Waiting for your first answer", "questionmark.circle") }
        else if slouching! { setStatus("Slouching", "exclamationmark.triangle.fill") }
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
            let view = LiveView(session: camera.session)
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
            (p.contentView as? LiveView)?.preview?.session = nil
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
            nagPanel = App.nag(close: { self.nagger.close(now: uptime()); self.tick() },
                               wrong: { if let p = self.current(1.5) { self.learn(p, true) }
                                        self.nagger.close(now: uptime()); self.tick() })
            nagPanel?.orderFrontRegardless()
        } else if !show, let p = nagPanel { p.orderOut(nil); nagPanel = nil }
    }
    static func nag(close: @escaping () -> Void, wrong: @escaping () -> Void) -> NSPanel {
        makePanel("Sit upright", "This closes by itself when you do.", color: NSColor(red: 0.75, green: 0.13, blue: 0.13, alpha: 0.96),
                  scale: 0.65, buttons: [BigButton("Close", primary: true, action: close),
                                         BigButton("I am upright, learn this", primary: false, action: wrong)])
    }

    // MARK: question

    private func ask() {
        guard askPanel == nil, trainer == nil else { return }
        nagger.update(slouching: nil, now: uptime())
        showNag(false)
        beforeAsking = current(6)
        askedAt = uptime()
        askPanel = App.question(yes: { self.answer(wasSlouched: false) }, now: { self.answer(wasSlouched: true) },
                                skip: { self.closeAsk(); self.nextAsk = uptime() + 300; self.tick() })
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
        scheduleAsk()
        tick()
    }
    private func closeAsk() { askPanel?.orderOut(nil); askPanel = nil; beforeAsking = nil }
    /// At launch, right away if upright or slouched examples with shoulders are missing.
    /// Then every 5 minutes up to 10 upright examples with shoulders, every 30 after that.
    private func scheduleAsk(launch: Bool = false) {
        let n = learner.upright.filter { $0.neck != nil }.count
        let untrained = n == 0 || !learner.slouched.contains { $0.neck != nil }
        nextAsk = uptime() + (launch && untrained ? 0 : n < 10 ? 300 : 1800)
    }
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

    @objc private func startTraining() {
        guard trainer == nil else { return }
        offeredTraining = true
        closeAsk()
        trainer = Trainer(now: uptime())
        trainPanel = App.training { self.stopTraining() }
        trainPanel?.orderFrontRegardless()
        tick()
    }
    static func training(stop: @escaping () -> Void) -> NSPanel {
        makePanel("Sit upright", "Sit upright the way you want to\nRound 1 of 10, get ready", color: NSColor(red: 0.10, green: 0.40, blue: 0.22, alpha: 0.97),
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
                  : t.needsDifference ? "too close to the last pose, change more" : "hold: \(t.countdown(now))"
        (view.viewWithTag(1) as? NSTextField)?.stringValue = t.wantsUpright ? "Sit upright" : "Slouch"
        (view.viewWithTag(2) as? NSTextField)?.stringValue = "\(pose)\nRound \(t.round) of \(Trainer.rounds), \(state)"
        view.layer?.backgroundColor = (t.wantsUpright ? NSColor(red: 0.10, green: 0.40, blue: 0.22, alpha: 0.97)
                                                      : NSColor(red: 0.62, green: 0.30, blue: 0.05, alpha: 0.97)).cgColor
    }
    private func stopTraining() {
        trainer = nil
        trainPanel?.orderOut(nil)
        trainPanel = nil
        scheduleAsk()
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
            if running, current(6) != nil { add("Ask me now", #selector(askNow)) }
            if running, trainer == nil { add("Train: 10 upright, 10 slouched", #selector(startTraining)) }
            add(paused ? "Resume" : "Pause (camera off)", #selector(togglePause))
        }
        add("Live view", #selector(toggleLive), on: liveOn)
        add("Open at login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        add("Forget everything learned", #selector(forget))
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Sit Upright", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }
    @objc private func askNow() { ask() }
    @objc private func togglePause() { paused.toggle(); refresh() }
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
        scheduleAsk(launch: true)
        tick()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if let i = CommandLine.arguments.firstIndex(of: "--render"), CommandLine.arguments.count > i + 1 {
    // Draws both panels to PNG files and exits. No camera.
    for (name, panel) in [("popup", App.nag(close: {}, wrong: {})), ("question", App.question(yes: {}, now: {}, skip: {})),
                          ("training", App.training {})] {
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
