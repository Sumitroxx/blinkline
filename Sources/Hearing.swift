// Hearing: what is made of the words that the recognizers deliver. Only text, no microphone: the self test checks all of it.
import Foundation

enum Hearing {
    static func words(_ t: String) -> [String] { t.lowercased().replacingOccurrences(of: "’", with: "'").components(separatedBy: CharacterSet.alphanumerics.union(.nonBaseCharacters).union(CharacterSet(charactersIn: "'")).inverted).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }.filter { !$0.isEmpty } }
    /// How many words are wrong, missing or too many, counted against what was really said.
    static func errors(_ said: String, _ heard: String) -> Int {
        let a = words(said), b = words(heard); if a.isEmpty { return b.count }; var row = Array(0...b.count)
        for i in a.indices { var left = row[0]; row[0] = i + 1; for j in b.indices { let up = row[j + 1]; row[j + 1] = min(up + 1, row[j] + 1, left + (a[i] == b[j] ? 0 : 1)); left = up } }
        return row[b.count]
    }
    /// 0: one is the beginning of the other. 1: they have nothing in common. Counted in letters.
    static func apart(_ old: String, _ new: String) -> Double {
        let a = Array(old), b = Array(new); guard !a.isEmpty, !b.isEmpty else { return 1 }; var row = Array(0...b.count), least = b.count
        for i in a.indices { var left = row[0]; row[0] = i + 1; for j in b.indices { let up = row[j + 1]; row[j + 1] = min(up + 1, row[j] + 1, left + (a[i] == b[j] ? 0 : 1)); left = up }; least = min(least, row[b.count]) }
        return Double(min(least, row.min() ?? least)) / Double(min(a.count, b.count))
    }
    static func same(_ a: String, _ b: String) -> Bool { words(a) == words(b) }

    /// One sentence while it is being recognized. After a pause Apple's recognizer may start its text over, and then the first half would be lost.
    struct Sentence {
        private(set) var kept = "", piece = ""
        private var doubt = ""                                // what stood there before a pause, while it isn't clear yet whether the new words replace it
        var text: String { kept.isEmpty ? piece : piece.isEmpty ? kept : kept + " " + piece }
        /// pause: seconds since the words last changed.
        mutating func hear(_ t: String, pause: Double) {
            let n = Hearing.words(t), new = n.joined(); guard !n.isEmpty else { return }
            // The complete sentence came after all, so nothing has to be added in front.
            let k = Hearing.words(kept); if !k.isEmpty, n.count >= k.count, zip(k, n).filter({ $0 == $1 }).count * 3 >= k.count * 2 { kept = ""; piece = t; doubt = ""; return }
            // A correction sounds like the old words, so most letters stay. A new start sounds different, or has far fewer words. One short word says little, so the next ones may still decide.
            if pause > 0.35 { doubt = piece }; let o = Hearing.words(doubt), old = o.joined()
            if !o.isEmpty {
                if n.count * 2 <= o.count && new.count * 5 < old.count * 3 || Hearing.apart(old, new) > 0.6 { kept = kept.isEmpty ? doubt : kept + " " + doubt; doubt = "" } else if new.count >= old.count { doubt = "" }
            }
            piece = t
        }
    }

    /// Names to listen for. Every one of them pulls other words towards it, so ordinary words and long lists do harm.
    static func hints(learned: [String], screen: [String], apps: [String], few: Bool) -> [String] {
        let fixed = ["Blinky", "WhatsApp", "YouTube", "Gmail"]; var seen = Set<String>(), l: [String] = []
        func add(_ s: [String], _ most: Int) { var n = 0; for x in s where n < most { let t = x.trimmingCharacters(in: .whitespacesAndNewlines), k = t.lowercased(); guard t.count > 2, t.count < 40, t.split(separator: " ").count < 4, !common.contains(k), seen.insert(k).inserted else { continue }; l.append(t); n += 1 } }
        add(learned, 40); add(fixed, 4); if !few { add(screen, 25); add(apps, 15) }; return l
    }
    /// Names of apps and buttons that are everyday words. The recognizer knows them anyway.
    private static let common: Set<String> = ["home", "notes", "mail", "music", "photos", "maps", "calendar", "messages", "reminders", "contacts", "books", "news", "stocks", "clock", "weather", "preview", "terminal", "finder", "settings", "system settings", "files", "search", "back", "next", "open", "close", "edit", "view", "file", "window", "help", "share", "save", "send", "reply", "forward", "delete", "new", "more", "menu", "inbox", "today", "yesterday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "phone", "tips", "podcasts", "shortcuts", "freeform", "journal", "passwords", "pages", "numbers", "keynote", "cancel", "done", "start", "stop", "play", "pause", "all", "chat", "chats", "code", "download", "downloads", "upload", "video", "videos", "image", "images", "text", "title", "comment", "comments", "insert", "format", "tools", "history", "bookmarks", "profile", "account"]

    // MARK: the voice check

    static let lines = ["Open Safari and search for cheap flights to Goa", "Scroll down and click the second link", "Write a message saying I will be a little late", "Turn the volume down and pause the music", "Make the title bold and move to the next slide"]
    /// One way to listen: the language, the newer recognizer or the older one, and whether names on the screen are listened for.
    struct Way: Hashable { var tongue: String, new: Bool, hints: Bool }
    /// The way with the fewest mistakes. The one in use stays unless another is clearly better, so chance changes nothing.
    static func best(_ l: [Way: Int], now: Way, of all: Int) -> Way {
        guard let b = l.min(by: { $0.value != $1.value ? $0.value < $1.value : "\($0.key)" < "\($1.key)" }) else { return now }; guard let n = l[now] else { return b.key }
        return n - b.value >= max(2, all / 25) ? b.key : now
    }
}
