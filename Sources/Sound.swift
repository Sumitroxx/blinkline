// Sound: which apps are playing something right now, and a cleaned microphone that doesn't hear what the Mac itself plays.
import AVFoundation
import AppKit
import CoreAudio

enum Sound {
    private static func list(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> [AudioObjectID] {
        var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(o, &a, 0, nil, &n) == noErr, n > 0 else { return [] }; var l = [AudioObjectID](repeating: 0, count: Int(n) / MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &l) == noErr ? l : []
    }
    private static func one<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ v: T) -> T? {
        var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), n = UInt32(MemoryLayout<T>.size), v = v
        return withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(o, &a, 0, nil, &n, $0) } == noErr ? v : nil
    }
    /// The apps that are playing sound, by name. The notch itself and its own voice don't count.
    static var playing: [String] {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        return list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).compactMap { o -> String? in
            guard one(o, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1, let p = one(o, kAudioProcessPropertyPID, pid_t(0)), p != getpid() else { return nil }
            if let r = apps.first(where: { $0.processIdentifier == p }) { return Windows.name(r) }
            var id: Unmanaged<CFString>? = nil; id = one(o, kAudioProcessPropertyBundleID, id) ?? nil; let b = id?.takeRetainedValue() as String? ?? ""          // a browser plays through a helper of its own
            return apps.filter { a in a.bundleIdentifier.map { !$0.isEmpty && b.hasPrefix($0) } ?? false }.max { $0.bundleIdentifier!.count < $1.bundleIdentifier!.count }.map(Windows.name)
        }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
    /// Is this app using the microphone itself right now?
    static var listening: Bool { list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).contains { one($0, kAudioProcessPropertyPID, pid_t(0)) == getpid() && one($0, kAudioProcessPropertyIsRunningInput, UInt32(0)) == 1 } }
    /// The microphone in use. What was learned about one doesn't count for another.
    static var microphone: String {
        guard let d = one(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0)) else { return "" }; var s: Unmanaged<CFString>? = nil; s = one(d, kAudioDevicePropertyDeviceUID, s) ?? nil; return s?.takeRetainedValue() as String? ?? ""
    }

    // MARK: the cleaned microphone

    /// Takes what the Mac plays out of the sound, so a video isn't heard as you. It is also what makes Voice Isolation work.
    static var clean: Bool { Prefs.bool("helperClean", true) }
    /// Ready to start. Switching the cleaning on takes a second or two, but starting it later only a tenth.
    private(set) static var engine: AVAudioEngine?; private static var making = false
    static func prepare() {
        guard clean, !Helper.testing, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, engine == nil, !making else { return }; making = true
        DispatchQueue.global(qos: .utility).async {
            let e = AVAudioEngine(), i = e.inputNode; var ok = (try? i.setVoiceProcessingEnabled(true)) != nil
            if ok { i.voiceProcessingOtherAudioDuckingConfiguration = AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min); ok = i.outputFormat(forBus: 0).sampleRate > 0; if ok { e.prepare() } }          // your music stays as loud as it can
            DispatchQueue.main.async { making = false; if ok, clean { engine = e }; Helper.shared.note(ok ? "clean microphone ready" : "no clean microphone here"); if ok { Helper.shared.cleaner() } }
        }
    }
    static func drop() { engine = nil }
    /// Has it been seen that your voice comes through this microphone when it is cleaned?
    static var proven: Bool { get { Prefs.str("helperCleanProven", "") == microphone && !microphone.isEmpty } set { Prefs.d.set(newValue ? microphone : "", forKey: "helperCleanProven") } }
    /// One channel is enough, and all the recognizer can use.
    static func mono(_ b: AVAudioPCMBuffer, gain: Float = 1) -> AVAudioPCMBuffer? {
        if b.format.channelCount == 1, gain == 1 { return b }; guard let f = AVAudioFormat(standardFormatWithSampleRate: b.format.sampleRate, channels: 1), let o = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: b.frameLength), let a = b.floatChannelData, let c = o.floatChannelData else { return nil }
        o.frameLength = b.frameLength; let n = Int(b.frameLength); if gain == 1 { memcpy(c[0], a[0], n * MemoryLayout<Float>.size) } else { for k in 0..<n { c[0][k] = max(-1, min(1, a[0][k] * gain)) } }; return o
    }
    /// Many pieces of one sentence as a single one.
    static func join(_ l: [AVAudioPCMBuffer]) -> AVAudioPCMBuffer? {
        guard let f = l.first?.format, let o = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: l.reduce(0) { $0 + $1.frameLength }), let c = o.floatChannelData?[0] else { return nil }; var n = 0
        for b in l where b.format == f { if let a = b.floatChannelData?[0] { memcpy(c + n, a, Int(b.frameLength) * MemoryLayout<Float>.size); n += Int(b.frameLength) } }; o.frameLength = AVAudioFrameCount(n); return n > 0 ? o : nil
    }
    private static let look = NSLock(); private static var seen = (at: Date.distantPast, on: true, busy: false)
    /// Does the Mac play something? Safe to ask for every piece of sound: the answer is at most a second old, and yes until it is known.
    static var noisy: Bool {
        look.lock(); defer { look.unlock() }; let age = Date().timeIntervalSince(seen.at)
        if age > 0.5, !seen.busy { seen.busy = true; DispatchQueue.global(qos: .userInitiated).async { let on = !playing.isEmpty; look.lock(); seen = (Date(), on, false); look.unlock() } }
        return age > 3 || seen.on
    }
    static func loud(_ b: AVAudioPCMBuffer) -> Float { guard let c = b.floatChannelData?[0] else { return 0 }; var q: Float = 0; for k in stride(from: 0, to: Int(b.frameLength), by: 4) { q += c[k] * c[k] }; return sqrt(q / Float(max(1, b.frameLength / 4))) }
}

/// Listens along with the plain microphone until it is certain that the cleaned one hears you too.
/// If you talk and the cleaned one stays silent, the plain one takes over, including what you just said.
final class Twin {
    private let e = AVAudioEngine(), lock = NSLock(); private var kept: [AVAudioPCMBuffer] = [], floor: Float = 1, plain = 0.0, cleaned = 0.0, decided = false, began = Date(), tail = 0
    private let use: ([AVAudioPCMBuffer]) -> Void, fine: () -> Void; private var on = false
    init?(use: @escaping ([AVAudioPCMBuffer]) -> Void, fine: @escaping () -> Void) {
        self.use = use; self.fine = fine; let i = e.inputNode, f = i.outputFormat(forBus: 0); guard f.sampleRate > 0 else { return nil }
        i.installTap(onBus: 0, bufferSize: 1024, format: f) { [weak self] b, _ in self?.hear(b) }; e.prepare(); do { try e.start() } catch { i.removeTap(onBus: 0); return nil }
    }
    private func hear(_ b: AVAudioPCMBuffer) {
        guard let m = Sound.mono(b, gain: 64) else { return }; let l = Sound.loud(b), s = Double(b.frameLength) / b.format.sampleRate; lock.lock()
        if on { lock.unlock(); use([m]); return }; if decided { lock.unlock(); return }
        kept.append(m); if kept.count > Int(5 / s) { kept.removeFirst() }; floor = l < floor ? floor * 0.7 + l * 0.3 : floor * 1.002 + 1e-8; if l > floor * 3.2 { plain += s }
        // Only right after you pressed the key: then it is surely you who talks.
        let deaf = plain > 1.4 && cleaned < 0.12 && Date().timeIntervalSince(began) < 9, late = Date().timeIntervalSince(began) >= 9; if deaf { decided = true }; if late { decided = true; kept = [] }; let all = kept; lock.unlock()
        if deaf { if Sound.playing.isEmpty { lock.lock(); on = true; kept = []; lock.unlock(); use(all) } else { lock.lock(); decided = false; plain = 0; lock.unlock() } }          // while something plays, silence is exactly right
    }
    /// The cleaned microphone heard something.
    func heard(_ l: Float, _ s: Double) { lock.lock(); if l > 0.0035 { cleaned += s }; let ok = !decided && cleaned > 0.6 && plain > 0.3; if ok { decided = true; kept = [] }; lock.unlock(); if ok { fine() } }
    var tookOver: Bool { lock.lock(); defer { lock.unlock() }; return on }
    func stop() { e.inputNode.removeTap(onBus: 0); e.stop() }
}

/// Keeps the faint rest of a video away from the recognizer, which would still understand it. Only a voice that is clearly there opens the door.
/// The last quarter second is kept back, so the first sound of your first word isn't lost.
final class Door {
    static let level: Float = 0.006                      // about -44 dB. The rest of a video stays below -54, someone at the Mac is far above
    private var held: [AVAudioPCMBuffer] = [], time = 0.0, quiet = 9.0, open = false, above = 0.0; var peak: Float = 0
    func pass(_ b: AVAudioPCMBuffer, _ m: Float) -> [AVAudioPCMBuffer] {
        let s = Double(b.frameLength) / b.format.sampleRate; peak = max(peak, m); above = m > Door.level ? above + s : max(0, above - s); quiet = m > Door.level * 0.6 ? 0 : quiet + s
        if open { if quiet > 0.6 { open = false; above = 0 } else { return [b] } }
        held.append(b); time += s
        if above > 0.045 { open = true; quiet = 0; let l = held; held = []; time = 0; return l }           // not for a single click or knock
        var out: [AVAudioPCMBuffer] = []; while time > 0.28, let f = held.first { held.removeFirst(); time -= Double(f.frameLength) / f.format.sampleRate; out.append(Door.silence(like: f)) }; return out
    }
    private static func silence(like b: AVAudioPCMBuffer) -> AVAudioPCMBuffer { let o = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength)!; o.frameLength = b.frameLength; memset(o.floatChannelData![0], 0, Int(b.frameLength) * MemoryLayout<Float>.size); return o }
}
