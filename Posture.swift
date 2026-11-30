import Foundation
import Vision

/// One posture, as numbers. Coordinates are fractions of the image, origin bottom-left.
struct Posture: Codable, Equatable {
    var y: Double        // face centre height
    var h: Double        // face height: bigger means closer to the screen
    var roll: Double     // head tilt, radians

    // From the shoulders, in face heights. nil when they are not visible.
    var neck: Double?    // face centre above the shoulder line: shrinks when you hunch
    var tilt: Double?    // one shoulder higher than the other

    /// Change from `self` to `p`; 1 is a clear slouch. Positive: lower, closer, shorter neck.
    private func change(to p: Posture) -> (drop: Double, closer: Double, neck: Double?, other: [Double]) {
        var n: Double?, other = [(p.roll - roll) / 0.25]
        if let a = neck, let b = p.neck { n = (a - b) / 0.2 }
        if let a = tilt, let b = p.tilt { other.append((b - a) / 0.3) }
        return ((y - p.y) / h / 0.2, log(p.h / h) / 0.15, n, other)
    }
    func distance(to p: Posture) -> Double {
        let c = change(to: p)
        let parts = [c.drop, c.closer] + (c.neck.map { [$0] } ?? []) + c.other
        return (parts.map { $0 * $0 }.reduce(0, +) * 3 / Double(parts.count)).squareRoot()
    }
    /// Same idea, but only slouch-like changes count: sitting taller or further back is fine.
    func slouch(to p: Posture) -> Double {
        let c = change(to: p)
        return [c.drop, c.closer, c.neck ?? 0].map { max(0, $0) }.map { $0 * $0 }.reduce(0, +).squareRoot()
    }

    static func median(_ ps: [Posture]) -> Posture? {
        guard !ps.isEmpty else { return nil }
        func mid(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
        let necks = ps.compactMap(\.neck), tilts = ps.compactMap(\.tilt)
        let visible = necks.count * 2 > ps.count
        return Posture(y: mid(ps.map(\.y)), h: mid(ps.map(\.h)), roll: mid(ps.map(\.roll)),
                       neck: visible ? mid(necks) : nil, tilt: visible ? mid(tilts) : nil)
    }
}

/// The person's outline: one byte per pixel, 255 = person. Row 0 is the top.
struct Silhouette {
    var width: Int, height: Int, bytes: [UInt8]

    /// The person filled with a translucent colour, the rest transparent.
    func image(red: Double, green: Double, blue: Double, alpha: Double) -> CGImage? {
        var px = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<width * height where bytes[i] > 0 {
            let a = Double(bytes[i]) * alpha
            px[i * 4] = UInt8(red * a); px[i * 4 + 1] = UInt8(green * a); px[i * 4 + 2] = UInt8(blue * a); px[i * 4 + 3] = UInt8(a)
        }
        guard let data = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: .init(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// What one frame shows. Box and points are fractions of the image, origin bottom-left.
struct Sighting {
    var posture: Posture
    var box: CGRect
    var shoulders: [CGPoint]   // two, or none
    var points: [CGPoint]      // facial landmarks, only for the live view
    var silhouette: Silhouette?
    var hands: [CGPoint] = []  // joints

    static func detect(_ handler: VNImageRequestHandler, landmarks: Bool = false) -> Sighting? {
        let faces = VNDetectFaceRectanglesRequest()
        guard (try? handler.perform([faces])) != nil,
              let face = faces.results?.max(by: { $0.boundingBox.height < $1.boundingBox.height })
        else { return nil }
        let box = face.boundingBox
        // Vision can return NaN on the first frames.
        guard [box.minX, box.minY, box.width, box.height].allSatisfy(\.isFinite), box.height > 0.02 else { return nil }
        var points: [CGPoint] = []
        if landmarks {
            let request = VNDetectFaceLandmarksRequest()
            request.inputFaceObservations = [face]
            if (try? handler.perform([request])) != nil, let found = request.results?.first {
                let b = found.boundingBox
                points = (found.landmarks?.allPoints?.normalizedPoints ?? [])
                    .map { CGPoint(x: b.minX + $0.x * b.width, y: b.minY + $0.y * b.height) }
            }
        }
        var posture = Posture(y: box.midY, h: box.height, roll: face.roll.map(\.doubleValue).flatMap { $0.isFinite ? $0 : nil } ?? 0)
        let silhouette = outline(handler)
        let hands = findHands(handler)
        // A raised arm looks like a raised shoulder in the outline: judge by the head only.
        let shoulders = handsRaised(hands, face: box) ? [] : silhouette.map { s in
            Self.shoulders(width: s.width, height: s.height, face: box) { s.bytes[$1 * s.width + $0] > 127 }
        } ?? []
        if shoulders.count == 2 {
            let l = Double(shoulders[0].y), r = Double(shoulders[1].y)
            posture.neck = (posture.y - (l + r) / 2) / posture.h
            posture.tilt = (l - r) / posture.h
        }
        return Sighting(posture: posture, box: box, shoulders: shoulders, points: points, silhouette: silhouette, hands: hands)
    }

    private static func findHands(_ handler: VNImageRequestHandler) -> [CGPoint] {
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 2
        guard (try? handler.perform([request])) != nil else { return [] }
        return (request.results ?? []).flatMap { hand in
            ((try? hand.recognizedPoints(.all)) ?? [:]).values.filter { $0.confidence > 0.1 }.map(\.location)
        }
    }
    /// Shoulders sit about one face height below the face centre. Any hand above that counts.
    static func handsRaised(_ hands: [CGPoint], face: CGRect) -> Bool {
        hands.contains { $0.y > face.midY - 1.1 * face.height }
    }

    private static func outline(_ handler: VNImageRequestHandler) -> Silhouette? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .fast
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        guard (try? handler.perform([request])) != nil, let mask = request.results?.first?.pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask), stride = CVPixelBufferGetBytesPerRow(mask)
        var bytes = [UInt8]()
        bytes.reserveCapacity(w * h)
        for row in 0..<h { bytes.append(contentsOf: UnsafeRawBufferPointer(start: base + row * stride, count: w)) }
        return Silhouette(width: w, height: h, bytes: bytes)
    }
    /// Shoulders from the outline: Vision's body pose misses most of them on a laptop camera.
    /// Beside the face, the first row (from face height down) where the body begins. Row 0 is the top.
    /// Empty if either side is out of view or covered, for example by a raised hand.
    static func shoulders(width: Int, height: Int, face: CGRect, isBody: (Int, Int) -> Bool) -> [CGPoint] {
        let start = Int((1 - face.midY) * CGFloat(height))
        var found: [CGPoint] = []
        for side in [-1.0, 1.0] {
            var tops: [Int] = []
            for offset in [0.8, 0.85, 0.9, 0.95, 1.0] {
                let x = Int((face.midX + side * offset * face.width) * CGFloat(width))
                guard x >= 0, x < width, start >= 0, start < height, !isBody(x, start),
                      let top = (start..<height).first(where: { isBody(x, $0) }) else { continue }
                tops.append(top)
            }
            guard tops.count >= 3 else { return [] }
            let top = tops.sorted()[tops.count / 2]
            found.append(CGPoint(x: face.midX + side * 0.9 * face.width, y: 1 - (CGFloat(top) + 0.5) / CGFloat(height)))
        }
        return found
    }
}

/// Image point to a point in a mirrored, aspect-filled view.
func mirrored(_ p: CGPoint, aspect: CGFloat, in size: CGSize) -> CGPoint {
    let h = max(size.height, size.width / aspect), w = h * aspect
    return CGPoint(x: (1 - p.x) * w + (size.width - w) / 2, y: p.y * h + (size.height - h) / 2)
}

/// Nearest labelled example wins. The newest answer overrides older contradicting ones.
struct Learner: Codable {
    private(set) var upright: [Posture] = []
    private(set) var slouched: [Posture] = []
    static let limit = 300, conflict = 0.35

    mutating func learn(_ p: Posture, isUpright: Bool) {
        if isUpright {
            slouched.removeAll { $0.distance(to: p) < Self.conflict }
            upright = Array((upright + [p]).suffix(Self.limit))
        } else {
            upright.removeAll { $0.distance(to: p) < Self.conflict }
            slouched = Array((slouched + [p]).suffix(Self.limit))
        }
    }
    /// nil until at least one upright example exists. A little slouch counts here, and stays silent.
    func isSlouching(_ p: Posture) -> Bool? { compare(p).map { $0.down < $0.up || $0.drift > 1 } }
    /// How far from the closest upright example. The popup needs a big one: see Nagger.
    func amount(_ p: Posture) -> Double? { compare(p)?.drift }
    private func compare(_ p: Posture) -> (up: Double, down: Double, drift: Double)? {
        // Shoulders visible: compare with examples that have them too, once there are some.
        let both = p.neck != nil && upright.contains { $0.neck != nil }
        let upright = both ? upright.filter { $0.neck != nil } : upright
        let slouched = both ? slouched.filter { $0.neck != nil } : slouched
        guard let up = upright.map({ $0.distance(to: p) }).min(),
              let drift = upright.map({ $0.slouch(to: p) }).min() else { return nil }
        let down = slouched.map { $0.distance(to: p) }.min() ?? .infinity
        return (up, down, drift)
    }
}

/// When the popup is visible.
struct Nagger {
    /// Seconds of slouching before the popup. The posture judged is the median of the last `window` seconds,
    /// which turns half a window late, so the rest is waited here.
    static let delays = [3.0, 5, 10, 20, 40, 60]
    var delay = 20.0
    var window: Double { min(6, max(1, delay * 0.3)) }
    var wait: Double { delay - window / 2 }
    private(set) var visible = false
    private var badSince: Double?, goodSince: Double?, restUntil = 0.0
    /// Better to miss a small slouch than to bother someone for nothing. In a slouch: until it drops below `low`.
    /// `sensitivity` 0 to 4 sets it: 3 (only the biggest slouches), 2.5, 2, 1.5, 1 (small ones too).
    var sensitivity = 2
    var big: Double { 3 - 0.5 * Double(min(4, max(0, sensitivity))) }
    var low: Double { big * 0.75 }
    /// Seconds between two popups: after one closes by itself, and after Close.
    static let rest = 300.0, closed = 600.0
    func isBig(_ amount: Double, already: Bool) -> Bool { amount > (already ? low : big) }

    /// amount == nil: nobody in view, or nothing learned yet.
    mutating func update(_ amount: Double?, now: Double) {
        guard let amount else { hide(now); badSince = nil; goodSince = nil; return }
        if isBig(amount, already: badSince != nil || visible) {
            goodSince = nil
            badSince = badSince ?? now
            if now - badSince! >= wait, now >= restUntil { visible = true }
        } else {
            badSince = nil
            goodSince = goodSince ?? now
            if now - goodSince! >= 0.3 { hide(now) }   // gone as soon as you are upright
        }
    }
    private mutating func hide(_ now: Double) {
        if visible { visible = false; restUntil = now + Self.rest }
    }
    mutating func close(now: Double) { visible = false; badSince = nil; restUntil = now + Self.closed }
}

/// Guided training: alternates upright and slouched poses and captures each without a click.
struct Trainer {
    let rounds: Int
    /// Seconds to read and take the pose, then to hold it. Only the end of the hold is learned.
    let read: Double, hold: Double
    private(set) var step = 0, needsDifference = false
    private var started: Double, last: [Bool: Posture] = [:]
    private(set) var captured = 0

    /// First start: 5 slow rounds. From the menu: 10 quick ones. A little longer to read the first instruction.
    init(now: Double, first: Bool = false) {
        rounds = first ? 5 : 10
        read = first ? 7 : 0
        hold = 4
        started = now + 3
    }
    var wantsUpright: Bool { step % 2 == 0 }
    var round: Int { step / 2 + 1 }
    var done: Bool { step >= rounds * 2 }
    func reading(_ now: Double) -> Bool { now - started < read }
    /// What is left of the current part, 1 to 0.
    func left(_ now: Double) -> Double {
        let whole = reading(now) ? read : hold, end = started + read + (reading(now) ? 0 : hold)
        return min(1, max(0, (end - now) / whole))
    }
    func countdown(_ now: Double) -> Int { max(0, Int((started + read + (reading(now) ? 0 : hold) - now).rounded(.up))) }

    /// `posture`: median of the last second. Returns an example to learn when a pose is captured.
    mutating func update(_ posture: Posture?, now: Double) -> (posture: Posture, upright: Bool)? {
        guard !done, now - started >= read + hold, let posture else { return nil }
        let upright = wantsUpright
        // Same pose as the previous one: do not teach a contradiction. Wait, then skip.
        if let other = last[!upright], other.distance(to: posture) < Learner.conflict {
            needsDifference = true
            if now - started >= read + hold + 8 { advance(now) }
            return nil
        }
        last[upright] = posture
        captured += 1
        advance(now)
        return (posture, upright)
    }
    private mutating func advance(_ now: Double) { step += 1; started = now; needsDifference = false }
}
