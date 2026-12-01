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
    private var trainer: Trainer?, lesson: LessonCard?, offeredTraining = false
    private var introOpen = false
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
    private var delay: Double {
        get { let d = UserDefaults.standard.double(forKey: "popupDelay"); return d >= 3 ? min(d, 600) : 20 }
        set { UserDefaults.standard.set(newValue, forKey: "popupDelay"); nagger.delay = newValue }
    }
    /// During calls: false = camera off and nothing on screen, true = live view and tiny popup.
    private var duringCalls: Bool {
        get { UserDefaults.standard.bool(forKey: "duringCalls") }
        set { UserDefaults.standard.set(newValue, forKey: "duringCalls") }
    }
    /// During videos: false = camera off, true = tiny popup.
    private var tiny: Bool {
        get { UserDefaults.standard.bool(forKey: "tinyPopup") }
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
        askToMove()
        // Only one copy at a time: the one just opened stays, so updating works while the old one runs.
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        where other.processIdentifier != getpid() { other.terminate() }
        nagger.sensitivity = sensitivity
        nagger.delay = delay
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

    /// Opened from the download window, or somewhere macOS runs a temporary copy: updates and "Open at login" would not work.
    private func askToMove() {
        let path = Bundle.main.bundlePath
        guard path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/") else { return }
        let a = NSAlert()
        a.messageText = "Move Sit Upright to Applications first"
        a.informativeText = "Drag it into the Applications folder, then open it from there."
        a.addButton(withTitle: "Quit")
        a.addButton(withTitle: "Use it anyway")
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { exit(0) }
    }

    private var busy: Bool { quiet.label != nil }
    private var running: Bool { !paused && !locked && !asleep && !blocked && !hushed }
    /// A call or a video is on, and the settings say to stay off.
    private var hushed: Bool { busy && (quiet.call ? !duringCalls : !tiny) }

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
                guard self.quiet.update(seen, now: now) else { return }
                if self.busy { self.goQuiet() }
                self.refresh()
            }
        }
    }
    /// Everything on screen goes away. A training or first start that was cut short is offered again later.
    private func goQuiet() {
        closeAsk()
        if lesson != nil { stopTraining(); offeredTraining = false }
        showNag(false)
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
        guard livePanel != nil || lesson != nil else { return }
        liveView.show(s, aspect: aspect, slouching: current(1).flatMap { learner.isSlouching($0) },
                      big: current(1).flatMap { learner.amount($0) }.map { nagger.isBig($0, already: nagger.visible) } ?? false,
                      tint: trainer.map { $0.wantsUpright ? Style.green : Style.orange } ?? (introOpen ? Style.green : nil))
    }
    private func current(_ seconds: Double) -> Posture? {
        let t = uptime()
        return Posture.median(recent.filter { t - $0.t <= seconds }.map(\.p))
    }

    private func tick() {
        let now = uptime()
        recent.removeAll { now - $0.t > 7 }
        // Popup open: the last 0.6 s, to close as soon as you are upright.
        let posture = (nagger.visible ? current(0.6) ?? current(1.5) : current(nagger.window)) ?? current(6)
        let slouching = posture.flatMap { learner.isSlouching($0) }, amount = posture.flatMap { learner.amount($0) }
        let big = amount.map { nagger.isBig($0, already: nagger.visible) } ?? false

        if introOpen {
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
            if running, !busy, posture != nil, !nagger.visible, !offeredTraining,
               !learner.slouched.contains(where: { $0.neck != nil }) { showIntro() }
        }
        showNag(nagger.visible)
        showLive(liveOn && lesson == nil && !paused && !blocked && (!busy || quiet.call && duringCalls))
        livePanel?.sharingType = busy ? .none : .readOnly   // asks macOS to keep it out of recordings during a call
        if !running { liveView.show(nil, aspect: 4 / 3, slouching: nil) }
        // Covered by other windows: nothing to draw, so save the work.
        let watched = lesson != nil || livePanel?.occlusionState.contains(.visible) ?? false
        camera.set(interval: nagger.visible ? 0.14 : watched ? 0.2 : askPanel != nil ? 0.25 : min(2, nagger.window / 3), landmarks: watched)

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
            view.frame = NSRect(origin: .zero, size: LiveView.size)
            view.layer?.cornerRadius = 0   // the window rounds its own corners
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
            let close = { self.nagger.close(now: uptime()); self.tick() }
            let panel = busy ? pill("Sit upright", tint: App.red, click: close) : App.nag(close: close, wrong: {
                if let p = self.current(0.6) ?? self.current(1.5) { self.learn(p, true) }
                close()
            })
            nagPanel = panel
            present(panel)
        } else if !show, let p = nagPanel { p.orderOut(nil); nagPanel = nil }
    }
    static let red = NSColor(red: 0.74, green: 0.10, blue: 0.09, alpha: 0.82)   // over glass
    static func nag(close: @escaping () -> Void, wrong: @escaping () -> Void) -> NSPanel {
        messageCard("Sit upright", "Closes by itself when you do.", scale: 0.4, tint: red,
                    buttons: [BigButton("I\u{2019}m upright", primary: true, action: wrong), BigButton("Close", primary: false, action: close)])
    }

    // MARK: question

    private func ask() {
        guard askPanel == nil, lesson == nil, !busy else { return }
        nagger.update(nil, now: uptime())
        showNag(false)
        beforeAsking = current(6)
        askedAt = uptime()
        askPanel = App.question(yes: { self.answer(wasSlouched: false) }, now: { self.answer(wasSlouched: true) },
                                skip: { self.closeAsk(); self.tick() })
        present(askPanel!)
        tick()
    }
    static func question(yes: @escaping () -> Void, now: @escaping () -> Void, skip: @escaping () -> Void) -> NSPanel {
        messageCard("Are you sitting upright?", "If not, sit upright first, then click \u{201C}Now I am\u{201D}.", scale: 0.3,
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
        guard lesson == nil else { return }
        offeredTraining = true
        open(LessonCard.intro(live: liveView, sensitivity: sensitivity, changed: { self.sensitivity = $0 },
                              start: { self.begin(first: true) }, later: { self.stopTraining(); self.tick() }))
        introOpen = true
        tick()
    }
    /// The live view moves into the card, and its window closes meanwhile.
    private func open(_ make: @autoclosure () -> LessonCard) {
        showLive(false)
        let card = make()
        lesson = card
        camera.showPreview(true)
        present(card.panel)
    }
    @objc private func startTraining() { begin(first: false) }
    private func begin(first: Bool) {
        guard trainer == nil, !busy else { return }
        offeredTraining = true
        closeAsk()
        stopTraining()
        let t = Trainer(now: uptime(), first: first)
        trainer = t
        open(LessonCard.training(live: liveView, rounds: t.rounds, stop: { self.stopTraining(); self.tick() }))
        tick()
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
        App.show(t, on: lesson, seen: current(1) != nil, now: now)
    }
    static func show(_ t: Trainer, on lesson: LessonCard?, seen: Bool, now: Double) {
        let poses = ["Lean toward the screen.", "Round your back.", "Slide down in the chair.", "Push your head forward.", "Slump the way you usually do."]
        lesson?.update(caption: "Round \(t.round) of \(t.rounds)", title: t.wantsUpright ? "Sit upright" : "Slouch",
                       text: (t.wantsUpright ? "The way you want to." : poses[(t.round - 1) % poses.count]) + "\n"
                           + (!seen ? "I can\u{2019}t see your face." : t.needsDifference ? "Too close to the last pose, change more."
                              : t.reading(now) ? "Get into position." : "Hold still."),
                       number: t.countdown(now), left: t.left(now), round: t.round, color: t.wantsUpright ? Style.green : Style.orange)
    }
    private func stopTraining() {
        trainer = nil
        introOpen = false
        guard let card = lesson else { return }
        card.panel.orderOut(nil)
        liveView.removeFromSuperview()
        camera.showPreview(false)
        lesson = nil
    }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ sel: Selector?, on: Bool = false, to target: NSMenu? = nil) {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = self
            i.state = on ? .on : .off
            (target ?? menu).addItem(i)
        }
        add(status, nil)
        menu.addItem(.separator())
        if blocked { add("Allow the camera in System Settings", #selector(openSettings)) }
        else {
            add(paused ? "Resume" : "Pause (camera off)", #selector(togglePause))
            if running, !busy, current(6) != nil { add("Correct it", #selector(askNow)) }
            if running, !busy, lesson == nil { add("Train again", #selector(startTraining)) }
        }
        add("Live view", #selector(toggleLive), on: liveOn)
        let settings = NSMenu()
        let box = SensitivitySlider(sensitivity, color: .labelColor, size: 12, width: 110) { self.sensitivity = $0 }
        box.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 6, right: 14)
        box.frame.size = box.fittingSize
        let sliderItem = NSMenuItem()
        sliderItem.view = box
        settings.addItem(sliderItem)
        let delays = NSMenu()
        for d in Nagger.delays {
            add(d == 20 ? "20 seconds (default)" : d == 60 ? "1 minute" : "\(Int(d)) seconds", #selector(setDelay), on: delay == d, to: delays)
            delays.items.last?.tag = Int(d)
        }
        let delayItem = NSMenuItem(title: "Popup after", action: nil, keyEquivalent: "")
        delayItem.submenu = delays
        settings.addItem(delayItem)
        settings.addItem(.separator())
        add("Stay on during calls (tiny popup)", #selector(toggleCalls), on: duringCalls, to: settings)
        add("Tiny popup during videos", #selector(toggleTiny), on: tiny, to: settings)
        add("Open at login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled, to: settings)
        settings.addItem(.separator())
        add("Learned: \(learner.upright.count) upright, \(learner.slouched.count) slouched", nil, to: settings)
        add("Forget everything learned", #selector(forget), to: settings)
        let settingsItem = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        settingsItem.submenu = settings
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        add("Check for updates (you have \(version))", #selector(openReleases))
        add("Buy me a coffee ☕", #selector(openCoffee))
        let quit = NSMenuItem(title: "Quit Sit Upright", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }
    @objc private func setDelay(_ i: NSMenuItem) { delay = Double(i.tag) }
    @objc private func askNow() { ask() }
    @objc private func toggleCalls() { duringCalls.toggle(); showNag(false); refresh() }
    @objc private func toggleTiny() { tiny.toggle(); showNag(false); refresh() }
    @objc private func togglePause() { paused.toggle(); refresh() }
    /// Opens the latest release in the browser, where people compare the version. The app itself connects to nothing.
    @objc private func openReleases() {
        NSWorkspace.shared.open(URL(string: "https://github.com/funkycharlie69/sit-upright/releases/latest")!)
    }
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
    // Draws the panels to PNG files and exits. No camera.
    Style.flat = true
    func lesson(_ step: Int) -> NSPanel {
        var t = Trainer(now: 0, first: true)
        while t.step < step { _ = t.update(Posture(y: t.wantsUpright ? 0.6 : 0.4, h: 0.3, roll: 0), now: Double(t.step + 1) * 20) }
        let card = LessonCard.training(live: LiveView(session: nil), rounds: 5, stop: {})
        App.show(t, on: card, seen: true, now: Double(step) * 20 + 8.5)
        return card.panel
    }
    for (name, panel) in [("popup", App.nag(close: {}, wrong: {})), ("question", App.question(yes: {}, now: {}, skip: {})),
                          ("training", lesson(2)), ("training-slouch", lesson(3)),
                          ("intro", LessonCard.intro(live: LiveView(session: nil), sensitivity: 2, changed: { _ in }, start: {}, later: {}).panel),
                          ("tiny", pill("Sit upright", tint: App.red, click: {}))] {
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
