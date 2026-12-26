// SecondEar: Apple's newer speech recognizer listens along. It makes different mistakes, so Claude gets both versions and can tell what was really said.
import AVFoundation
import Speech

@available(macOS 26, *)
final class SecondEar {
    private let lock = NSLock(), analyzer: SpeechAnalyzer, format: AVAudioFormat, convert: AVAudioConverter, input: AsyncStream<AnalyzerInput>.Continuation
    private var fixed = "", soft = "", fed = 0.0, cut = 0.0, reader: Task<Void, Never>?
    /// What it heard since the last new sentence.
    var text: String { lock.lock(); defer { lock.unlock() }; return (fixed + soft).trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Only with a language that is on this Mac. install gets a missing one.
    init?(_ locale: Locale, _ from: AVAudioFormat) async {
        guard SpeechTranscriber.isAvailable, let l = await SpeechTranscriber.supportedLocale(equivalentTo: locale), await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == l.identifier(.bcp47) }) else { return nil }
        let m = SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [m]), let k = AVAudioConverter(from: from, to: f) else { return nil }
        format = f; convert = k; analyzer = SpeechAnalyzer(modules: [m]); let (s, c) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(200)); input = c
        do { try await analyzer.start(inputSequence: s) } catch { return nil }
        reader = Task { [weak self] in do { for try await r in m.results { self?.take(String(r.text.characters), r.range.start.seconds, r.isFinal) } } catch {} }
    }
    private func take(_ t: String, _ at: Double, _ final: Bool) {
        lock.lock(); defer { lock.unlock() }; guard at >= cut - 0.25 else { return }           // still about the sentence before
        if final { fixed += t; soft = "" } else { soft = t }
    }
    func feed(_ b: AVAudioPCMBuffer) {
        let n = AVAudioFrameCount(Double(b.frameLength) * format.sampleRate / b.format.sampleRate) + 32; guard let o = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n) else { return }
        var given = false; convert.convert(to: o, error: nil) { _, s in if given { s.pointee = .noDataNow; return nil }; given = true; s.pointee = .haveData; return b }
        guard o.frameLength > 0 else { return }; lock.lock(); fed += Double(o.frameLength) / format.sampleRate; lock.unlock(); input.yield(AnalyzerInput(buffer: o))
    }
    func next() { lock.lock(); cut = fed; fixed = ""; soft = ""; lock.unlock(); let a = analyzer; Task { try? await a.finalize(through: nil) } }
    /// Lets macOS fetch Apple's speech model for this language, once. Only the model comes in, nothing of yours goes out.
    static func install(_ locale: Locale) async -> Bool {
        guard SpeechTranscriber.isAvailable, let l = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return false }
        if await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == l.identifier(.bcp47) }) { return true }
        let m = SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
        do { if let r = try await AssetInventory.assetInstallationRequest(supporting: [m]) { try await r.downloadAndInstall() }; return true } catch { return false }
    }
    /// A whole sentence at once, for the voice check. Nil: this language isn't here.
    static func read(_ b: AVAudioPCMBuffer, _ locale: Locale) async -> String? {
        guard let e = await SecondEar(locale, b.format) else { return nil }; e.feed(b); e.input.finish(); try? await e.analyzer.finalizeAndFinishThroughEndOfInput(); await e.reader?.value; return e.text
    }
    func stop() { input.finish(); reader?.cancel(); let a = analyzer; Task { await a.cancelAndFinishNow() } }
}
