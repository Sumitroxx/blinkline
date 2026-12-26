import Foundation
/// What was moved, renamed or put in the Trash, so a whole tidy-up can be taken back, also after a restart. For seven days, in a file only you can read.
struct Undo: Codable { 
    struct Move: Codable { let from: String, to: String, job: String, at: Date }
    private(set) var list: [Move] = []; static let days = 7.0, most = 500
    static func load(_ p: String, _ now: Date = Date()) -> Undo { var u = FileManager.default.contents(atPath: p).flatMap { try? JSONDecoder().decode(Undo.self, from: $0) } ?? Undo(); u.list.removeAll { now.timeIntervalSince($0.at) > days * 86400 }; return u }
    func save(_ p: String) { let t = p + ".new", m = FileManager.default; try? m.removeItem(atPath: t); guard let d = try? JSONEncoder().encode(self), m.createFile(atPath: t, contents: d, attributes: [.posixPermissions: 0o600]) else { return }; _ = rename(t, p) }
    mutating func note(_ from: URL, _ to: URL, _ job: String) { list.append(Move(from: from.path, to: to.path, job: job, at: Date())); if list.count > Undo.most { list.removeFirst() } }
    /// Within the same request only the last change. From a later request the whole job, last one first. Nothing is overwritten.
    mutating func back(_ job: String) -> (ok: Bool, say: String) {
        guard let l = list.last else { return (false, "There is nothing to undo.") }; let m = FileManager.default; var n = 0, stay: [Move] = []
        let part = l.job == job ? 1 : list.reversed().prefix { $0.job == l.job }.count
        for x in list.suffix(part).reversed() { if !m.fileExists(atPath: x.from), (try? m.moveItem(atPath: x.to, toPath: x.from)) != nil { n += 1 } else { stay.append(x) } }; list.removeLast(part)
        let bad = stay.map { "“\(($0.from as NSString).lastPathComponent)”" }.prefix(5).joined(separator: ", ")
        return (n > 0, n == 0 ? "It couldn't be put back: \(bad)" : (part == 1 ? "“\((l.from as NSString).lastPathComponent)” is back where it was." : "\(n) of \(part) files are back where they were.") + (stay.isEmpty ? "" : " Not \(bad)."))
    }
}
