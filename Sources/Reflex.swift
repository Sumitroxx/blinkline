// Reflex: the everyday things the helper does at once, without asking the AI. Most take a few milliseconds.
// Opening an app or a site even starts while you are still talking, because that can do no harm.
import AppKit

enum Reflex {
    /// loose: the app was only guessed from the start of its name or its sound. Then something on the screen with that name comes first.
    /// shows: something on the screen has to change when it works.
    struct Move { let say: String, early: Bool, run: () -> Void; var answer = false; var check: (() -> String?)? = nil; var loose = false, shows = false, more = false }      // check: does it and returns what went wrong; not on the main thread

    /// In a session, a name alone does nothing: it may just be talk. "Open YouTube" still works.
    static var strict = false
    static let sites: [String: String] = ["youtube": "https://www.youtube.com", "gmail": "https://mail.google.com", "google": "https://www.google.com", "github": "https://github.com", "chatgpt": "https://chatgpt.com", "chat gpt": "https://chatgpt.com", "claude ai": "https://claude.ai",
        "google maps": "https://maps.google.com", "google images": "https://images.google.com", "google photos": "https://photos.google.com", "google news": "https://news.google.com", "google translate": "https://translate.google.com", "google meet": "https://meet.google.com", "google slides": "https://slides.google.com", "google keep": "https://keep.google.com", "instagram": "https://www.instagram.com", "linkedin": "https://www.linkedin.com", "twitter": "https://x.com", "x": "https://x.com", "facebook": "https://www.facebook.com", "amazon": "https://www.amazon.in", "flipkart": "https://www.flipkart.com",
        "netflix": "https://www.netflix.com", "google drive": "https://drive.google.com", "drive": "https://drive.google.com", "google docs": "https://docs.google.com", "google sheets": "https://sheets.google.com", "google calendar": "https://calendar.google.com", "whatsapp web": "https://web.whatsapp.com",
        "reddit": "https://www.reddit.com", "wikipedia": "https://www.wikipedia.org", "spotify": "https://open.spotify.com", "hotstar": "https://www.hotstar.com", "figma": "https://www.figma.com", "notion": "https://www.notion.so"]
    static let searches: [String: String] = ["youtube": "https://www.youtube.com/results?search_query=", "google": "https://www.google.com/search?q=", "google images": "https://www.google.com/search?udm=2&q=", "images": "https://www.google.com/search?udm=2&q=", "amazon": "https://www.amazon.in/s?k=", "flipkart": "https://www.flipkart.com/search?q=", "github": "https://github.com/search?q=", "wikipedia": "https://en.wikipedia.org/w/index.php?search=",
        "google maps": "https://www.google.com/maps/search/", "maps": "https://www.google.com/maps/search/", "spotify": "https://open.spotify.com/search/", "reddit": "https://www.reddit.com/search/?q=", "gmail": "https://mail.google.com/mail/u/0/#search/", "netflix": "https://www.netflix.com/search?q="]
    /// Shortcuts that work in nearly every app. Nothing here sends, deletes or closes unsaved work.
    private static let keys: [(String, String, String)] = [
        ("new tab|naya tab|open (a )?new tab", "cmd+t", "New tab"), ("next tab|agla tab", "ctrl+tab", "Next tab"), ("(previous|last) tab|pichla tab", "ctrl+shift+tab", "Previous tab"), ("(re ?open|bring back) (the )?(last |closed )*tab", "cmd+shift+t", "Tab is back"),
        ("(go )?back|peeche( jao)?|previous page", "cmd+[", "Back"), ("(go )?forward|aage( jao)?", "cmd+]", "Forward"), ("refresh|reload( (the |this )?page)?", "cmd+r", "Refreshed"), ("new window", "cmd+n", "New window"),
        ("hide (this|the window|it)", "cmd+h", "Hidden"), ("zoom in", "cmd+=", "Bigger"), ("zoom out", "cmd+-", "Smaller"), ("select (all|everything)", "cmd+a", "Selected"), ("copy( (this|that|it))?", "cmd+c", "Copied"), ("paste( (this|that|it))?( here)?", "cmd+v", "Pasted"),
        ("undo( (this|that|it))?", "cmd+z", "Undone"), ("redo( (this|that|it))?", "cmd+shift+z", "Redone"), ("save( (this|it|the file))?", "cmd+s", "Saved"), ("find( on (this|the) page)?", "cmd+f", "Find"), ("(go to (the )?)?top|sabse upar", "cmd+up", "Top"), ("(go to (the )?)?(bottom|end)|sabse neeche", "cmd+down", "Bottom")]
    /// Where "play" means that something should start. The search opens at once, and Claude starts the right one.
    private static let plays: Set<String> = ["youtube", "spotify", "netflix"]
    private static func full(_ p: String, _ s: String) -> [String]? {
        guard let r = try? NSRegularExpression(pattern: "^(?:\(p))$", options: .caseInsensitive), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
    }
    /// More than words to search for: a second step, or something about your own account.
    private static func steps(_ q: String) -> Bool { q.range(of: "\\b(and|then|aur|phir) (then |also |please )?(open|play|click|tell|send|show|add|buy|compare|give|reply|copy|read|pick|choose|write)\\b|\\b(aur|phir)\\b.* (karo|chalao)$|^(kholo|jao|chalo|mera|meri|mere)\\b|^my (last |latest )?(orders?|cart|wishlist|playlists?|subscriptions|channel|inbox|mails?|emails?|drafts?|history|library)\\b|\\b(kholo|khol do|likho|bhejo|bhej do|banao|dikhao|batao|lagao)$", options: .regularExpression) != nil }
    /// Small words people say around a command.
    static func tidy(_ t: String) -> String {
        var s = t.lowercased().replacingOccurrences(of: "[.?!,]+$", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        for p in ["^(hey |ok |okay |um |uh |so |and |then |now |please |just |quickly |can you |could you |will you |i want to |i want you to |let's )+", "( please| for me| now| quickly| right now| yaar| na| bro| man)+$"] { s = s.replacingOccurrences(of: p, with: "", options: .regularExpression) }
        return s
    }
    private static func web(_ u: String, _ q: String = "") -> () -> Void {
        var ok = CharacterSet.alphanumerics; ok.insert(charactersIn: "-._~"); let l = u + (q.addingPercentEncoding(withAllowedCharacters: ok) ?? "")
        return { if let x = URL(string: l) { DispatchQueue.global(qos: .userInteractive).async { _ = Spaces.page(x) } } }
    }
    private static func key(_ k: String) -> () -> Void { { DispatchQueue.global(qos: .userInteractive).async { let H = Hands.shared; if Guard.enter(H.front?.bundleIdentifier ?? "") == .fine { _ = H.key(k) } } } }

    /// One command, or nil when this needs thinking.
    static func one(_ raw: String) -> Move? {
        let s = tidy(raw); guard !s.isEmpty else { return nil }
        // "Gmail pe jao" and "Google kholo" go there, they are no search. And only Claude knows what "it" is in "google it" or "play that song on YouTube".
        if let m = full("(.+?) (?:kholo|khol do|khol de|open karo|open kar do|(?:pe|par) (?:jao|chalo|chale|le chalo))", s), let r = open(m[1]) { return r }
        if s.range(of: "^google (it|this|that|karo|kar do|isko|ise)$|^(search|find|look up|play) (for )?(it|this|that|isko|ise)( \\w+)? (on|in) |^note (this|that|it)( down)?$|^google (pe|par) (search karo|dekho)$", options: .regularExpression) != nil { return nil }
        // searching: "search YouTube for lo-fi", "search lo-fi on YouTube", "google weather in Delhi"
        let names = searches.keys.sorted { $0.count > $1.count }.joined(separator: "|")
        if let m = full("(?:search|find|look up)(?: on| in)? (\(names)) (?:for )?(.+)", s) ?? full("(\(names)) (?:pe|par|search) (.+?)(?: search karo| dhundo| chalao)?", s), let u = searches[m[1]] { if steps(m[2]) { return nil }; var v = Move(say: "Searching \(m[1].capitalized)", early: false, run: web(u, m[2])); v.more = s.hasSuffix(" chalao") && plays.contains(m[1]); return v }
        if let m = full("(?:search|find|look up|play)(?: for)? (.+) (?:on|in) (\(names))", s), let u = searches[m[2]] { if steps(m[1]) { return nil }; var v = Move(say: "Searching \(m[2].capitalized)", early: false, run: web(u, m[1])); v.more = s.hasPrefix("play ") && plays.contains(m[2]); return v }
        if let m = full("google (?:for )?(.+)", s), sites["google " + m[1]] == nil { if steps(m[1]) { return nil }; return Move(say: "Searching Google", early: false, run: web(searches["google"]!, m[1])) }
        // opening apps and sites, also "YouTube kholo" and just "YouTube"
        if let m = full("(?:open(?: up)?|launch|start|show me|go to|switch to|take me to) (?:the |my )?(.+?)(?: app| website)?", s) ?? full("(.+?) (?:kholo|khol do|open karo|chalao)", s) ?? (!strict && (sites[s] != nil || s.split(separator: " ").count <= 3 && Apps.all.contains { Apps.clean($0.name) == Apps.clean(s) }) ? ["", s] : nil), let r = open(m[1]) { return r }
        // moving around
        if let m = full("(?:scroll |page |thoda |go )?(down|up|neeche|upar)(?: (?:a )?(?:bit|little|more|karo))*(?: (a lot))?", s) { let up = ["up", "upar"].contains(m[1]), n = m[2].isEmpty ? 1.0 : 3.0; var v = Move(say: up ? "Scrolling up" : "Scrolling down", early: false) { DispatchQueue.global(qos: .userInteractive).async { let H = Hands.shared; H.aim(); H.scroll(up ? "up" : "down", n, at: nil) } }; v.shows = true; return v }
        for (p, k, say) in keys where full(p, s) != nil { var v = Move(say: say, early: false, run: key(k)); v.shows = ["Next tab", "Previous tab", "Tab is back", "Back", "Forward", "New tab", "New window", "Bigger", "Smaller", "Top", "Bottom"].contains(say); return v }
        // windows: done and then looked at, see Windows
        let win = "(?: (?:the |this |my )?(.*?)(?: window| app| screen)?)?"
        for (p, act, say) in [("(?:minimi[sz]e|chh?ota karo)" + win, "minimize", "Minimized"), ("(?:maximi[sz]e|enlarge|bada karo)" + win, "maximize", "Maximized"), ("(?:exit|leave|close|get out of) full ?screen()", "exit fullscreen", "Left full screen"), ("(?:make |put )?(?:(?:it|this) )?(?:in |into |go )?full ?screen()", "fullscreen", "Full screen")] {
            if let m = full(p, s) { let n = m.count > 1 ? m[1] : ""; if n.split(separator: " ").count > 3 { continue }; var v = Move(say: say, early: false, run: {}); v.check = { let r = Windows.act(act, n); return r.ok ? nil : r.say }; return v }
        }
        // sound
        // The player only knows one switch for on and off, so it is pressed only when that leads to what was asked. "Stop" with nothing playing isn't about music.
        if full("(?:play|pause|resume|stop)(?: (?:the |this )?(?:music|song|video|it))?|gaana (?:band|chalu) karo", s) != nil {
            let on = s.hasPrefix("play") || s.hasPrefix("resume") || s.contains("chalu"); if s == "stop", !MediaStore.shared.now.playing { return nil }
            return Move(say: "Done", early: false) { let M = MediaStore.shared; if M.has, M.now.playing != on { M.send("toggle") } }
        }
        // "Next" alone is only about music when a music app is in front. In slides, stories or a list it means something else.
        if full("(?:next|skip) (?:the |this )?(?:song|track)|agla gaana", s) != nil || full("next|skip", s) != nil && ["com.apple.Music", "com.spotify.client"].contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "") { return Move(say: "Next", early: false) { MediaStore.shared.send("next") } }
        if full("(?:previous|last) (?:song|track|video)|pichla gaana", s) != nil { return Move(say: "Previous", early: false) { MediaStore.shared.send("prev") } }
        if let m = full("(?:(?:turn |set )?(?:the )?(volume|sound|brightness) (up|down|badhao|kam karo)|(?:turn|make) it (?:a (?:little |bit |little bit )?|much |even |more )?(up|down|louder|quieter)|(?:a (?:little |bit |little bit )|more )?(louder|quieter)|(?:thoda )?(?:volume|awaaz|awaz) (?:thoda )?(badhao|kam) ?(?:karo)?)", s) {
            let up = ["up", "badhao", "louder"].contains(m[2] + m[3] + m[4] + (m.count > 5 ? m[5] : "")), L = Levels.shared, light = m[1] == "brightness"
            return Move(say: light ? (up ? "Brighter" : "Dimmer") : (up ? "Louder" : "Quieter"), early: false) { L.read(); light ? L.setBrightness(L.brightness + (up ? 0.15 : -0.15)) : L.setVolume(L.volume + (up ? 0.15 : -0.15)) }
        }
        if let m = full("(?:set |turn |change )?(?:the )?(volume|sound|brightness)(?: to| at| up to| down to)? (\\d{1,3})(?: ?%| percent)?", s), let n = Int(m[2]), n <= 100 { return Move(say: "\(m[1].capitalized) \(n)%", early: false) { _ = Commands.perform("\(m[1]) \(n)") } }
        if let m = full("(?:turn on |switch to |turn off )?(dark|light)(?: mode)?", s) { let dark = (m[1] == "dark") != s.hasPrefix("turn off"); return Move(say: dark ? "Dark mode" : "Light mode", early: false) { _ = Commands.perform(dark ? "dark" : "light") } }
        if let m = full("(?:set |start |put )?(?:a |an )?(?:(\\d{1,3}) ?-?(minutes?|min|hours?) timer|timer (?:for |of )?(\\d{1,3}) ?(minutes?|min|hours?)?)", s) { let n = Int(m[1].isEmpty ? m[3] : m[1]) ?? 0, h = (m[2] + m[4]).hasPrefix("hour"); if n > 0 { return Move(say: "Timer: \(n) \(h ? "hours" : "minutes")", early: false) { FocusStore.shared.start(h ? n * 60 : n) } } }
        // sums said aloud
        if let m = full("(?:what(?:'s| is|s)|work out|calculate|how much is|solve) (.+)", s) {
            var e = m[1]; for (w, o) in [("multiplied by", "*"), ("divided by", "/"), ("percent of", "%*"), ("% of", "%*"), ("times", "*"), ("into", "*"), ("plus", "+"), ("minus", "-")] { e = e.replacingOccurrences(of: w, with: o) }
            if let v = Maths.eval(e.replacingOccurrences(of: " ", with: "")), v.isFinite { return Move(say: "\(m[1]) is \(v.formatted(.number.precision(.fractionLength(0...4))))", early: false, run: {}, answer: true) }
        }
        // plain dictation: only "type …" with the cursor in a text field. "Write to Riya that …" needs thinking.
        if let m = full("type (?:this |down |out )?[:]?(.+)", raw.trimmingCharacters(in: .whitespaces)), full("(?:(?:an?|the|me|my|to|in|into|on|for|something|his|her|their|your)\\b.*|.* (?:in|into|on|to) (?:the |my )?\\S+(?: \\S+)?|.* (?:and|then|aur|phir) (?:then )?(?:press|hit|click|send|submit|enter|bhej|bhejo|search|post|save)\\b.*)", m[1]) == nil {
            let t = m[1]; var v = Move(say: "Typed", early: false, run: {}); v.check = {
                let H = Hands.shared; H.aim(); let f = H.focused; guard H.editable == true else { return "No text field is active, so nothing was typed yet" }
                guard Guard.type(t, into: f, app: H.app, bundle: H.bundle) == .fine else { return "This place needs care" }; switch H.write(t, chat: Guard.soft(H.app, H.url)) { case .no: return "The text didn't appear"; case .moved: return "You went to another place while I was typing"; default: return nil }
            }; return v
        }
        if let c = Commands.preview(s), s.hasPrefix("note ") || s.range(of: "\\b(and|then|aur|phir)\\b", options: .regularExpression) == nil, !["quit", "human", "rewri", "lock", "open"].contains(where: { s.hasPrefix($0) }) { return Move(say: c.hasPrefix("=") ? c : "Done", early: false) { _ = Commands.perform(s) } }
        return nil
    }
    private static func open(_ n: String) -> Move? {
        let name = n.trimmingCharacters(in: .whitespaces); guard !name.isEmpty, name.split(separator: " ").count <= 4 else { return nil }
        // "Google" is the site, not Google Chrome: a site with exactly that name comes before an app that only starts with it.
        if let a = Commands.app(name), Apps.clean(a.1) == Apps.clean(name) || sites[name] == nil && name.count > 3, Guard.enter(Bundle(url: a.0)?.bundleIdentifier ?? "") == .fine { let go = { Spaces.show(a.0, a.1) }, exact = Apps.clean(a.1) == Apps.clean(name); var v = Move(say: "Opening \(a.1)", early: exact, run: { DispatchQueue.global(qos: .userInteractive).async { _ = go() } }); v.check = go; v.loose = !exact; return v }
        if let u = sites[name] { return Move(say: "Opening \(name.capitalized)", early: true, run: web(u)) }
        // misheard, but only one app sounds like it: "what's up" is WhatsApp
        if name.count > 3 { let q = Apps.clean(name), l = Dictionary(grouping: Apps.all.filter { let c = Apps.clean($0.name); return c.count > 3 && Aim.sound(c) == Aim.sound(q) && Aim.sound(q).count > 2 && Apps.far(c, q) < 4 }, by: { $0.url }); if l.count == 1, let a = l.first?.value.first, Guard.enter(Bundle(url: a.url)?.bundleIdentifier ?? "") == .fine { let go = { Spaces.show(a.url, a.name) }; var v = Move(say: "Opening \(a.name)", early: false, run: { DispatchQueue.global(qos: .userInteractive).async { _ = go() } }); v.check = go; v.loose = true; return v } }
        if name.range(of: #"^[a-z0-9-]+(\.[a-z0-9-]+)*\.(com|in|org|net|io|ai|dev|co|app|edu|gov)$"#, options: .regularExpression) != nil { return Move(say: "Opening \(name)", early: false, run: web("https://" + name)) }
        return nil
    }
    /// A whole sentence: "open YouTube and search lo-fi", "volume 40 and dark mode". Nil unless every part is known.
    static func all(_ raw: String) -> [Move]? {
        if let m = one(raw) { return [m] }
        let s = tidy(raw), names = searches.keys.sorted { $0.count > $1.count }.joined(separator: "|")
        if let m = full("(?:open(?: up)?|go to|launch) (\(names)) (?:and|then|and then|aur|phir) (search|find|play|look)(?: for| up)? (.+)", s), let u = searches[m[1]], full(".* (?:and|then|aur|phir) .*", m[3]) == nil { var v = Move(say: "Searching \(m[1].capitalized)", early: false, run: web(u, m[3])); v.more = m[2] == "play" && plays.contains(m[1]); return [v] }
        let parts = s.replacingOccurrences(of: #"\s+(and then|then|and|aur|phir)\s+"#, with: "\u{1}", options: .regularExpression).split(separator: "\u{1}").map(String.init)
        guard parts.count > 1, parts.count <= 4, !parts[0].hasPrefix("type ") else { return nil }          // the words to type belong together, with their capitals
        let m = parts.compactMap(one); guard m.count == parts.count else { return nil }
        if let k = m.firstIndex(where: \.more) { return k == 0 ? [m[0]] : nil }; return m
    }
    /// Said so far, still talking: the app or site can open already. Returns its name so it isn't opened twice.
    /// whole: something like "and" follows, so the name is complete.
    static func early(_ soFar: String) -> (name: String, move: Move, whole: Bool)? {
        let all = tidy(soFar), first = all.replacingOccurrences(of: #"\s+(and|then|aur|phir)\b.*$"#, with: "", options: .regularExpression)
        guard let m = one(first), m.early else { return nil }; return (m.say, m, first != all)
    }
}
