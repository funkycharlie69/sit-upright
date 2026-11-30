import AppKit
import CoreAudio
import IOKit.pwr_mgt

/// Is this Mac in a call or playing a video? Reads two lists macOS keeps, without any permission:
/// which apps use the microphone or play sound, and which apps keep the screen on.
/// It never opens the microphone, and never sees what is said or played.
enum Activity {
    case call(String), video(String)

    struct Audio { var app: String, name: String, input: Bool, output: Bool }
    struct Awake { var app: String, reason: String }

    /// Use the microphone without being a call: dictation and Siri.
    static let dictation = ["com.apple.CoreSpeech", "com.apple.assistantd", "com.apple.Siri", "com.apple.inputmethod",
                            "com.electron.wispr-flow", "com.superduper.superwhisper"]
    /// Keep the screen on without playing anything.
    static let keepAwake = ["caffeinate", "powerd", "Amphetamine", "KeepingYouAwake", "Caffeine", "Lungo", "Theine"]

    static func detect(audio: [Audio], awake: [Awake]) -> Activity? {
        if let a = audio.first(where: { a in a.input && !dictation.contains { a.app.hasPrefix($0) } }) { return .call(a.name) }
        // Music plays without keeping the screen on, and a page can keep the screen on without playing
        // anything ("Blink Wake Lock" in Chrome), so a video needs both.
        guard audio.contains(where: \.output),
              let v = awake.first(where: { !keepAwake.contains($0.app) && $0.reason != "Blink Wake Lock" }) else { return nil }
        return .video(v.app)
    }
    static func now() -> Activity? { detect(audio: readAudio(), awake: readAwake()) }

    static func readAudio() -> [Audio] {
        func ids(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
            var a = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                               mElement: kAudioObjectPropertyElementMain)
            let system = AudioObjectID(kAudioObjectSystemObject), one = MemoryLayout<AudioObjectID>.size
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
            var found = [AudioObjectID](repeating: 0, count: Int(size) / one)
            guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &found) == noErr else { return [] }
            return Array(found.prefix(Int(size) / one))
        }
        func get<T>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ start: T) -> T {
            var a = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                               mElement: kAudioObjectPropertyElementMain)
            var value = start, size = UInt32(MemoryLayout<T>.size)
            return withUnsafeMutablePointer(to: &value) {
                AudioObjectGetPropertyData(id, &a, 0, nil, &size, $0) == noErr ? $0.pointee : start
            }
        }
        // Asking about every app is slow, so first: is any microphone or speaker on at all?
        guard ids(kAudioHardwarePropertyDevices).contains(where: {
            get($0, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) != 0
        }) else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        return ids(kAudioHardwarePropertyProcessObjectList).compactMap { id in
            let input = get(id, kAudioProcessPropertyIsRunningInput, UInt32(0)) != 0
            let output = get(id, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0
            guard input || output else { return nil }
            let pid = get(id, kAudioProcessPropertyPID, pid_t(0))
            guard pid != me else { return nil }
            let bundle = get(id, kAudioProcessPropertyBundleID, "" as CFString) as String
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? bundle
            return Audio(app: bundle, name: name.components(separatedBy: " Helper")[0], input: input, output: output)
        }
    }
    static func readAwake() -> [Awake] {
        var found: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&found) == kIOReturnSuccess,
              let all = found?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        return all.sorted { $0.key.intValue < $1.key.intValue }.flatMap(\.value).compactMap {
            let type = $0["AssertType"] as? String ?? ""
            guard type == "NoDisplaySleepAssertion" || type == "PreventUserIdleDisplaySleep" else { return nil }
            return Awake(app: $0["Process Name"] as? String ?? "an app", reason: $0["AssertName"] as? String ?? "")
        }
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
    private(set) var label: String?, lasted = 0.0
    private var since = 0.0, lastSeen = 0.0
    /// Returns true when it starts or ends.
    mutating func update(_ seen: String?, now: Double) -> Bool {
        let was = label != nil
        if let seen {
            if !was { since = now }
            label = seen; lastSeen = now
        } else if was, now - lastSeen >= 5 {
            label = nil
            lasted = lastSeen - since
        }
        return was != (label != nil)
    }
}
