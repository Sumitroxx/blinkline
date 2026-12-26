// Aim: finds the one thing on the screen that you mean, without asking Claude. Only when there is no doubt.
// As soon as two things could be meant it says nothing, and Claude decides.
import Foundation
import CoreGraphics

enum Aim {
    struct Item: Equatable { let n: Int, name: String, role: String, frame: CGRect }
    /// The words of the name that was asked for, and what kind of thing it should be ("" when that wasn't said).
    /// joined: all of them in one piece, because "in fra" can be Backend. exact: only a name that is exactly this will do.
    struct Goal: Equatable { var words: [String], kind: String, joined = "", exact = false }

    // MARK: what was asked

    private static let verb = "(?:click|press|tap|hit|select|choose|pick|open up|open|go to|go into|go in|go inside|get into|enter|show me|show|view|watch|check out|check|switch to|take me to|bring me to|jump to|move to|visit)(?: on| onto| into| in)?"
    private static let karo = "(?:kholo|khol do|khol de|khol|open karo|open kar do|open kar|pe click karo|par click karo|click karo|click kar do|dabao|daba do|daba|chalao|chala do|dikhao|dikha do|dikha|pe jao|par jao|me jao|mein jao|select karo|select kar do)"
    /// Words that mean there is more to it than one name. Then only a thing called exactly that counts, such as "Play all" or "Terms and conditions".
    private static let more: Set<String> = ["and", "then", "but", "not", "dont", "don", "without", "except", "if", "when", "after", "before", "also", "or", "instead", "aur", "phir", "lekin", "mat", "nahi", "agar", "first", "second", "third", "fourth", "fifth", "last", "latest", "newest", "other", "another", "pehla", "pehle", "dusra", "dusre", "teesra", "tisra", "akhri", "left", "right", "top", "bottom", "above", "below", "middle", "daayen", "baayen", "upar", "neeche", "red", "blue", "green", "yellow", "orange", "black", "white", "small", "big", "little", "chhota", "chota", "bada", "all", "every", "everything"]
    /// Words that point at something without naming it.
    private static let points: Set<String> = ["it", "this", "that", "these", "those", "one", "ones", "here", "there", "him", "her", "them", "same", "something", "anything", "thing", "yeh", "ye", "woh", "wo", "isko", "usko", "isse", "usse"]
    private static let small: Set<String> = ["the", "a", "an", "my", "your", "our", "his", "of", "in", "on", "to", "for", "with", "from", "at", "please", "wala", "wali", "wale", "ka", "ki", "ke", "ko", "called", "named", "again", "up", "is", "s"]
    private static let kinds = ["button": "button", "buttons": "button", "link": "link", "tab": "tab", "icon": "button", "option": "option", "menu": "menu", "chat": "row", "chats": "row", "message": "row", "conversation": "row", "thread": "row", "dm": "row", "email": "row", "mail": "row", "video": "link", "reel": "link", "post": "link", "story": "link", "song": "link", "playlist": "link", "article": "link", "page": "link", "section": "link", "folder": "row", "file": "row", "channel": "row", "profile": "link", "project": "row", "field": "field", "box": "field", "bar": "field", "checkbox": "check", "switch": "check", "toggle": "check", "one": "", "wala": "", "wali": "", "wale": ""]
    private static let digits = ["zero": "0", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10"]
    static func words(_ s: String) -> [String] {
        lock.lock(); if let k = split[s] { lock.unlock(); return k }; lock.unlock(); let k = cut(s); lock.lock(); if split.count > 6000 { split = [:] }; split[s] = k; lock.unlock(); return k
    }
    private static func cut(_ s: String) -> [String] {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "'s\\b", with: "s", options: .regularExpression).replacingOccurrences(of: "'", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.map { digits[$0] ?? $0 }
    }
    private static func full(_ p: String, _ s: String) -> String? {
        guard let r = try? NSRegularExpression(pattern: "^(?:\(p))$", options: .caseInsensitive), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let x = Range(m.range(at: 1), in: s) else { return nil }; return String(s[x])
    }
    /// "Open my Backend chat" → backend, a row. Nil when this isn't simply one thing by its name. The first goal is what was said in full.
    static func goals(_ said: String) -> [Goal] {
        let s = Reflex.tidy(said); guard s.count < 80, let name = full(verb + " (.+)", s) ?? full("(.+?) " + karo, s) else { return [] }
        let w = words(name), say = w.filter { !["the", "a", "an", "my", "your", "our"].contains($0) }; guard !say.isEmpty, say.count <= 9 else { return [] }
        func goal(_ l: [String], _ kind: String) -> Goal? {
            let k = l.filter { !small.contains($0) }, use = k.isEmpty ? l : k; guard !use.isEmpty, !use.contains(where: points.contains) else { return nil }
            return Goal(words: use, kind: kind, joined: l.joined(), exact: l.contains(where: more.contains))
        }
        var o = [goal(say, "")].compactMap { $0 }; if say.count > 1, let k = kinds[say.last!], let g = goal(Array(say.dropLast()), k) { o.append(g) }
        if say.count > 2, let k = kinds[say[0]], ["with", "from", "of", "called", "named", "about", "by"].contains(say[1]), let g = goal(Array(say.dropFirst(2)), k) { o.append(g) }; return o          // "the chat with Marco"
    }

    // MARK: how much two words are alike

    /// How a word sounds, roughly: "clawed" and "Claude", "atlus" and "Atlas" are the same.
    private static var sounds: [String: String] = [:], split: [String: [String]] = [:]; private static let lock = NSLock()
    static func sound(_ w: String) -> String {
        lock.lock(); if let k = sounds[w] { lock.unlock(); return k }; lock.unlock(); let k = heard(w); lock.lock(); if sounds.count > 6000 { sounds = [:] }; sounds[w] = k; lock.unlock(); return k
    }
    private static func heard(_ w: String) -> String {
        var s = w.replacingOccurrences(of: "([aeiou])w", with: "$1", options: .regularExpression); for (a, b) in [("ph", "f"), ("ck", "k"), ("sch", "sk"), ("tion", "sn"), ("sh", "$"), ("ch", "$"), ("th", "t"), ("dh", "d"), ("bh", "b"), ("gh", "g"), ("kh", "k"), ("wh", "v"), ("x", "ks"), ("q", "k"), ("z", "s"), ("w", "v"), ("ce", "se"), ("ci", "si"), ("cy", "si"), ("c", "k")] { s = s.replacingOccurrences(of: a, with: b) }
        var o = ""; for (i, c) in s.enumerated() { let v = "aeiouyh".contains(c); if v { if i == 0 { o.append("a") }; continue }; if o.last != c { o.append(c) } }; return o
    }
    static func like(_ a: String, _ b: String) -> Double {
        if a == b { return 1 }; if a.count > 3, a + "s" == b || b + "s" == a || a + "es" == b || b + "es" == a { return 0.96 }
        if a.count > 3, b.hasPrefix(a) { return b.dropFirst(a.count).allSatisfy(\.isNumber) ? 0.97 : 0.9 }
        guard a.count > 2, b.count > 2, a.rangeOfCharacter(from: .decimalDigits) == nil, b.rangeOfCharacter(from: .decimalDigits) == nil else { return 0 }
        guard abs(a.count - b.count) < 4 else { return 0 }; let l = max(a.count, b.count), x = sound(a), y = sound(b); guard x == y || x.first == y.first else { return 0 }; let d = Apps.far(a, b); if x == y, x.count > 1 || d == 1 && l > 3 { return 0.88 }
        if b.count > 4, a.hasPrefix(b) { return 0.82 }; return l > 4 && d == 1 || l > 7 && d == 2 ? 0.82 : 0                  // spelled nearly the same, but it sounds different: only good enough next to a word that fits
    }
    /// The part of a name that says what it is: "Riya, see you at 5" → Riya.
    static func head(_ name: String) -> String {
        let i = name.firstIndex { ",:|·•\n(–—".contains($0) } ?? name.endIndex, h = String(name[..<i]).trimmingCharacters(in: .whitespaces); return h.isEmpty ? name : h
    }
    /// How well a name fits, from 0 to 1. Every word that was said has to be in it.
    static func score(_ g: Goal, _ name: String) -> Double? {
        let w = g.words, all = Array(words(name).prefix(18)), top = words(head(name)); guard !all.isEmpty, !w.isEmpty else { return nil }
        if g.joined == top.joined() || g.joined == all.joined() || w.joined() == top.joined() { return 1 }; if g.exact { return nil }                       // also when it was split differently: "what's app", "in fra"
        var used = Set<Int>(), sum = 0.0, sure = 0, front = false
        for (k, x) in w.enumerated() {
            var best = 0.0, at = -1
            for (i, y) in all.enumerated() where !used.contains(i) { let v = like(x, y); if v > best { best = v; at = i } }
            if best < 0.8 { for i in all.indices.dropLast() where all[i] + all[i + 1] == x { best = 0.95; at = i; used.insert(i + 1) }; if best < 0.8, k + 1 < w.count, let i = all.firstIndex(of: x + w[k + 1]) { best = 0.95; at = i } }          // one word on the screen, two in your mouth, or the other way round
            if best < 0.8, k > 0, let i = all.firstIndex(of: w[k - 1] + x) { sum += 0.95; sure += 1; if i < top.count { front = true }; continue }
            guard best >= 0.8 else { return nil }; if best > 0.85 { sure += 1 }; used.insert(at); if at < top.count { front = true }; sum += at < max(3, top.count) ? best : best * 0.72          // words far behind the name count less
        }
        guard sure > 0 else { return nil }; return (front ? 1 : 0.7) * (0.7 * sum / Double(w.count) + 0.3 * min(1, Double(w.count) / Double(max(1, min(6, top.count)))))          // only in the preview, such as "Design Team, Neha: ok": Claude decides
    }

    // MARK: choosing

    private static func fits(_ role: String, _ kind: String) -> Bool {
        switch kind {
        case "button": return ["button", "menu button", "link", "option", "tab"].contains(role)
        case "link", "row", "option": return !role.hasPrefix("text")
        case "tab": return ["tab", "option", "button", "link", "row"].contains(role)
        case "menu": return role.contains("menu") || role == "button"
        case "field": return role.hasPrefix("text")
        case "check": return ["checkbox", "switch", "option", "button"].contains(role)
        default: return true
        }
    }
    /// A link and the button inside it, or a row and its text, are one thing.
    private static func one(_ a: Item, _ b: Item) -> Bool {
        let i = a.frame.intersection(b.frame); guard !i.isNull else { return false }; let s = min(a.frame.width * a.frame.height, b.frame.width * b.frame.height); return s > 0 && i.width * i.height > s * 0.7
    }
    /// The number of the one thing that is clearly meant. exact: only a name that fits completely will do, because not everything on the screen is known.
    static func pick(_ g: Goal, _ items: [Item], exact: Bool = false) -> Int? {
        let l = items.compactMap { i -> (i: Item, s: Double)? in guard i.role != "dock item", !i.name.isEmpty, fits(i.role, g.kind), let s = score(g, i.name) else { return nil }; return (i, s) }.sorted { $0.s != $1.s ? $0.s > $1.s : $0.i.n < $1.i.n }
        guard let a = l.first else { return nil }; let rest = l.dropFirst().filter { !one($0.i, a.i) }
        if let b = rest.first, a.s - b.s < 0.12 { return nil }                                          // two could be meant
        guard a.s >= 0.995 || !exact && a.s >= 0.74 && (g.words.count > 1 || words(head(a.i.name)).count <= (g.words[0].count > 4 ? 3 : 2)) else { return nil }
        return a.i.n
    }
    /// The sentence is the name itself: "load the report", "play all", "Atlas Ads Dashboard". One word alone may be just talk.
    static func named(_ said: String, _ items: [Item]) -> Int? {
        let w = words(Reflex.tidy(said)); guard w.count > 1, w.count < 10 else { return nil }; let l = items.filter { !$0.role.hasPrefix("text") && $0.role != "dock item" && { $0 == w || $0.filter { $0 != "the" } == w.filter { $0 != "the" } }(words($0.name)) }
        guard let a = l.first, l.allSatisfy({ one($0, a) }) else { return nil }; return a.n
    }
    /// Could anything on the screen be meant at all?
    static func maybe(_ said: String, _ items: [Item]) -> Bool { goals(said).contains { g in items.contains { $0.role != "dock item" && !$0.name.isEmpty && score(g, $0.name) != nil } } }
    static func pick(_ said: String, _ items: [Item], exact: Bool = false) -> Int? { for g in goals(said) { if let n = pick(g, items, exact: exact) { return n } }; return nil }
    /// Apps whose names are ordinary words. "Open notes" next to a button called Notes means the button.
    private static let everyday: Set<String> = ["notes", "home", "messages", "mail", "calendar", "photos", "music", "contacts", "reminders", "maps", "news", "books", "clock", "weather", "preview", "files", "settings", "shortcuts", "podcasts", "stocks", "tips", "phone", "games", "journal", "passwords", "launchpad", "terminal", "console", "automator", "tv"]
    /// Is something on the screen called exactly that, while the name could also be an app?
    static func sure(_ said: String, _ items: [Item]) -> Int? {
        for g in goals(said) where g.words.count == 1 && everyday.contains(g.words[0]) { let l = items.filter { !$0.role.hasPrefix("text") && $0.role != "dock item" && words(head($0.name)) == g.words }; if let a = l.first { return l.allSatisfy { one($0, a) } ? a.n : nil } }; return nil
    }

    // MARK: single words that are nearly always a button

    private static let buttons: [(String, [String])] = [
        ("next|aage|agla", ["next", "nextvideo", "nextstory", "nextslide", "nextpage", "nextreel", "nextphoto", "nextpost"]), ("previous|pichla", ["previous", "previousvideo", "previousstory", "previousslide", "previouspage", "previousreel", "previousphoto"]),
        ("skip|skip (?:the |this )?(?:ad|ads|intro)|ad skip karo", ["skip", "skipad", "skipads", "skipintro"]), ("continue", ["continue"]), ("cancel", ["cancel"]), ("ok|okay", ["ok", "okay"]), ("done", ["done"]), ("retry|try again", ["retry", "tryagain"]),
        ("show more|see more|read more|load more|more", ["showmore", "seemore", "readmore", "loadmore", "more"]), ("like(?: (?:it|this|that))?(?: (?:video|reel|post|photo|song|one))?", ["like", "likethisvideo", "ilikethis"]), ("follow(?: (?:him|her|them|this|it))?", ["follow"]), ("close(?: (?:it|this|that))?|close (?:the |this |that )?(?:pop ?up|dialog|box|panel)|band karo|band kar do|isko band karo|बंद करो", ["close", "dismiss", "closedialog"]),
        ("full ?screen", ["fullscreen", "enterfullscreen"]), ("mute(?: (?:it|this|the video))?", ["mute"]), ("unmute(?: (?:it|this|the video))?", ["unmute"]), ("play(?: (?:it|this|the video))?|chalao", ["play"]), ("pause(?: (?:it|this|the video))?|ruko", ["pause"]), ("back|go back|peeche", ["back", "goback"]), ("save(?: (?:it|this))?", ["save"]), ("share(?: (?:it|this))?", ["share"]), ("refresh|reload", ["refresh", "reload"])]
    /// Is it one of those words? Then the screen has to be known before anything else is done with it.
    static func single(_ said: String) -> Bool { let s = Reflex.tidy(said), p = s.isEmpty ? said.lowercased().trimmingCharacters(in: CharacterSet.letters.inverted) : s; return buttons.contains { full("(" + $0.0 + ")", p) != nil } }
    /// "Close it" while a menu is open.
    static func shut(_ said: String) -> Bool { full("((?:close|hide|dismiss|remove)(?: (?:it|this|that|the|this menu|the menu|that menu|menu))?|(?:isko |menu |ye |yeh )?(?:band|bandh) (?:karo|kar do)|menu hatao|escape|बंद करो)", Reflex.tidy(said).isEmpty ? said.lowercased() : Reflex.tidy(said)) != nil }
    /// "Press enter", "hit escape", "close this tab": keys said aloud. Enter alone counts too.
    static func key(_ said: String) -> String? {
        let s = Reflex.tidy(said), p = s.isEmpty ? said.lowercased() : s, names = ["enter": "return", "return": "return", "escape": "escape", "esc": "escape", "tab": "tab", "space": "space", "spacebar": "space", "up arrow": "up", "down arrow": "down", "left arrow": "left", "right arrow": "right", "arrow up": "up", "arrow down": "down", "page down": "pagedown", "page up": "pageup"]
        if p == "enter" || p == "escape" || p == "enter dabao" { return p.hasPrefix("enter") ? "return" : "escape" }
        return full("(?:press|hit|push|tap)(?: on)?(?: the)? (.+?)(?: key| button)?", p).flatMap { names[$0] }
    }
    /// "Next slide", "pichla slide", and in a presentation simply "next": the key that moves by one.
    static func slide(_ said: String) -> String? {
        let p = Reflex.tidy(said).isEmpty ? said.lowercased() : Reflex.tidy(said)
        if full("((?:go to |show |go )?(?:the )?(?:next|forward)(?: slide| page| one)?|agl[aei](?: slide)?(?: pe jao| dikhao)?|next karo|aage(?: badho| jao| karo)?|slide aage(?: karo)?)", p) != nil { return "pagedown" }
        if full("((?:go to |show |go )?(?:the )?(?:previous|back)(?: slide| page| one)?|pichl[aei](?: slide)?(?: pe jao| dikhao)?|peeche(?: jao| karo)?|go back(?: one| a slide)?|slide peeche(?: karo)?)", p) != nil { return "pageup" }; return nil
    }
    /// Is a presentation in front?
    static func slides(_ bundle: String, _ place: String, _ title: String, _ items: [Item]? = nil) -> Bool {
        if ["com.microsoft.Powerpoint", "com.apple.iWork.Keynote", "com.apple.Keynote"].contains(bundle) { return true }; let t = (place + " " + title).lowercased()
        return t.range(of: "\\.pptx?\\b|powerpoint|google slides|\\.key\\b|pitch\\.com|/presentation/|/:p:/|powerpoint\\.officeapps", options: .regularExpression) != nil || items?.contains { words($0.name).joined() == "newslide" } == true
    }
    /// A name without what stands in brackets or after a comma: "Pause (k)" → pause.
    private static func plain(_ s: String) -> String { words(s.replacingOccurrences(of: "\\s*[(\\[].*[)\\]]\\s*$", with: "", options: .regularExpression).replacingOccurrences(of: " keyboard shortcut.*$", with: "", options: [.regularExpression, .caseInsensitive])).joined() }
    /// "Next" or "skip the ad", when exactly one button on the screen is called that.
    static func button(_ said: String, _ items: [Item]) -> Int? {
        let s = Reflex.tidy(said), p = s.isEmpty ? said.lowercased().trimmingCharacters(in: CharacterSet.letters.inverted) : s
        guard let names = buttons.first(where: { full("(" + $0.0 + ")", p) != nil })?.1 else { return nil }
        for n in names { let l = items.filter { ["button", "link", "menu item", "option", "menu button"].contains($0.role) && plain($0.name) == n }; if let a = l.first { return l.allSatisfy { one($0, a) } ? a.n : nil } }
        // "Navigate to next Reel", "Go to the previous photo": the same button in more words.
        guard let way = ["next", "previous"].first(where: { names[0] == $0 }) else { return nil }
        let l = items.filter { ["button", "link"].contains($0.role) && { $0.contains(way) && $0.count < 7 && $0.allSatisfy { $0 == way || around.contains($0) } }(words($0.name)) }; guard let a = l.first, l.allSatisfy({ one($0, a) }) else { return nil }; return a.n
    }
    private static let around: Set<String> = ["navigate", "go", "to", "the", "show", "view", "see", "move", "a", "reel", "video", "short", "story", "slide", "page", "photo", "picture", "image", "post", "item", "result", "card", "button", "arrow", "step", "month", "week", "day"]
    /// The items of a screen that is only text, for tests.
    static func read(_ screen: String) -> [Item] {
        guard let r = try? NSRegularExpression(pattern: "^\\[(\\d+)\\] ([a-z ]+?) \"(.*?)\"(?: @(\\d+),(\\d+))?", options: .anchorsMatchLines) else { return [] }
        return r.matches(in: screen, range: NSRange(screen.startIndex..., in: screen)).enumerated().map { k, m in
            func g(_ i: Int) -> String { Range(m.range(at: i), in: screen).map { String(screen[$0]) } ?? "" }; let x = Double(g(4)) ?? 10, y = Double(g(5)) ?? Double(k) * 3
            return Item(n: Int(g(1)) ?? 0, name: g(3), role: g(2), frame: CGRect(x: x * 14, y: y * 9, width: 60, height: 20))
        }
    }
}
