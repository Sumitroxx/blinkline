// Flow: plays whole conversations with a pretend Claude that answers from a script, to test timing: interrupting, repeating, "yes",
// "next" while it is busy, a connection that dies halfway. Nothing on the Mac is touched, nothing is sent and nothing costs anything.
import Foundation

enum Flow {
    static func run() -> Never {
        setbuf(stdout, nil); let e = ProcessInfo.processInfo.environment; guard let f = e["BLINKLINE_FLOW"], let d = FileManager.default.contents(atPath: f), let l = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { print("no scenes"); exit(1) }
        let H = Helper.shared, a = CommandLine.arguments, only = Set(a.compactMap(Int.init)); H.speaks = false; H.wire(); Line.start(); var acts: [String] = [], said: [String] = [], right = 0, all = 0
        func one(_ i: Int) {
            guard i < l.count else { print("== \(right) of \(all) right"); exit(right == all ? 0 : 1) }; if !only.isEmpty, !only.contains(i) { one(i + 1); return }
            let s = l[i], name = s["name"] as? String ?? "\(i)", most = (s["most"] as? NSNumber)?.doubleValue ?? 14; all += 1; acts = []; said = []; setenv("BLINKLINE_SCENE", "\(i)", 1); try? FileManager.default.removeItem(atPath: f + ".used\(i)")
            H.rehearseLive(false); H.stop(); H.forget(); H.clearTrail(); Learn.shared.forgetAll(); for k in s["knows"] as? [[String: String]] ?? [] { _ = Learn.shared.add(k["kind"] ?? "meaning", k["said"] ?? "", k["means"] ?? "", heard: [k["said"] ?? ""]) }
            Helper.fake = s["screen"] as? String ?? "App in front: Notes\nWindow: \"Notes\" (w1)\n[3] button \"Share\" @90,4\n[4] text box \"Note\" @60,50"; Helper.fakeLive = true; Helper.dryTime = (s["step"] as? NSNumber)?.doubleValue ?? 0.2
            let asks = s["asks"] as? [Int] ?? []; Helper.dryGuard = { n, a in n == "click" && asks.contains((a["n"] as? NSNumber)?.intValue ?? -1) ? .ask("Send this?\n“Hello”", (s["kind"] as? String).map { ["pay": .pay, "lose": .lose, "run": .run][$0] ?? .send } ?? .send) : .fine }
            Helper.dry = { n, a in acts.append(n + " " + a.sorted { $0.key < $1.key }.map { "\($0.value)" }.joined(separator: ",").prefix(80)); return "Done." }
            H.rehearseLive(true); let t0 = Date(); var last = ""; for x in s["events"] as? [[String: Any]] ?? [] {
                let at = (x["at"] as? NSNumber)?.doubleValue ?? 0; after(at) {
                    if let w = x["say"] as? String { print(String(format: "      %.2f  you: %@", Date().timeIntervalSince(t0), w)); H.hearWords(w, pace: (x["pace"] as? NSNumber)?.doubleValue ?? 0.2) }
                    if let y = x["reply"] as? Bool { H.reply(y) }; if x["press"] as? String == "stop" { H.stop() } } }
            let lastAt = (s["events"] as? [[String: Any]] ?? []).compactMap { ($0["at"] as? NSNumber)?.doubleValue }.max() ?? 0
            func judge() {
                let asked = ((try? String(contentsOfFile: f + ".asked", encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [Any] }.filter { ($0.first as? Int) == i }.compactMap { $0.last as? String }
                var bad: [String] = []; let A = acts.joined(separator: "\n").lowercased(), S = said.joined(separator: "\n").lowercased(), Q = asked.joined(separator: "\n----\n").lowercased()
                var from = A.startIndex; for w in s["did"] as? [String] ?? [] { if let r = A.range(of: w.lowercased(), range: from..<A.endIndex) { from = r.upperBound } else { bad.append("didn't do “\(w)”") } }
                for w in s["never"] as? [String] ?? [] where A.contains(w.lowercased()) { bad.append("did “\(w)”") }; if let n = s["times"] as? [String: Int] { for (w, k) in n where acts.filter({ $0.lowercased().contains(w.lowercased()) }).count != k { bad.append("did “\(w)” \(acts.filter { $0.lowercased().contains(w.lowercased()) }.count) times, not \(k)") } }
                for w in s["says"] as? [String] ?? [] where !S.contains(w.lowercased()) { bad.append("didn't say “\(w)”") }; for w in s["asked"] as? [String] ?? [] where !Q.contains(w.lowercased()) { bad.append("Claude wasn't told “\(w)”") }; for w in s["unasked"] as? [String] ?? [] where Q.contains(w.lowercased()) { bad.append("Claude was told “\(w)”") }
                if let n = s["requests"] as? Int, asked.count != n { bad.append("\(asked.count) requests, not \(n)") }; if let w = s["ends"] as? String, "\(H.state)" != w { bad.append("ended \(H.state), not \(w)") }; if s["idle"] as? Bool != false, H.busy { bad.append("still \(H.state)") }
                if bad.isEmpty { right += 1 }; print((bad.isEmpty ? "ok    " : "WRONG ") + "\(i) \(name)" + (bad.isEmpty ? "" : ": " + bad.joined(separator: "; ")), "| did:", acts.joined(separator: " · "), "| said:", said.joined(separator: " · ")); if !bad.isEmpty { for q in asked { print("        asked:", q.replacingOccurrences(of: "\n", with: " ").prefix(260)) } }; one(i + 1)
            }
            func wait() { after(0.03) {
                let k = "\(H.state) \(H.line)"; if k != last { last = k; if Helper.telling { print(String(format: "      %.2f  %@", Date().timeIntervalSince(t0), k)) }; if [.done, .failed, .asking].contains(H.state), said.last != H.line { said.append(H.line) } }
                let t = Date().timeIntervalSince(t0); if t > most || t > lastAt + ((s["rest"] as? NSNumber)?.doubleValue ?? 6) && !H.busy { judge() } else { wait() } } }
            wait()
        }
        try? FileManager.default.removeItem(atPath: f + ".asked"); after(0.4) { one(0) }; RunLoop.main.run(); exit(0)
    }
}
