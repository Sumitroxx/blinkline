// HelperUsage: what the voice helper itself uses, counted apart from the rest of your Claude work.
import AppKit
import SwiftUI

final class HelperUsage: ObservableObject {
    static let shared = HelperUsage()
    struct Day: Codable, Equatable { var tasks = 0, instant = 0, fresh = 0, cached = 0; var costs: [Int: Double]? = nil; static func + (a: Day, b: Day) -> Day { Day(tasks: a.tasks + b.tasks, instant: a.instant + b.instant, fresh: a.fresh + b.fresh, cached: a.cached + b.cached) } }
    @Published private(set) var days: [String: Day] = [:]
    /// The weekly limit as Claude reported it with the helper's last answer. Gets old while the helper rests.
    @Published private var said: (pct: Double, start: Double)? = nil
    var limit: (pct: Double, start: Double)? {
        // The Usage page's own number comes first, so both pages always say the same.
        if let a = account, let w = UsageStore.shared[Account.named(a)].week, let r = w.reset, !w.lapsed { return (w.pct, r.timeIntervalSince1970 - 7 * 86400) }
        if let s = said, s.start + 7 * 86400 > Date().timeIntervalSince1970 { return s }; return nil
    }
    /// Which of your accounts that is.
    private(set) var account: String?
    /// List price of one percent of a weekly limit. Learned from your own percentages, see learn().
    private var percent: Double { max(1, Prefs.d.object(forKey: "helperPercent") as? Double ?? 9) }
    /// The helper's own part of this week's limit, in percent. Nil until Claude has reported the week.
    var share: Double? {
        guard let l = limit else { return nil }; let from = Int(l.start / 3600)
        return days.values.compactMap(\.costs).reduce(0) { $0 + $1.filter { $0.key >= from }.values.reduce(0, +) } / percent
    }
    func limits(_ info: [String: Any]) {
        guard !Helper.testing, let w = (info["unifiedWindows"] as? [String: Any])?["seven_day"] as? [String: Any], let p = (w["utilization"] as? NSNumber)?.doubleValue, let r = (w["resetsAt"] as? NSNumber)?.doubleValue else { return }
        said = (p * 100, r - 7 * 86400); Prefs.d.set([p * 100, r - 7 * 86400], forKey: "helperWeek")
    }
    /// In hours when nearly everything you use runs on this Mac, the cost here and the rise of your percentage belong together. The highest such values are the true ones: use elsewhere only makes them look smaller.
    func learn() {
        guard !Helper.testing else { return }; var found: [Double] = []
        for (a, h) in UsageStore.shared.history {
            guard let cost = TokenStore.shared.costs[a] else { continue }; var at: [Int: Double] = [:]; for x in h where x.week >= 0 { at[Int(x.t / 3600)] = x.week }; let l = at.keys.sorted()
            for i in l.indices { for k in l.indices where k > i && l[k] - l[i] <= 8 { let up = at[l[k]]! - at[l[i]]!; if up >= 5 { found.append(cost.filter { $0.key > l[i] && $0.key <= l[k] }.values.reduce(0, +) / up); break } } }
        }
        let top = found.sorted().suffix(5); guard top.count >= 3 else { return }; let v = Array(top)[top.count / 2]
        let old = Prefs.d.object(forKey: "helperPercent") as? Double; if v > (old ?? 3) * 0.6 { Prefs.d.set(old.map { max($0 * 0.98, v) } ?? v, forKey: "helperPercent"); objectWillChange.send() }          // follows slowly downwards, so one quiet day doesn't upset it
    }
    private let file = Paths.share + "/helper-usage.json"; private var save: DispatchWorkItem?
    private static let name: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f }()
    init() { if let d = FileManager.default.contents(atPath: file), let l = try? JSONDecoder().decode([String: Day].self, from: d) { days = l }
        if let w = Prefs.d.array(forKey: "helperWeek") as? [Double], w.count == 2, w[1] + 7 * 86400 > Date().timeIntervalSince1970 { said = (w[0], w[1]) }
        // The claude command uses the usual folder, see UsageStore.places. No sign-in file is opened to find out whose that is.
        account = UsageStore.places(Account.all.map(\.name), UsageStore.profiles) { Paths.exists(Paths.home + "/" + $0) }.first { $0.value.isEmpty }?.key
    }
    private func change(_ f: (inout Day) -> Void) {
        guard !Helper.testing, Helper.fake == nil else { return }; var d = days[HelperUsage.name.string(from: Date())] ?? Day(); f(&d); days[HelperUsage.name.string(from: Date())] = d
        save?.cancel(); let w = DispatchWorkItem { [weak self] in guard let self else { return }; let keep = Dictionary(uniqueKeysWithValues: self.days.sorted { $0.key > $1.key }.prefix(90).map { ($0.key, $0.value) }); if let j = try? JSONEncoder().encode(keep) { try? j.write(to: URL(fileURLWithPath: self.file), options: .atomic); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: self.file) } }
        save = w; DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
    }
    func task(instant: Bool) { change { $0.tasks += 1; if instant { $0.instant += 1 } } }
    /// From Claude's own count at the end of each request, also for guesses that were thrown away and for speed tests.
    func add(_ u: [String: Any], cost: Double) { func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }; let f = n("input_tokens") + n("cache_creation_input_tokens") + n("output_tokens"), c = n("cache_read_input_tokens"); if f + c > 0 { let h = Int(Date().timeIntervalSince1970 / 3600); change { $0.fresh += f; $0.cached += c; $0.costs = ($0.costs ?? [:]).merging([h: max(0, cost)]) { $0 + $1 } } } }
    var today: Day { days[HelperUsage.name.string(from: Date())] ?? Day() }
    var week: Day { (0..<7).compactMap { days[HelperUsage.name.string(from: Date().addingTimeInterval(-86400 * Double($0)))] }.reduce(Day(), +) }
}

struct HelperUsageCard: View {
    @ObservedObject private var u = HelperUsage.shared
    @ObservedObject private var all = UsageStore.shared
    var body: some View {
        let d = u.today, w = u.week
        HStack(spacing: 0) {
            part("Today", "\(shortCount(d.fresh)) new tokens", "\(d.tasks) \(d.tasks == 1 ? "task" : "tasks"), \(d.instant) without Claude")
            Rectangle().fill(.primary.opacity(0.1)).frame(width: 1, height: 40).padding(.horizontal, 14)
            if let s = u.share, let l = u.limit { part("This week", (s < 0.1 ? "Under 0.1%" : "About " + HelperUsage.short(s)) + " of your limit", "All use on \(u.account ?? "this account"): \(Int(l.pct.rounded()))%") }
            else { part("Last 7 days", "\(shortCount(w.fresh)) new tokens", "\(w.tasks) tasks") }
        }.padding(.horizontal, 14).padding(.vertical, 10).card(18).help("Blinky's own use, apart from your other Claude work. The share is worked out from Claude's own cost reports, so it is close but not exact.")
    }
    private func part(_ t: String, _ big: String, _ small: String) -> some View { VStack(alignment: .leading, spacing: 2) { Text(t).quiet(11.5); Text(big).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8); Text(small).quiet(11).lineLimit(1) }.frame(maxWidth: .infinity, alignment: .leading) }
}
extension HelperUsage { static func short(_ p: Double) -> String { p < 0.1 ? "under 0.1%" : p < 10 ? String(format: "%.1f%%", p) : "\(Int(p.rounded()))%" } }
