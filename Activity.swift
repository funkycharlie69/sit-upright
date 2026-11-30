import Foundation
import IOKit.pwr_mgt

/// Is this Mac in a call or playing a video? Reads one list macOS keeps, without any permission: what keeps
/// the Mac awake. It names the apps using a microphone, playing sound, or keeping the screen on.
/// It never talks to a microphone, a speaker or the audio system, so it cannot disturb a call.
enum Activity {
    case call(String), video(String)

    /// path: where the app is on disk.
    struct Audio { var path: String, input: Bool, output: Bool }
    struct Awake { var app: String, reason: String }

    /// Use the microphone without being a call: dictation and Siri. Found in the app's path.
    static let dictation = ["corespeechd", "assistantd", "Siri", "DictationIM", "Wispr Flow", "superwhisper"]
    /// Keep the screen on without playing anything.
    static let keepAwake = ["caffeinate", "powerd", "coreaudiod", "Amphetamine", "KeepingYouAwake", "Caffeine", "Lungo", "Theine"]

    /// inCall: a call was on a moment ago. Muting can release the microphone, so sound plus a screen kept on still counts.
    static func detect(audio: [Audio], awake: [Awake], inCall: Bool = false) -> Activity? {
        if let a = audio.first(where: { a in a.input && !dictation.contains { a.path.contains($0) } }) { return .call(name(a.path)) }
        let sound = audio.first(where: \.output), screen = awake.filter { !keepAwake.contains($0.app) }
        guard let sound else { return nil }
        if inCall, !screen.isEmpty { return .call(name(sound.path)) }
        // Music plays without keeping the screen on, and a page can keep the screen on without playing
        // anything ("Blink Wake Lock" in Chrome), so a video needs both.
        guard let v = screen.first(where: { $0.reason != "Blink Wake Lock" }) else { return nil }
        return .video(v.app)
    }
    /// "/Applications/Google Chrome.app/Contents/.../Google Chrome Helper" -> "Google Chrome"
    static func name(_ path: String) -> String {
        let parts = path.split(separator: "/")
        guard let app = parts.first(where: { $0.hasSuffix(".app") }) else { return parts.last.map(String.init) ?? "" }
        return String(app.dropLast(4))
    }
    static func now(inCall: Bool) -> Activity? {
        var found: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&found) == kIOReturnSuccess,
              let all = found?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return nil }
        let list = all.sorted { $0.key.intValue < $1.key.intValue }.flatMap { p in p.value.map { (p.key.int32Value, $0) } }
        let audio = list.compactMap { pid, a -> Audio? in
            let used = a["ResourcesUsed"] as? [String] ?? []
            guard used.contains("audio-in") || used.contains("audio-out") else { return nil }
            let user = (a["AssertionOnBehalfOfPID"] as? NSNumber)?.int32Value ?? pid
            guard user != getpid() else { return nil }
            var path = [CChar](repeating: 0, count: 4096)
            proc_pidpath(user, &path, UInt32(path.count))
            return Audio(path: String(cString: path), input: used.contains("audio-in"), output: used.contains("audio-out"))
        }
        let awake = list.compactMap { _, a -> Awake? in
            let type = a["AssertType"] as? String ?? ""
            guard type == "NoDisplaySleepAssertion" || type == "PreventUserIdleDisplaySleep" else { return nil }
            return Awake(app: a["Process Name"] as? String ?? "an app", reason: a["AssertName"] as? String ?? "")
        }
        return detect(audio: audio, awake: awake, inCall: inCall)
    }

    var label: String {
        switch self {
        case .call(let app): "call\(app.isEmpty ? "" : " in \(app)")"
        case .video(let app): "video in \(app)"
        }
    }
}

/// Goes quiet at once, comes back after 5 seconds without a call or a video.
struct Quiet {
    private(set) var label: String?, call = false, lasted = 0.0
    private var since = 0.0, lastSeen = 0.0
    /// Returns true when it starts or ends, or when a video becomes a call. A call stays one until quiet ends.
    mutating func update(_ seen: Activity?, now: Double) -> Bool {
        let was = label != nil, wasCall = call
        if let seen {
            if !was { since = now }
            if case .call = seen { call = true; label = seen.label } else if !call { label = seen.label }
            lastSeen = now
        } else if was, now - lastSeen >= 5 {
            label = nil
            call = false
            lasted = lastSeen - since
        }
        return was != (label != nil) || wasCall != call
    }
}
