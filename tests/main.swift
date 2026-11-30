import AppKit
import Vision

var failed = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "ok   " : "FAIL ", name); if !ok { failed += 1 } }
func P(_ y: Double, _ h: Double) -> Posture { Posture(y: y, h: h, roll: 0) }
let up = P(0.6, 0.3), low = P(0.48, 0.3), near = P(0.6, 0.4), mild = P(0.555, 0.3)

var l = Learner()
check(l.isSlouching(up) == nil, "no verdict before the first answer")
l.learn(up, isUpright: true)
check(l.isSlouching(up) == false, "same posture is upright")
check(l.isSlouching(low) == true, "head much lower is slouching")
check(l.isSlouching(near) == true, "head much closer is slouching")
check(l.isSlouching(P(0.66, 0.27)) == false, "taller and further back is fine")
check(l.isSlouching(mild) == false, "mild slouch is missed at first")
l.learn(mild, isUpright: false)
check(l.isSlouching(mild) == true, "mild slouch is caught after one 'Now I am'")
check(l.isSlouching(up) == false, "upright still upright after that")
l.learn(low, isUpright: true)
check(l.isSlouching(low) == false, "'I am upright' fixes a false alarm")
l.learn(mild, isUpright: true)
check(l.isSlouching(mild) == false, "newest answer overrides the old one")
let back = try! JSONDecoder().decode(Learner.self, from: JSONEncoder().encode(l))
check(back.upright == l.upright && back.slouched == l.slouched, "survives save and load")
check(Posture.median([up, up, low])! == up, "one bad frame is ignored")

// Shoulders: a body from row 70 of 100 down, or a given row on the left side.
func body(left: Int, right: Int) -> [CGPoint] {
    Sighting.shoulders(width: 100, height: 100, face: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.3)) { x, row in row >= (x < 50 ? left : right) }
}
check(body(left: 70, right: 70).map { Int(($0.y * 100).rounded(.down)) } == [29, 29], "finds both shoulders on the outline")
check(body(left: 70, right: 80)[0].y > body(left: 70, right: 80)[1].y, "sees one shoulder higher")
check(body(left: 10, right: 70).isEmpty, "raised hand beside the face: no shoulders")
check(body(left: 70, right: 200).isEmpty, "shoulder out of view: no shoulders")
func N(_ neck: Double?) -> Posture { Posture(y: 0.6, h: 0.3, roll: 0, neck: neck, tilt: neck == nil ? nil : 0) }
let hf = CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.3)
check(Sighting.handsRaised([CGPoint(x: 0.35, y: 0.45)], face: hf), "hand on the cheek: shoulders ignored")
check(Sighting.handsRaised([CGPoint(x: 0.5, y: 0.33)], face: hf), "hand under the chin: shoulders ignored")
check(!Sighting.handsRaised([CGPoint(x: 0.5, y: 0.1)], face: hf), "hands on the keyboard: shoulders still used")
check(!Sighting.handsRaised([], face: hf), "no hands: shoulders used")
let hip = Posture(y: 0.6, h: 0.3, roll: 0, neck: 0.4, tilt: 0)   // what a forearm used to look like
var hl = Learner(); hl.learn(N(0.95), isUpright: true); hl.learn(Posture(y: 0.35, h: 0.38, roll: 0, neck: 0.4, tilt: 0), isUpright: false)
check(hl.isSlouching(hip) == true, "forearm read as shoulder would be red")
check(hl.isSlouching(N(nil)) == false, "hand up, head in place: upright")
check(hl.isSlouching(Posture(y: 0.45, h: 0.32, roll: 0)) == true, "hand up, head down: slouching")
let tint = Silhouette(width: 2, height: 1, bytes: [255, 0]).image(red: 1, green: 0, blue: 0, alpha: 0.4)
let tintPx = tint.flatMap { $0.dataProvider?.data as Data? }.map { [UInt8]($0) } ?? []
check(tintPx == [102, 0, 0, 102, 0, 0, 0, 0], "silhouette is translucent, background is clear")
var k = Learner(); k.learn(N(nil), isUpright: true)
check(k.isSlouching(N(0.4)) == false, "old answers without shoulders still work")
k.learn(N(0.8), isUpright: true)
check(k.isSlouching(N(0.55)) == true, "hunch with the head in place is caught")
check(k.isSlouching(N(0.78)) == false, "shoulders in place is upright")
check(k.isSlouching(N(nil)) == false, "still works when shoulders are hidden")
check((try! JSONDecoder().decode(Posture.self, from: Data(#"{"y":0.5,"h":0.3,"roll":0}"#.utf8))).neck == nil, "reads answers saved before shoulders")

var tr = Trainer(now: 0), tl = Learner(), clock = 0.0, seen = 0
check(tr.update(up, now: 3) == nil, "training: time to take the pose first")
check(tr.update(nil, now: 8) == nil && tr.step == 0, "training: waits when you are out of view")
while !tr.done, clock < 500 {
    clock += 0.5
    if let e = tr.update(tr.wantsUpright ? up : mild, now: clock) { tl.learn(e.posture, isUpright: e.upright); seen += 1 }
}
check(seen == 20 && tl.upright.count == 10 && tl.slouched.count == 10, "training: 10 upright and 10 slouched")
check(tl.isSlouching(mild) == true && tl.isSlouching(up) == false, "training: learned both")
var same = Trainer(now: 0); _ = same.update(up, now: 10)
check(same.update(up, now: 15) == nil && same.needsDifference, "training: refuses a slouch identical to upright")
_ = same.update(up, now: 23); check(same.step == 2 && same.captured == 1, "training: then skips it")

var mv = Nagger()
mv.update(3, now: 0); mv.update(3, now: 12); mv.update(0, now: 13)
mv.update(3, now: 14); mv.update(3, now: 30); check(!mv.visible, "moving around: each move back upright restarts the count")
var lt = Nagger()
for t in 0..<3600 { lt.update(1.9, now: Double(t)) }
check(!lt.visible, "a little slouch for an hour: no popup")
check(lt.isBig(2.1, already: false) && !lt.isBig(1.6, already: false) && lt.isBig(1.6, already: true), "big slouch: 2, then until 1.5")
check((0...4).map { var s = Nagger(); s.sensitivity = $0; return s.big } == [3, 2.5, 2, 1.5, 1], "sensitivity: 5 steps, the default in the middle")
var sh = Nagger(); sh.sensitivity = 4; sh.update(1.2, now: 0); sh.update(1.2, now: 17); check(sh.visible, "most sensitive: a small slouch opens it")
var sl = Nagger(); sl.sensitivity = 0; sl.update(2.5, now: 0); sl.update(2.5, now: 17); check(!sl.visible, "least sensitive: 2.5 does not")
check(Nagger().window == 6 && Nagger().wait == 17, "delay: 20 s by default, as before")
var fast = Nagger(); fast.delay = 3
check(fast.window == 1 && fast.wait == 2.5, "delay: 3 s looks at the last second only")
fast.update(3, now: 0); fast.update(3, now: 2.4); check(!fast.visible, "delay 3 s: not yet")
fast.update(3, now: 2.5); check(fast.visible, "delay 3 s: popup")
var n = Nagger()
n.update(3, now: -11); n.update(3, now: 5)
check(!n.visible, "no popup for a short slouch")
n.update(3, now: 6); check(n.visible, "popup after 17 s")
n.update(1.6, now: 7); n.update(1.6, now: 9); check(n.visible, "half fixed: stays")
n.update(1.2, now: 10.8); check(n.visible, "one good frame is not enough")
n.update(1.2, now: 11.2); check(!n.visible, "popup leaves by itself, without a perfect posture")
n.update(3, now: 12); n.update(3, now: 310); check(!n.visible, "never two popups in 5 minutes")
n.update(3, now: 311.3); check(n.visible, "big slouch is caught after that")
n.close(now: 312); n.update(0, now: 313); n.update(0, now: 400); n.update(3, now: 401); n.update(3, now: 911)
check(!n.visible, "Close: quiet for 10 minutes, whatever happens")
n.update(3, now: 912); check(n.visible, "back after 10 minutes if still slouched")
n.update(nil, now: 913); check(!n.visible, "hides when you leave")
var am = Learner(); check(am.amount(up) == nil, "no amount before training")
am.learn(up, isUpright: true)
check(am.amount(up) == 0 && am.amount(P(0.555, 0.3))! < 1 && am.amount(P(0.45, 0.3))! > lt.big, "amount: 0 upright, small for a small slouch, big for half a face lower")

// First start: slower, 5 rounds
var fr = Trainer(now: 0, first: true)
check(fr.reading(9) && fr.countdown(0) == 10, "first start: 10 s to read the first instruction")
check(fr.update(up, now: 13.9) == nil, "first start: nothing learned while reading or before the hold ends")
check(fr.update(up, now: 14) != nil && fr.reading(20) && !fr.reading(21.1), "first start: learns after the hold, then 7 s to read")
check(fr.update(low, now: 24.9) == nil, "first start: next pose waits 11 s")
check(fr.left(17.5) == 0.5 && Trainer(now: 0).left(5) == 0.5, "countdown ring")
check(fr.rounds == 5 && Trainer(now: 0).rounds == 10, "first start: 5 rounds, menu: 10")

// Calls and videos
let chrome = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"
func audio(_ path: String, mic: Bool) -> Activity.Audio { .init(path: path, input: mic, output: !mic) }
func seen(_ a: [Activity.Audio], _ w: [(String, String)] = [], inCall: Bool = false) -> String? {
    Activity.detect(audio: a, awake: w.map { .init(app: $0.0, reason: $0.1) }, inCall: inCall)?.label
}
check(seen([audio(chrome, mic: true)]) == "call in Google Chrome", "microphone in use is a call (WhatsApp Web in Chrome)")
check(seen([audio("/Applications/Wispr Flow.app/Contents/MacOS/Wispr Flow", mic: true)]) == nil, "dictation is not a call")
check(seen([audio("/System/Library/CoreServices/corespeechd", mic: true)]) == nil, "Siri listening is not a call")
check(seen([audio(chrome, mic: false)], [("Google Chrome", "Blink Wake Lock")], inCall: true) == "call in Google Chrome", "muted call is still a call")
check(seen([audio(chrome, mic: false)], inCall: true) == nil, "call over, sound left: not a call")
check(seen([audio(chrome, mic: false)], [("Google Chrome", "Video Wake Lock")]) == "video in Google Chrome", "video in Chrome")
check(seen([audio("/x/firefox", mic: false)], [("firefox", "video-playing")]) == "video in firefox", "video in Firefox")
check(seen([audio("/x/spotify", mic: false)]) == nil, "music is not a video")
check(seen([audio("/x/spotify", mic: false)], [("Google Chrome", "Blink Wake Lock")]) == nil, "music + a page keeping the screen on")
check(seen([audio("/x/spotify", mic: false)], [("caffeinate", "x"), ("Amphetamine", "x")]) == nil, "music + a keep-awake tool")
check(seen([], [("VLC", "VLC media playback")]) == nil, "no sound, no video")
check(seen([]) == nil, "nothing on")
var q = Quiet()
check(!q.update(nil, now: 0) && q.label == nil, "quiet: off at first")
check(q.update(.video("VLC"), now: 1) && !q.call, "quiet: starts at once")
check(q.update(.call("Zoom"), now: 2) && q.call && q.label == "call in Zoom", "quiet: a call during a video counts at once")
check(!q.update(.video("VLC"), now: 3) && q.call, "quiet: stays a call")
check(!q.update(nil, now: 5) && q.label != nil, "quiet: a 2 s gap changes nothing")
check(!q.update(nil, now: 7.9), "quiet: gap counted from the last sighting")
check(q.update(nil, now: 8) && q.label == nil && !q.call, "quiet: ends 5 s later")

let vga = CGSize(width: 240, height: 180)
check(mirrored(CGPoint(x: 0.25, y: 0.5), aspect: 4 / 3, in: vga) == CGPoint(x: 180, y: 90), "live view is mirrored")
check(mirrored(CGPoint(x: 0.5, y: 1), aspect: 16 / 9, in: vga) == CGPoint(x: 120, y: 180), "live view is right for a wide camera")

// Optional real photo: shift and enlarge it to imitate slouching.
if CommandLine.arguments.count > 1, let img = NSImage(contentsOfFile: CommandLine.arguments[1]) {
    func frame(dy: Double, zoom: Double) -> CGImage {
        let ctx = CGContext(data: nil, width: 640, height: 480, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(.init(gray: 0.5, alpha: 1)); ctx.fill([CGRect(x: 0, y: 0, width: 640, height: 480)])
        let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let h = 480 * zoom, w = h * Double(cg.width) / Double(cg.height)
        ctx.draw(cg, in: CGRect(x: 320 - w / 2, y: 240 - h / 2 + dy * 480, width: w, height: h))
        return ctx.makeImage()!
    }
    func see(_ dy: Double, _ z: Double) -> Posture? { Sighting.detect(VNImageRequestHandler(cgImage: frame(dy: dy, zoom: z)))?.posture }
    let a = see(0, 1)
    check(a != nil, "Vision finds the face: \(a.map { "\($0)" } ?? "none")")
    let s = Sighting.detect(VNImageRequestHandler(cgImage: frame(dy: 0, zoom: 1)), landmarks: true)
    check((s?.points.count ?? 0) > 50, "photo: \(s?.points.count ?? 0) face points")
    check(s?.points.allSatisfy { s!.box.insetBy(dx: -0.1, dy: -0.1).contains($0) } ?? false, "photo: points lie on the face")
    check(s?.hands.isEmpty ?? false, "photo: no hand invented")
    if let a, let b = see(-0.25 * a.h, 1), let c = see(0, 1.25), let d = see(-0.1 * a.h, 1) {
        var r = Learner(); r.learn(a, isUpright: true)
        check(r.isSlouching(a) == false, "photo: upright")
        check(r.isSlouching(b) == true, "photo: a quarter face lower is slouching")
        check(r.isSlouching(d) == false, "photo: a tenth of a face lower is fine")
        check(r.isSlouching(c) == true, "photo: closer is slouching")
    } else if a != nil { check(false, "photo: face lost after shift") }
}
exit(failed == 0 ? 0 : 1)
