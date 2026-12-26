// Note: what the helper says, cut down to what fits. It is shown in one place only, the notch.
import Foundation

enum Note {
    /// Five lines at most, facts first: a long afterthought is left out.
    static func trim(_ t: String) -> String { t.split(separator: "\n", omittingEmptySubsequences: true).prefix(5).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -•*")) }.enumerated().filter { $0.offset < 2 || $0.element.split(separator: " ").count < 10 }.map(\.element).joined(separator: "\n") }
    /// The first line, and the facts under it.
    static func parts(_ t: String) -> (line: String, facts: String) {
        let l = t.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }; return (l.first ?? "", trim(l.dropFirst().joined(separator: "\n")))
    }
    /// One small picture in front of the first line. It isn't part of the text, so it is never spoken, copied or sent.
    static func face(_ line: String, _ facts: String = "", asks: Bool = false, works: Bool = false) -> String {
        let l = line.lowercased(), t = l + "\n" + facts.lowercased(); if let c = line.unicodeScalars.first, c.properties.isEmojiPresentation { return "" }
        func hit(_ p: String, _ s: String) -> Bool { (s as NSString).range(of: "\\b(\(p))", options: .regularExpression).location != NSNotFound }
        func first(_ r: [(String, String)], _ s: String) -> String? { r.first { hit($0.0, s) }?.1 }
        if asks { return first([("pay|buy|cost|order", "💳"), ("delete|trash|erase|undoable|replace", "🗑️"), ("send|post|publish|reply|mail", "✉️"), ("run|install|program|command", "⚙️"), ("allow|permission|agree", "🔐")], l) ?? "🤔" }
        if works { return first([("click|press|choos", "👆"), ("typ|writ|answering", "✍️"), ("open|start", "🚀"), ("search|find|web", "🔎"), ("read|look|check|page", "👀"), ("scroll", "📜"), ("wait", "⏳"), ("mov|copy|renam|file|drag", "📂"), ("still|carrying|trying", "💪")], l) ?? "💭" }
        if hit("(can.t|couldn.t|cannot|didn.t|failed|not possible|stopped here|went wrong|no answer)\\b", l) { return "⚠️" }; if hit("needs? your|needs you", l) { return "👋" }
        return first([("rain(?! chance)|drizzle|showers", "🌧️"), ("snow", "❄️"), ("thunder", "⛈️"), ("sunny|clear sky|°c|°f", "🌤️"), ("train", "🚆"), ("flight", "✈️"), ("timer|alarm|break", "⏱️"), ("meeting|calendar", "📅"), ("playing|song|music|muted|volume", "🎵"), ("mail|message|sent\\b", "✉️"), ("got it|learned|remember", "🧠"), ("voice", "🔊")], t) ?? (hit("(done|typed|opened|clicked|closed|saved|moved|scheduled|added|deleted|finished|copied|uploaded|on it|all set)\\b", l) || l.contains("कर दिया") ? "✅" : l.hasSuffix("?") ? "🤔" : "💡")
    }
    /// How long it stays: long enough to read, then it goes away by itself.
    static func stay(_ t: String) -> Double { min(11, max(2.4, 1.6 + Double(t.count) / 14)) }
}
