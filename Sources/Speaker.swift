// Speaker: says a few words with a voice that is already on this Mac.
// Apps only get the plain voices, so it uses macOS's own "say", which also knows the better ones.
import AppKit

final class Speaker {
    static let shared = Speaker()
    /// Called with true when it starts to speak and with false when it has finished.
    var onChange: ((Bool) -> Void)?
    private var now: Process?, said = "", ended = Date.distantPast
    var busy: Bool { now?.isRunning == true }
    /// Is this only its own voice, coming back through the microphone?
    func echo(_ t: String) -> Bool { guard busy || Date().timeIntervalSince(ended) < 0.7 else { return false }; let w = Aim.words(t), m = Set(Aim.words(said)); return !w.isEmpty && w.allSatisfy(m.contains) }
    /// Voices for English as spoken here first, then an American one. Empty until load() is done.
    private(set) static var voices: [(id: String, name: String)] = []
    /// Asks in the background. Waiting for "say" on the main thread lets a page draw itself again halfway, and that crashed the notch.
    static func load(tries: Int = 3, _ done: @escaping () -> Void) {
        let here = Ear.locale(Prefs.str("helperVoice", "")).identifier.replacingOccurrences(of: "-", with: "_")
        DispatchQueue.global(qos: .utility).async {
            let v = find(here)
            DispatchQueue.main.async { if v.isEmpty, tries > 1 { after(3) { load(tries: tries - 1, done) } } else { voices = v; done() } }
        }
    }
    static func find(_ here: String) -> [(id: String, name: String)] {
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-v", "?"]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; guard (try? p.run()) != nil else { return [] }
        let t = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
        return pick(t, here)
    }
    /// macOS writes the same voice as "Tara" or as "Tara (English (India))", sometimes twice.
    static func pick(_ t: String, _ here: String) -> [(id: String, name: String)] {
        var l: [(String, String)] = []
        for x in t.split(separator: "\n") {
            guard let r = x.range(of: " +[a-z]{2}_[A-Z]{2} ", options: .regularExpression) else { continue }
            let n = String(x[..<r.lowerBound]).components(separatedBy: " (")[0].trimmingCharacters(in: .whitespaces), c = x[r].trimmingCharacters(in: .whitespaces); if !l.contains(where: { $0 == (n, c) }) { l.append((n, c)) }
        }
        let best = ["Tara", "Aman", "Samantha", "Ava", "Zoe", "Daniel", "Karen", "Moira"], odd = ["Eddy", "Flo", "Grandma", "Grandpa", "Reed", "Rocko", "Sandy", "Shelley"]          // the joke voices stay out
        func some(_ c: String, _ n: Int) -> [String] { let v = l.filter { $0.1 == c && !odd.contains($0.0) && (c == here || best.contains($0.0)) }.map(\.0)
            return Array(v.sorted { (best.firstIndex(of: $0) ?? 99, $0) < (best.firstIndex(of: $1) ?? 99, $1) }.prefix(n)) }
        let mine = here.hasPrefix("en_") && here != "en_US" ? some(here, 2) : []; return (mine + some("en_US", 1)).map { ($0, $0) }
    }
    func say(_ t: String, _ voice: String?) {
        stop(); let p = Process(), i = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = (voice.map { ["-v", $0] } ?? []) + ["-r", "185", "-f", "-"]; p.standardInput = i; p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] x in DispatchQueue.main.async { guard let self, self.now === x else { return }; self.now = nil; self.ended = Date(); self.onChange?(false) } }
        guard (try? p.run()) != nil else { onChange?(false); return }; now = p; said = t; onChange?(true); i.fileHandleForWriting.write(Data(t.utf8)); try? i.fileHandleForWriting.close()
    }
    func stop() { guard let p = now else { return }; now = nil; ended = Date(); p.terminate(); onChange?(false) }
}
