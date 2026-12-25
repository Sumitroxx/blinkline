// Note: what the helper says, cut down to what fits. It is shown in one place only, the notch.
import Foundation

enum Note {
    /// Five lines at most, facts first: a long afterthought is left out.
    static func trim(_ t: String) -> String { t.split(separator: "\n", omittingEmptySubsequences: true).prefix(5).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -•*")) }.enumerated().filter { $0.offset < 2 || $0.element.split(separator: " ").count < 10 }.map(\.element).joined(separator: "\n") }
    /// The first line, and the facts under it.
    static func parts(_ t: String) -> (line: String, facts: String) {
        let l = t.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }; return (l.first ?? "", trim(l.dropFirst().joined(separator: "\n")))
    }
    /// How long it stays: long enough to read, then it goes away by itself.
    static func stay(_ t: String) -> Double { min(11, max(2.4, 1.6 + Double(t.count) / 14)) }
}
