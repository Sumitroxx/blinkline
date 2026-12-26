// Apps: finds an app by the name you say, also when it sits in a folder or was misheard.
import AppKit

enum Apps {
    typealias App = (name: String, url: URL)
    private static var list: [App] = [], read = Date.distantPast
    private static let lock = NSLock()
    /// Letters and digits only: "What's App", "whatsapp" and names with invisible marks are all the same.
    static func tidy(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.properties.generalCategory != .format })).trimmingCharacters(in: .whitespacesAndNewlines) }
    static func clean(_ s: String) -> String { String(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }) }
    /// All apps. Looking through the folders can take a second, so an old list is used until the new one is there.
    static var all: [App] {
        lock.lock(); let l = list, old = Date().timeIntervalSince(read) > 300, go = old && !busy; if go { busy = true }; lock.unlock()
        if l.isEmpty { return renew() }; if go { DispatchQueue.global(qos: .utility).async { _ = renew() } }; return l
    }
    private static var busy = false
    @discardableResult private static func renew() -> [App] {
        let fm = FileManager.default; var out: [App] = [], seen = Set<String>()
        func scan(_ d: String, _ deep: Int) {
            for f in (try? fm.contentsOfDirectory(atPath: d)) ?? [] where !f.hasPrefix(".") {
                let p = d + "/" + f
                if f.hasSuffix(".app") { for n in Set([String(f.dropLast(4)), fm.displayName(atPath: p).replacingOccurrences(of: ".app", with: "")]) where seen.insert(clean(n) + p).inserted { out.append((n, URL(fileURLWithPath: p))) } }
                else if deep > 0, (try? fm.attributesOfItem(atPath: p)[.type] as? FileAttributeType) == .typeDirectory { scan(p, deep - 1) }        // some apps live in a folder of their own
            }
        }
        scan("/Applications", 2); scan(NSHomeDirectory() + "/Applications", 1); scan("/System/Applications", 1)
        for r in NSWorkspace.shared.runningApplications where r.activationPolicy == .regular { if let u = r.bundleURL, let n = r.localizedName, seen.insert(clean(n) + u.path).inserted { out.append((n, u)) } }
        out.append(("Finder", URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))); lock.lock(); list = out; read = Date(); busy = false; lock.unlock(); return out
    }
    /// Without the maker and the year, as people say it: "Google Chrome" is Chrome, "Adobe Premiere Pro 2026" is Premiere Pro.
    static func short(_ n: String) -> String { clean(n.replacingOccurrences(of: "^(Google|Microsoft|Adobe) +| +20\\d\\d$", with: "", options: .regularExpression)) }
    private static let nick = ["vscode": "visualstudiocode", "systempreferences": "systemsettings"]
    /// The exact name, the name without its maker, or the start of it.
    static func named(_ n: String, in l: [App]? = nil) -> App? {
        let c = clean(n), q = nick[c] ?? c, l = l ?? all; guard q.count >= 2 else { return nil }
        return l.first { clean($0.name) == q } ?? l.first { short($0.name) == q } ?? l.filter { clean($0.name).hasPrefix(q) }.min { $0.name.count < $1.name.count }
    }
    /// The best guess for a name that was said, or nil when nothing comes close.
    static func find(_ n: String, in l: [App]? = nil) -> App? {
        let l = l ?? all; if let a = named(n, in: l) { return a }
        let q = clean(n); guard q.count >= 4 else { return nil }
        if let a = l.first(where: { clean($0.name).contains(q) }) ?? l.first(where: { clean($0.name).count >= 5 && q.contains(clean($0.name)) }) { return a }
        guard let b = l.map({ ($0, far(q, clean($0.name))) }).min(by: { $0.1 < $1.1 }), b.1 <= max(1, q.count / 4) else { return nil }; return b.0
    }
    /// The names that come closest.
    static func like(_ n: String) -> [String] { let q = clean(n); return Array(all.map { ($0.name, far(q, clean($0.name))) }.sorted { $0.1 < $1.1 }.prefix(5).map(\.0)) }
    /// How many letters differ.
    static func far(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b); if a.isEmpty || b.isEmpty { return max(a.count, b.count) }; var r = Array(0...b.count)
        for i in 1...a.count { var d = r[0]; r[0] = i; for j in 1...b.count { let k = r[j]; r[j] = min(r[j] + 1, r[j - 1] + 1, d + (a[i - 1] == b[j - 1] ? 0 : 1)); d = k } }
        return r[b.count]
    }
}
