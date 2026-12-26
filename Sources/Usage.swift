// Usage: the Claude accounts, their plan limits, history, forecasts and warnings.
import AppKit
import SwiftUI

struct Limit: Equatable {
    let key: String, title: String, pct: Double, reset: Date?, window: TimeInterval?
    /// The reset time has passed since these numbers were read, so the real value is close to zero.
    var lapsed: Bool { reset.map { $0.timeIntervalSinceNow <= 0 } ?? false }
    var now: Double { lapsed ? 0 : pct }
    var elapsed: Double? { guard let r = reset, let w = window, !lapsed else { return nil }; return max(0, min(1, 1 - r.timeIntervalSinceNow / w)) }
    /// Where this lands at the reset if use goes on at the same average speed.
    var projected: Double? { guard let e = elapsed, e > 0.04, pct > 0 else { return nil }; return pct / e }
    /// Seconds until it runs out at this speed, only if that is before the reset.
    var runsOut: TimeInterval? {
        guard let r = reset, let w = window, pct > 0, !lapsed else { return nil }
        if pct >= 100 { return 0 }
        let gone = max(300, Date().timeIntervalSince(r.addingTimeInterval(-w))), left = (100 - pct) / (pct / gone)
        return Date().addingTimeInterval(left) < r ? left : nil
    }
}

struct Usage {
    var limits: [Limit] = [], error: String?, updated: Date?
    subscript(_ k: String) -> Limit? { limits.first { $0.key == k } }
    var five: Limit? { self["five_hour"] }
    var week: Limit? { self["seven_day"] }
    var locked: Bool { (limits.isEmpty && updated == nil && error != "Offline") || ["Keychain", "signed in", "Sign-in", "logged in", "expired"].contains { error?.contains($0) ?? false } }
    /// How much can still be used right now: the tighter of the two limits.
    var free: Double { limits.isEmpty ? 0 : 100 - max(five?.now ?? 0, week?.now ?? 0) }
}

final class UsageStore: ObservableObject {
    static let shared = UsageStore()
    @Published var usage: [String: Usage] = [:]
    @Published var history: [String: [(t: Double, five: Double, week: Double)]] = [:]
    @Published var busy = false
    var onReset: ((Account, Limit) -> Void)?, onHigh: ((Account, Limit) -> Void)?
    private var timer: Timer?, lastFetch = Date.distantPast

    subscript(_ a: Account) -> Usage { usage[a.name] ?? Usage() }
    /// Highest 5-hour value right now, for the closed handle's colour.
    var worst: Double { Account.all.map { self[$0].five?.now ?? 0 }.max() ?? 0 }
    /// The account with clearly more room, if switching is worth it.
    var better: Account? {
        guard Account.all.count > 1 else { return nil }
        let s = Account.all.filter { !self[$0].limits.isEmpty }.sorted { self[$0].free > self[$1].free }
        guard s.count > 1, self[s[0]].free - self[s[1]].free >= 10 else { return nil }
        return s[0]
    }
    func start() { load(); fetch(); schedule() }
    func schedule() {
        timer?.invalidate(); timer = every(Double(Prefs.shared.minutes * 60)) { [weak self] in self?.fetch() }
    }
    /// The accounts whose numbers are known. Without any, the usage page and card stay away.
    var known: Bool { Account.all.contains { !self[$0].limits.isEmpty } }
    /// Numbers are there, or can be asked for. Then the card on Home is there too, with its refresh button.
    var askable: Bool { known || AccountStore.shared.on && Paths.claude != nil }
    /// Claude's own command tells the limits with /usage, which costs nothing. This app never sees or opens a sign-in.
    /// now: you pressed the button, so it asks at once, also when Claude gave no numbers before.
    func fetch(force: Bool = false, now: Bool = false) {
        if now, !Helper.testing, !busy {          // a press always gets an answer
            if Paths.claude == nil { ControlStore.shared.say("Claude Code isn't on this Mac"); return }
            if Date().timeIntervalSince(lastFetch) <= 5 { ControlStore.shared.say("Just refreshed"); return }
        }
        guard !Helper.testing, !busy, AccountStore.shared.on, let exe = Paths.claude, Date().timeIntervalSince(lastFetch) > (now ? 5 : UsageStore.gap(misses, force)) else { return }
        let at = UsageStore.places(Account.all.map(\.name), UsageStore.profiles) { Paths.exists(Paths.home + "/" + $0) }; for a in Account.all where at[a.name] == nil { take(a, Usage(error: "No folder found")) }; busy = true; found = false; lastFetch = Date(); ask(Account.all.filter { at[$0.name] != nil }, at, exe)
    }
    /// Seconds until it may ask again. A Claude that gave no numbers three times in a row is asked four times a day, not all the time.
    static func gap(_ misses: Int, _ open: Bool) -> Double { misses > 2 ? 21600 : open ? 120 : 600 }
    private var misses = 0, found = false
    /// One account after the other, so it stays light.
    private func ask(_ l: [Account], _ at: [String: String], _ exe: String) {
        guard let a = l.first, let folder = at[a.name] else { busy = false; misses = found ? 0 : misses + 1; save(); return }
        var e = ["USAGECARD_SKIP": "1"]; if !folder.isEmpty { e["CLAUDE_CONFIG_DIR"] = Paths.home + "/" + folder }
        var over = false; let finish: ([Limit]) -> Void = { [weak self] got in
            guard let self, !over else { return }; over = true; if !got.isEmpty { self.found = true }
            self.take(a, got.isEmpty ? Usage(error: "No new numbers from Claude") : Usage(limits: got, updated: Date())); self.ask(Array(l.dropFirst()), at, exe)
        }
        after(40) { finish([]) }          // a Claude that never ends doesn't block the button
        run(exe, ["-p", "/usage", "--output-format", "stream-json", "--verbose", "--strict-mcp-config", "--no-session-persistence", "--tools", "", "--setting-sources", ""], env: e) { out, _ in finish(UsageStore.report(out)) }
    }
    static var profiles: [String: [String]] { Dictionary(Account.all.map { ($0.name, $0.profiles) }, uniquingKeysWith: { a, _ in a }) }
    /// Where Claude keeps each account. A folder with the account's name, such as .claude-work, is clear. The usual folder, written as "", belongs to the one account that is left. When several are left nobody can say whose it is, so none of them gets its numbers.
    static func places(_ names: [String], _ profiles: [String: [String]] = [:], _ there: (String) -> Bool) -> [String: String] {
        var p: [String: String] = [:]
        for n in names { if let f = profiles[n]?.map({ "." + $0.lowercased() }).first(where: { $0.hasPrefix(".claude-") && there($0) }), !p.values.contains(f) { p[n] = f } }          // the app's own folder says it best, whatever you call the account
        for n in names where p[n] == nil { var s = n.lowercased(); if s.hasPrefix("claude ") { s.removeFirst(7) }; let f = ".claude-" + s.replacingOccurrences(of: " ", with: "-"); if there(f), !p.values.contains(f) { p[n] = f } }
        let left = names.filter { p[$0] == nil }; if left.count == 1 { p[left[0]] = "" }; return p
    }
    /// Reads the limits out of what the command wrote.
    static func report(_ out: String) -> [Limit] {
        for l in out.split(separator: "\n") where l.contains("\"usage_report\"") {
            guard let o = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any], let u = o["usage_report"] as? [String: Any], let all = (u["rate_limits"] as? [String: Any])?["limits"] as? [[String: Any]] else { continue }
            return all.compactMap { x in
                guard let p = (x["percent"] as? NSNumber)?.doubleValue, let k = x["kind"] as? String, k == "session" || k == "weekly_all" else { return nil }; let five = k == "session"
                return Limit(key: five ? "five_hour" : "seven_day", title: five ? "5-hour" : "Weekly", pct: p, reset: (x["resets_at"] as? String).flatMap(when), window: five ? 18000 : 604800)
            }
        }
        return []
    }
    private static func when(_ s: String) -> Date? { let f = ISO8601DateFormatter(); if let d = f.date(from: s) { return d }; f.formatOptions.insert(.withFractionalSeconds); return f.date(from: s) }
    static func limits(_ x: Any?) -> [Limit] {
        (x as? [[String: Any]] ?? []).compactMap { l in
            guard let k = l["key"] as? String, let t = l["title"] as? String, let p = (l["pct"] as? NSNumber)?.doubleValue else { return nil }
            let w = (l["window"] as? NSNumber)?.doubleValue ?? (k == "five_hour" ? 18000 : k.hasPrefix("seven_day") ? 604800 : nil)
            return Limit(key: k, title: t, pct: p, reset: (l["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }, window: w)
        }
    }
    private func take(_ a: Account, _ new: Usage) {
        let old = self[a]
        if new.error == nil {
            warn(a, old, new)
            usage[a.name] = new
            if let f = new.five {
                let t = Date().timeIntervalSince1970
                history[a.name, default: []].append((t, f.pct, new.week?.pct ?? 0)); thin(a.name, t)
            }
        } else if old.limits.isEmpty { usage[a.name] = new }
        else { usage[a.name]?.error = new.error }       // keep the last good numbers, but say so
    }
    /// Every point for a day, then one per 20 minutes for eight days.
    private func thin(_ n: String, _ now: Double) {
        var last = 0.0
        history[n] = history[n]?.filter { p in
            if p.t > now - 86400 { return true }
            if p.t < now - 8 * 86400 { return false }
            if p.t - last >= 1200 { last = p.t; return true }; return false
        }
    }
    private func warn(_ a: Account, _ old: Usage, _ new: Usage) {
        guard Prefs.shared.alerts else { return }
        for l in new.limits {
            let key = l.reset.map { String(Int($0.timeIntervalSince1970 / 600)) } ?? "-"
            for th in [95.0, 80.0] where l.pct >= th {
                let k = "alert|\(a.name)|\(l.key)|\(key)|\(Int(th))"
                if !Prefs.d.bool(forKey: k) { Prefs.d.set(true, forKey: k); onHigh?(a, l) }
                break
            }
            if let o = old[l.key], o.pct >= 50, l.pct < o.pct - 30 { onReset?(a, l) }
        }
    }

    // MARK: saved snapshot (percentages only, no secrets)

    private func save() {
        let accs: [[String: Any]] = Account.all.map { a in
            let u = self[a]
            var o: [String: Any] = ["name": a.name, "limits": u.limits.map { ["key": $0.key, "title": $0.title, "pct": $0.pct, "resets_at": $0.reset.map { Int($0.timeIntervalSince1970) } ?? NSNull()] as [String: Any] },
                                    "history": (history[a.name] ?? []).map { [Int($0.t), $0.five, $0.week] as [Any] }]
            if let e = u.error { o["error"] = e }
            if let t = u.updated { o["updated"] = Int(t.timeIntervalSince1970) }
            return o
        }
        try? FileManager.default.createDirectory(atPath: Paths.state, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: ["updated": Int(Date().timeIntervalSince1970), "accounts": accs]) {
            try? d.write(to: URL(fileURLWithPath: Paths.snapshot), options: .atomic)
        }
    }
    private func load() {
        guard let d = FileManager.default.contents(atPath: Paths.snapshot), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let accs = j["accounts"] as? [[String: Any]] else { return }
        for o in accs {
            guard let n = o["name"] as? String, Account.all.contains(where: { $0.name == n }) else { continue }
            usage[n] = Usage(limits: UsageStore.limits(o["limits"]), error: o["error"] as? String, updated: (o["updated"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
            history[n] = (o["history"] as? [[NSNumber]] ?? []).compactMap { $0.count >= 2 ? ($0[0].doubleValue, $0[1].doubleValue, $0.count > 2 ? $0[2].doubleValue : -1) : nil }
        }
    }
}

// MARK: tokens, counted from Claude Code's own chat logs

struct Tok: Codable, Equatable { var all = 0, fresh = 0, cost = 0.0
    static func + (a: Tok, b: Tok) -> Tok { Tok(all: a.all + b.all, fresh: a.fresh + b.fresh, cost: a.cost + b.cost) }
    /// What a reply weighs against your limits, in list prices. Measured from Claude's own cost reports, December 2026.
    static func weigh(_ family: String, _ u: [String: Any]) -> Double {
        func n(_ d: [String: Any]?, _ k: String) -> Double { (d?[k] as? NSNumber)?.doubleValue ?? 0 }
        let f = family.lowercased(), p = f.hasPrefix("haiku") ? 0.1 : f.hasPrefix("sonnet") ? 2.0 : f.hasPrefix("fable") ? 8.0 : 4.0, c = u["cache_creation"] as? [String: Any], short = n(c, "ephemeral_5m_input_tokens"), all = n(u, "cache_creation_input_tokens")
        return p * (n(u, "input_tokens") + 1.25 * short + 2 * max(0, all - short) + 0.1 * n(u, "cache_read_input_tokens") + 5 * n(u, "output_tokens")) / 1_000_000
    }
}

/// Reads only what was added to each chat log since last time and remembers the rest,
/// so a 200 MB log costs a few kilobytes per check instead of 200 MB.
final class TokenStore: ObservableObject {
    static let shared = TokenStore()
    struct FileState: Codable { var offset: UInt64 = 0; var hours: [Int: [String: Tok]] = [:]; var recent: [String] = [] }
    @Published private(set) var week: [String: Tok] = [:]                 // this weekly window, per account
    @Published private(set) var days: [String: [Int: Int]] = [:]          // account -> day number -> fresh tokens
    @Published private(set) var models: [String: [String: Int]] = [:]     // account -> model -> fresh tokens, last 7 days
    @Published private(set) var clockHours = [Int](repeating: 0, count: 24)
    @Published private(set) var scanning = false
    private(set) var costs: [String: [Int: Double]] = [:]                // account -> hour number -> cost, last 8 days
    private var files: [String: FileState] = [:], loaded = false, last = Date.distantPast
    private let queue = DispatchQueue(label: "blinkline.tokens", qos: .utility)
    private let cacheFile = Paths.share + "/tokens-2.json", root = Paths.home + "/.claude/projects"
    static let keep = 35 * 86400.0

    static func day(_ t: Double) -> Int { Int((t + Double(TimeZone.current.secondsFromGMT())) / 86400) }

    func update(minGap: Double = 60) {
        guard AccountStore.shared.on, !scanning, Date().timeIntervalSince(last) > minGap, ProcessInfo.processInfo.environment["BLINKLINE_NOTOKENS"] == nil else { return }
        scanning = true; last = Date()
        var starts: [String: Double] = [:]
        for a in Account.all { if let r = UsageStore.shared[a].week?.reset { starts[a.name] = r.timeIntervalSince1970 - 7 * 86400 } }
        queue.async { [self] in
            if !loaded { loaded = true; if let d = FileManager.default.contents(atPath: cacheFile), let f = try? JSONDecoder().decode([String: FileState].self, from: d) { files = f } }
            let changed = scan()
            let r = total(starts)
            if changed, let d = try? JSONEncoder().encode(files) { try? d.write(to: URL(fileURLWithPath: cacheFile), options: .atomic) }
            DispatchQueue.main.async { self.week = r.0; self.days = r.1; self.models = r.2; self.clockHours = r.3; self.costs = r.4; self.scanning = false; HelperUsage.shared.learn() }
        }
    }
    private func scan() -> Bool {
        let fm = FileManager.default, now = Date().timeIntervalSince1970, oldest = now - TokenStore.keep
        guard let e = fm.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else { return false }
        var changed = false, alive = Set<String>()
        for case let u as URL in e where u.pathExtension == "jsonl" {
            guard let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]), let m = v.contentModificationDate?.timeIntervalSince1970, m >= oldest else { continue }
            let rel = String(u.path.dropFirst(root.count + 1)), size = UInt64(v.fileSize ?? 0); alive.insert(rel)
            var f = files[rel] ?? FileState()
            if size < f.offset { f = FileState() }                 // replaced by a shorter file: start again
            guard size > f.offset else { continue }
            read(u, &f); files[rel] = f; changed = true
        }
        for k in files.keys where !alive.contains(k) { files[k] = nil; changed = true }
        let cut = Int(oldest / 3600)
        for (k, f) in files where f.hours.keys.contains(where: { $0 < cut }) { files[k]?.hours = f.hours.filter { $0.key >= cut } }
        return changed
    }
    private func read(_ u: URL, _ f: inout FileState) {
        guard let h = try? FileHandle(forReadingFrom: u) else { return }
        defer { try? h.close() }
        try? h.seek(toOffset: f.offset)
        let key = Data("\"usage\"".utf8), cut = Date().timeIntervalSince1970 - TokenStore.keep
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var rest = Data(), more = true
        while more {
            autoreleasepool {
                guard let c = try? h.read(upToCount: 2 << 20), !c.isEmpty else { more = false; return }
                rest.append(c)
                guard let nl = rest.lastIndex(of: 10) else { return }
                let whole = rest[rest.startIndex...nl]
                f.offset += UInt64(whole.count)
                for line in whole.split(separator: 10) where line.range(of: key) != nil {
                    guard let j = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let ts = j["timestamp"] as? String, let t = iso.date(from: ts)?.timeIntervalSince1970, t > cut,
                          let msg = j["message"] as? [String: Any], let u = msg["usage"] as? [String: Any] else { continue }
                    let id = "\(msg["id"] ?? "")|\(j["requestId"] ?? "")"          // one reply is logged once per block
                    if f.recent.contains(id) { continue }
                    f.recent.append(id); if f.recent.count > 60 { f.recent.removeFirst(20) }
                    func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
                    let fresh = n("input_tokens") + n("cache_creation_input_tokens") + n("output_tokens"), all = fresh + n("cache_read_input_tokens")
                    guard all > 0 else { continue }
                    f.hours[Int(t / 3600), default: [:]][TokenStore.family(msg["model"] as? String ?? ""), default: Tok()] = (f.hours[Int(t / 3600)]?[TokenStore.family(msg["model"] as? String ?? "")] ?? Tok()) + Tok(all: all, fresh: fresh, cost: Tok.weigh(TokenStore.family(msg["model"] as? String ?? ""), u))
                }
                rest = Data(rest[rest.index(after: nl)...])
            }
        }
    }
    /// "claude-opus-5-6" -> "Opus 5.6"
    static func family(_ m: String) -> String {
        var p = m.replacingOccurrences(of: "claude-", with: "").split(separator: "-").map(String.init)
        if let l = p.last, l.count >= 8, Int(l) != nil { p.removeLast() }
        guard let n = p.first, n.first?.isLetter == true else { return "Other" }
        return n.capitalized + (p.count > 1 ? " " + p.dropFirst().joined(separator: ".") : "")
    }
    private func total(_ starts: [String: Double]) -> ([String: Tok], [String: [Int: Int]], [String: [String: Int]], [Int], [String: [Int: Double]]) {
        var costs: [String: [Int: Double]] = [:]; let since = Int(Date().timeIntervalSince1970 / 3600) - 8 * 24
        let owner = ChatStore.owners(); var w: [String: Tok] = [:], d: [String: [Int: Int]] = [:], m: [String: [String: Int]] = [:], hrs = [Int](repeating: 0, count: 24)
        let recent = Date().timeIntervalSince1970 - 7 * 86400, off = Double(TimeZone.current.secondsFromGMT())
        for (rel, f) in files {
            let parts = rel.split(separator: "/").map(String.init)
            let sid = parts.firstIndex(of: "subagents").map { parts[max(0, $0 - 1)] } ?? String(parts.last!.dropLast(6))
            let a = owner[sid] ?? (Account.all.first { $0.profiles.contains("Claude") } ?? Account.first).name
            for (h, by) in f.hours {
                let t = Double(h) * 3600, sum = by.values.reduce(Tok(), +)
                if let s = starts[a], t + 1800 >= s { w[a] = (w[a] ?? Tok()) + sum }
                d[a, default: [:]][TokenStore.day(t), default: 0] += sum.fresh; if h >= since { costs[a, default: [:]][h, default: 0] += sum.cost }
                if t >= recent { for (k, v) in by { m[a, default: [:]][k, default: 0] += v.fresh }; hrs[Int((t + off) / 3600) % 24] += sum.fresh }
            }
        }
        return (w, d, m, hrs, costs)
    }
}
