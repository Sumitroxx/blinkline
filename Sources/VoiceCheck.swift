// VoiceCheck: you read five lines aloud, and it finds out which way of listening understands you best on this Mac.
// The sound stays in memory and is gone when the check is over. Nothing is sent anywhere.
import AppKit
import AVFoundation
import Speech
import SwiftUI

final class VoiceCheck: ObservableObject {
    static let shared = VoiceCheck()
    enum Step: Equatable { case idle, reading(Int), comparing(Int, Int), done(good: Bool) }
    @Published private(set) var step = Step.idle
    @Published private(set) var says = ""                   // the result, or what went wrong
    @Published private(set) var hears = false               // your voice is coming in
    var busy: Bool { switch step { case .reading, .comparing: true; default: false } }

    /// One microphone, with the sound of every line. Filled by the sound thread, read by the main one.
    private final class Mic {
        let e: AVAudioEngine, clean: Bool; private let lock = NSLock(); private var parts: [[AVAudioPCMBuffer]] = [], voiced: [Double] = [], line = 0, floor: Float = 1, at = Date.distantPast, on = false
        init(_ e: AVAudioEngine, clean: Bool) { self.e = e; self.clean = clean; parts = Hearing.lines.map { _ in [] }; voiced = Hearing.lines.map { _ in 0 } }
        func start() -> Bool {
            let i = e.inputNode, f = i.outputFormat(forBus: 0); guard f.sampleRate > 0, f.channelCount > 0 else { return false }
            i.installTap(onBus: 0, bufferSize: 1024, format: f) { [weak self] b, _ in self?.take(b) }; e.prepare(); do { try e.start(); on = true } catch { i.removeTap(onBus: 0) }; return on
        }
        private func take(_ b: AVAudioPCMBuffer) {
            guard let m = Sound.mono(b, gain: 0.9999) else { return }; let l = Sound.loud(m), s = Double(m.frameLength) / m.format.sampleRate          // the gain is only there to get a copy of our own
            lock.lock(); defer { lock.unlock() }; guard parts.indices.contains(line) else { return }; parts[line].append(m)
            floor = l < floor ? floor * 0.7 + l * 0.3 : floor * 1.002 + 1e-8; if clean ? l > 0.0035 : l > floor * 3.2 { voiced[line] += s; at = Date() }          // beside the cleaned one the plain one is very quiet, so only the difference counts
        }
        /// Seconds of voice in this line, and since the last of it.
        var now: (spoken: Double, quiet: Double) { lock.lock(); defer { lock.unlock() }; return (parts.indices.contains(line) ? voiced[line] : 0, Date().timeIntervalSince(at)) }
        func next() { lock.lock(); line += 1; at = .distantPast; lock.unlock() }
        func stop() { guard on else { return }; on = false; e.inputNode.removeTap(onBus: 0); e.stop() }
        /// The sound of each line in one piece and loud enough. Nil for a line without a voice.
        func sound() -> [AVAudioPCMBuffer?] {
            lock.lock(); let p = parts, v = voiced; parts = []; lock.unlock()
            return p.indices.map { i in
                guard v[i] > 0.4, let j = Sound.join(p[i]), let c = j.floatChannelData?[0] else { return nil }; var top: Float = 0; for k in 0..<Int(j.frameLength) { top = max(top, abs(c[k])) }
                return top > 0 && top < 0.2 ? Sound.mono(j, gain: min(64, 0.5 / top)) : j
            }
        }
    }
    private var mics: [Mic] = [], tick: Timer?, ticket = 0, since = Date()

    // MARK: reading

    func start() {
        guard !busy else { return }; guard !Helper.testing, Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else { end("The voice check only works in the installed app."); return }
        guard Ear.locale(Helper.shared.tongue).language.languageCode?.identifier == "en" else { end("The voice check is in English. Choose English under “I speak” first, or keep your language as it is."); return }
        ticket += 1; let mine = ticket; NotchModel.shared.open(.helper, pinned: true)
        SFSpeechRecognizer.requestAuthorization { st in DispatchQueue.main.async {
            guard self.ticket == mine else { return }; guard st == .authorized else { Ear.settings("Privacy_SpeechRecognition"); self.end("Switch on Speech Recognition for Blinkline. I opened the page for you."); return }
            AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async {
                guard self.ticket == mine else { return }; guard ok else { Ear.settings("Privacy_Microphone"); self.end("Switch on the Microphone for Blinkline. I opened the page for you."); return }; self.record(mine)
            } }
        } }
    }
    private func record(_ mine: Int) {
        NotchModel.shared.open(.helper, pinned: true)          // a question from macOS may have closed it, and the microphone never runs without a sign
        Helper.shared.stopListening("voice check"); says = ""; hears = false; step = .reading(0); since = Date()
        // The cleaned microphone is borrowed for good, so Blinky can't start the same one meanwhile. A new one is prepared at the end.
        let warm = Sound.clean ? Sound.engine : nil; Sound.drop()
        if #available(macOS 26, *) { for t in tongues { Task.detached(priority: .utility) { _ = await SecondEar.install(Ear.locale(t)) } } }          // while you read, so it is ready for the comparison
        DispatchQueue.global(qos: .userInitiated).async {
            var l: [Mic] = []; if let warm { let m = Mic(warm, clean: true); if m.start() { l.append(m) } }; let p = Mic(AVAudioEngine(), clean: false); if p.start() { l.append(p) }
            DispatchQueue.main.async {
                guard self.ticket == mine else { VoiceCheck.close(l); return }; guard !l.isEmpty else { self.end("I can't hear a microphone."); Sound.prepare(); return }
                self.mics = l; self.since = Date(); self.tick?.invalidate(); self.tick = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.look() }
            }
        }
    }
    private func look() {
        guard case .reading = step else { return }
        if Helper.shared.state == .listening { stop(); return }          // you talk to Blinky now
        guard mics.allSatisfy({ $0.e.isRunning }) else { fail("The microphone changed. Start the check again."); return }
        let l = mics.map(\.now), n = l.first { $0.spoken > 0.3 } ?? l[0], loud = n.quiet < 0.25; if loud != hears { hears = loud }
        if n.spoken > 0.5, n.quiet > 1.3 { next() } else if Date().timeIntervalSince(since) > 40 { n.spoken > 0.5 ? next() : fail("I heard nothing. Check in System Settings, Sound, which microphone is in use.") }
    }
    func next() {
        guard case .reading(let i) = step, !mics.isEmpty else { return }; since = Date(); hears = false; if i + 1 < Hearing.lines.count { mics.forEach { $0.next() }; step = .reading(i + 1) } else { compare() }
    }
    func stop() { guard busy else { return }; fail("") }
    private func fail(_ w: String) { ticket += 1; release(); end(w) }
    private func end(_ w: String, good: Bool = false) { says = w; hears = false; step = w.isEmpty ? .idle : .done(good: good) }
    private func release() { tick?.invalidate(); tick = nil; let l = mics; mics = []; VoiceCheck.close(l) }
    private static func close(_ l: [Mic]) { DispatchQueue.global(qos: .userInitiated).async { l.forEach { $0.stop() }; DispatchQueue.main.async { Sound.prepare() } } }

    // MARK: comparing

    /// The languages to try: yours first, then the other kinds of English.
    private var tongues: [String] { let t = Helper.shared.tongue, me = Ear.locale(t).identifier(.bcp47); return [t] + ["en-IN", "en-US"].filter { Ear.locale($0).identifier(.bcp47) != me } }
    private func compare() {
        let mine = ticket, l = mics; step = .comparing(0, 1); release()
        let now = Hearing.Way(tongue: Helper.shared.tongue, new: Prefs.str("helperEar", "") == "new", hints: Prefs.bool("helperHints", true)), langs = tongues
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.localizedName), names = Learn.shared.names, screen = Ear.names
        let many = Hearing.hints(learned: names, screen: screen, apps: apps, few: false), few = Hearing.hints(learned: names, screen: screen, apps: apps, few: true)
        Task.detached(priority: .userInitiated) {
            let all = l.map { (clean: $0.clean, sound: $0.sound()) }, enough = all.filter { $0.sound.compactMap { $0 }.count > 2 }
            guard let base = enough.first(where: { $0.clean }) ?? enough.first else { await self.show(mine, "I heard too little. Read at least three lines aloud, at your normal loudness."); return }
            let use = Hearing.lines.indices.filter { base.sound[$0] != nil }, total = use.reduce(0) { $0 + Hearing.words(Hearing.lines[$1]).count }
            var ways: [Hearing.Way] = []; for t in langs { ways += [true, false].map { Hearing.Way(tongue: t, new: false, hints: $0) }; if #available(macOS 26, *) { ways.append(Hearing.Way(tongue: t, new: true, hints: now.hints)) } }
            let steps = (ways.count + 1) * use.count; var at = 0, found: [Hearing.Way: Int] = [:]
            /// The mistakes in all lines. Nil when this way doesn't exist on this Mac.
            func score(_ w: Hearing.Way, _ s: [AVAudioPCMBuffer?]) async -> Int? {
                var bad = 0; for (k, i) in use.enumerated() {
                    guard await self.counts(mine, at, steps) else { return nil }; at += 1; let t: String? = if let b = s[i] { await VoiceCheck.read(b, w, w.hints ? many : few) } else { "" }
                    if t == nil, k == 0 { at += use.count - 1; return nil }; bad += min(Hearing.words(Hearing.lines[i]).count, Hearing.errors(Hearing.lines[i], t ?? ""))
                }; return bad
            }
            for w in ways { if let n = await score(w, base.sound) { found[w] = n } }
            guard await self.counts(mine, at, steps) else { return }
            guard !found.isEmpty else { await self.show(mine, "No speech recognition works on this Mac without the internet yet. Switch on Dictation in System Settings, Keyboard, for your language, and try again in a few minutes."); return }
            let win = Hearing.best(found, now: now, of: total), bad = found[win] ?? total, was = found[now]; func right(_ n: Int) -> Int { max(0, 100 - Int((Double(n) * 100 / Double(max(1, total))).rounded())) }
            var tip = ""; let far = max(2, total / 25)
            if bad * 4 > total { tip = "That is still a lot of mistakes. Move closer, choose another microphone in System Settings, Sound, or switch on Voice Isolation under More settings." }
            if base.clean, let p = all.first(where: { !$0.clean }), let n = await score(win, p.sound), bad - n >= far { tip = "Without “Ignore videos and music from this Mac” it would be \(right(n)). You can switch that off under More settings, but then a video can be heard as if it were you." }
            let how = VoiceCheck.name(win), text = win == now ? "\(right(bad)) of 100 words right. Nothing else was clearly better, so everything stays as it is: \(how)." : "\(right(bad)) of 100 words right now" + (was.map { ", before it was \(right($0))" } ?? "") + ". Blinky listens with \(how) from now on."
            await self.show(mine, text + (tip.isEmpty ? "" : "\n" + tip), good: bad * 4 <= total, win == now ? nil : win)
        }
    }
    @MainActor private func counts(_ mine: Int, _ n: Int, _ of: Int) -> Bool { guard ticket == mine else { return false }; step = .comparing(min(n, of), of); return true }
    @MainActor private func show(_ mine: Int, _ t: String, good: Bool = false, _ w: Hearing.Way? = nil) {
        guard ticket == mine else { return }; if let w { Helper.shared.tongue = w.tongue; Prefs.d.set(w.new ? "new" : "", forKey: "helperEar"); Prefs.d.set(w.hints, forKey: "helperHints") }; Helper.shared.note("voice check done"); end(t, good: good)
        let m = NotchModel.shared; if !(m.open && m.tab == .helper) { Bubble.shared.say(good ? "Voice check done" : "Voice check", t) }
    }
    private static func name(_ w: Hearing.Way) -> String {
        (Ear.tongues.first { $0.0 == w.tongue }.map { $0.0.isEmpty ? "your Mac's language" : $0.1 } ?? w.tongue) + (w.new ? " and Apple's newer recognizer" : w.hints ? ", Apple's older recognizer and the names on your screen" : ", Apple's older recognizer, without the names on your screen")
    }

    // MARK: one line, one way

    private static func read(_ b: AVAudioPCMBuffer, _ w: Hearing.Way, _ hints: [String]) async -> String? {
        let l = Ear.locale(w.tongue); if w.new { if #available(macOS 26, *) { return await within(12) { await SecondEar.read(b, l) } }; return nil }
        return await old(b, l, hints)
    }
    /// The older recognizer, only when it works on this Mac itself. No words at all is an answer too: "".
    private static func old(_ b: AVAudioPCMBuffer, _ l: Locale, _ hints: [String]) async -> String? {
        guard let r = SFSpeechRecognizer(locale: l), r.isAvailable, r.supportsOnDeviceRecognition else { return nil }; r.queue = OperationQueue()
        let q = SFSpeechAudioBufferRecognitionRequest(); q.requiresOnDeviceRecognition = true; q.shouldReportPartialResults = false; q.taskHint = .dictation; q.contextualStrings = hints
        return await withCheckedContinuation { c in
            let once = Once(c); let t = r.recognitionTask(with: q) { res, err in
                if let res, res.isFinal { once.give(res.bestTranscription.formattedString) } else if let e = err as NSError? { once.give(e.code == 1110 ? "" : nil) }          // 1110: no speech in it
            }
            q.append(b); q.endAudio(); DispatchQueue.global().asyncAfter(deadline: .now() + 12) { once.give(nil); t.cancel(); _ = r }          // r has to live as long as its task
        }
    }
    private static func within(_ s: Double, _ f: @escaping () async -> String?) async -> String? {
        await withCheckedContinuation { c in let once = Once(c), t = Task.detached { once.give(await f()) }; DispatchQueue.global().asyncAfter(deadline: .now() + s) { once.give(nil); t.cancel() } }
    }
    /// The first answer counts, whether it is the text or the end of the time.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock(); private var c: CheckedContinuation<String?, Never>?
        init(_ c: CheckedContinuation<String?, Never>) { self.c = c }
        func give(_ t: String?) { lock.lock(); let k = c; c = nil; lock.unlock(); k?.resume(returning: t) }
    }
}

struct VoiceCheckCard: View {
    @ObservedObject private var v = VoiceCheck.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            switch v.step {
            case .idle: top("Does it hear the wrong words?", "Read five short lines aloud, and it finds what understands you best") { Chip("Voice check", icon: "waveform") { v.start() } }
            case .reading(let i):
                top("Read this aloud · \(i + 1) of \(Hearing.lines.count)", v.hears ? "I hear you" : "The next line comes by itself") { HStack(spacing: 6) { Chip("Next") { v.next() }; Chip("Stop", tint: .hot) { v.stop() } } }
                Text("“\(Hearing.lines[min(i, Hearing.lines.count - 1)])”").font(.system(size: 16, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            case .comparing(let n, let of): top("Comparing · \(n * 100 / max(1, of)) %", "It tries every way of listening on what you read. Up to a minute or two") { Chip("Stop", tint: .hot) { v.stop() } }
            case .done(let good):
                top(good ? "Voice check done" : "Voice check", v.says) { Chip("Again", icon: "arrow.clockwise") { v.start() } }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10).card(18).onDisappear { if case .reading = v.step { v.stop(); if Helper.shared.state != .listening { Bubble.shared.say("Voice check stopped", "Nothing was changed") } } }          // no microphone without a sign of it
    }
    private func top<B: View>(_ t: String, _ s: String, @ViewBuilder _ b: () -> B) -> some View {
        HStack(spacing: 10) { VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 13, weight: .semibold)); Text(s).quiet(11.5).fixedSize(horizontal: false, vertical: true) }; Spacer(minLength: 8); b() }
    }
}
