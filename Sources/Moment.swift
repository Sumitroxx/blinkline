// Moment: when is that? Turns "at 1 p.m.", "in 20 minutes", "kal subah" or "raat ko 2 baje" into a day and a time, in English, Hindi and both mixed.
// Claude doesn't know the date and shouldn't work times out, so it passes on the user's words and this does it. What could mean two times is asked, not guessed.
// Only calculations, no clock of its own: the self test checks all of it.
import Foundation

struct Moment: Equatable {
    /// What the clock on the wall shows. It stays 1 PM when you travel. A stretch such as "in 20 minutes" has none: it stays the same moment everywhere.
    struct Wall: Codable, Equatable { var y: Int, mo: Int, d: Int, h: Int, m: Int }
    /// Comes again. days: 1 is Sunday, empty is every day. day: of the month, the last one in shorter months. every: seconds.
    struct Rule: Codable, Equatable { var h = 0, m = 0, days: [Int] = [], day: Int? = nil, every: Int? = nil }
    enum Read: Equatable { case at(Moment), ask(String), none }

    var at: Date, wall: Wall? = nil, rule: Rule? = nil, notes: [String] = []
    var clock = true, dated = false                          // clock: a time was named, not only "tomorrow" or "in the evening". dated: a day was named

    // MARK: the calendar

    static func calendar(_ z: TimeZone = .current) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = z; return c }
    /// 2:30 in the night the clocks go forward doesn't exist: then it is 3:00. When they go back, 1:30 comes twice: then it is the first one.
    static func date(_ w: Wall, _ c: Calendar) -> Date? {
        guard let noon = c.date(from: DateComponents(year: w.y, month: w.mo, day: w.d, hour: 12)), c.component(.day, from: noon) == w.d, (0..<24).contains(w.h), (0..<60).contains(w.m) else { return nil }
        return c.nextDate(after: c.startOfDay(for: noon).addingTimeInterval(-1), matching: DateComponents(hour: w.h, minute: w.m, second: 0), matchingPolicy: .nextTime, repeatedTimePolicy: .first)
    }
    static func wall(_ d: Date, _ c: Calendar) -> Wall { let x = c.dateComponents([.year, .month, .day, .hour, .minute], from: d); return Wall(y: x.year!, mo: x.month!, d: x.day!, h: x.hour!, m: x.minute!) }
    /// The next time after a moment. last: when it was before, so an hour that comes twice counts once.
    static func next(_ r: Rule, after a: Date, last: Date? = nil, _ c: Calendar) -> Date? {
        if let s = r.every { guard s >= 60 else { return nil }; let l = last ?? a; return l.addingTimeInterval((max(0, floor(a.timeIntervalSince(l) / Double(s))) + 1) * Double(s)) }
        var day = c.startOfDay(for: a)
        for _ in 0..<800 {
            let w = wall(day, c), fits = r.day.map { n in w.d == min(n, c.range(of: .day, in: .month, for: day)?.count ?? 28) } ?? (r.days.isEmpty || r.days.contains(c.component(.weekday, from: day)))
            if fits, let t = date(Wall(y: w.y, mo: w.mo, d: w.d, h: r.h, m: r.m), c), t > a, last.map({ t > $0 && !c.isDate(t, inSameDayAs: $0) }) ?? true { return t }
            guard let n = c.date(byAdding: .day, value: 1, to: day.addingTimeInterval(43_200)) else { return nil }; day = c.startOfDay(for: n)
        }
        return nil
    }

    // MARK: how it says a time

    static func time(_ h: Int, _ m: Int) -> String { m == 0 && h % 12 == 0 ? h == 0 ? "midnight" : "noon" : "\(h % 12 == 0 ? 12 : h % 12)" + (m == 0 ? "" : String(format: ":%02d", m)) + (h < 12 ? " AM" : " PM") }
    static func time(_ d: Date, _ c: Calendar) -> String { let w = wall(d, c); return time(w.h, w.m) }
    private static let days = ["", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"], months = ["", "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    static func away(_ d: Date, _ now: Date, _ c: Calendar) -> Int { c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: d)).day ?? 0 }
    /// "Today, 5 PM", "Tomorrow, Sat 26 Dec, 1 PM". The date is always there when it isn't today, so nobody has to work out what tomorrow means after midnight.
    static func say(_ d: Date, _ now: Date, _ c: Calendar) -> String {
        let w = wall(d, c), n = away(d, now, c), date = "\(days[c.component(.weekday, from: d)].prefix(3)) \(w.d) \(months[w.mo].prefix(3))" + (w.y == wall(now, c).y ? "" : " \(w.y)"), t = time(w.h, w.m), late = c.component(.hour, from: now) >= 4
        return switch n { case 0: "Today, \(t)"; case 1 where w.h < 5 && late: "Tonight, \(date), \(t)"; case 1: "Tomorrow, \(date), \(t)"; case -1: "Yesterday, \(t)"; default: "\(date), \(t)" }
    }
    /// For the ear: two to four words.
    static func short(_ d: Date, _ now: Date, _ c: Calendar) -> String {
        let w = wall(d, c), n = away(d, now, c), t = time(w.h, w.m); return switch n { case 0: "Today at \(t)"; case 1: w.h < 5 && c.component(.hour, from: now) >= 4 ? "Tonight at \(t)" : "Tomorrow at \(t)"; case 2...6: "\(days[c.component(.weekday, from: d)]) at \(t)"; default: "\(w.d) \(months[w.mo]), \(t)" }
    }
    static func say(_ r: Rule) -> String {
        if let s = r.every { return s % 3600 == 0 ? s == 3600 ? "every hour" : "every \(s / 3600) hours" : "every \(s / 60) minutes" }; let t = " at \(time(r.h, r.m))"; if let d = r.day { return "every month on day \(d)" + t }
        return (r.days.isEmpty ? "every day" : r.days == [2, 3, 4, 5, 6] ? "Monday to Friday" : r.days == [1, 7] ? "every Saturday and Sunday" : "every " + r.days.map { days[$0] }.joined(separator: " and ")) + t
    }
    /// The date and time for Claude, who doesn't know them.
    static func today(_ now: Date, _ c: Calendar) -> String { let w = wall(now, c); return "\(days[c.component(.weekday, from: now)]) \(w.d) \(months[w.mo]) \(w.y), \(time(w.h, w.m)) (\(c.timeZone.identifier))" }

    // MARK: the words

    private static let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let numbers: [String: Int] = {
        var n = Dictionary(uniqueKeysWithValues: ones.enumerated().map { ($1, $0) }); n["zero"] = nil; for (w, v) in [("twenty", 20), ("thirty", 30), ("forty", 40), ("fourty", 40), ("fifty", 50)] { n[w] = v; for i in 1...9 { n[w + ones[i]] = v + i } }
        for (v, l) in [1: "ek", 2: "do", 3: "teen", 4: "chaar char", 5: "paanch panch", 6: "chhe che chhah cheh", 7: "saat", 8: "aath", 9: "nau", 10: "das dus", 11: "gyarah gyara", 12: "barah bara", 15: "pandrah pandra", 20: "bees", 25: "pachchis pachis", 30: "tees", 40: "chalis chaalis", 45: "paintalis", 50: "pachas pachaas"] { for w in l.split(separator: " ") { n[String(w)] = v } }
        return n
    }()
    /// One spelling for each word: Devanagari, the many ways to write Hindi in Latin letters, and short forms.
    private static let same: [String: String] = {
        var o: [String: String] = [:]
        for (k, l) in ["raat": "रात raath", "subah": "सुबह subha subeh sube", "shaam": "शाम sham", "dopahar": "दोपहर dophar dopeher dupahar dopehar dopaher", "kal": "कल", "parso": "परसों परसो parson parsu", "aaj": "आज aj", "baje": "बजे bje bajay bajey", "baj": "बज बजकर bajkar", "ke": "के kay", "ka": "का", "ki": "कि की", "ko": "को", "ek": "एक", "do": "दो", "teen": "तीन", "chaar": "चार", "paanch": "पांच पाँच", "chhe": "छह छः छे", "saat": "सात", "aath": "आठ", "nau": "नौ", "das": "दस", "gyarah": "ग्यारह", "barah": "बारह", "pandrah": "पंद्रह पन्द्रह", "bees": "बीस", "tees": "तीस", "chalis": "चालीस", "paintalis": "पैंतालीस", "pachas": "पचास",
                       "minute": "minutes min mins minat मिनट मिनिट", "hour": "hours hr hrs ghante ghanta ghanton घंटे घंटा घंटों घण्टे घण्टा", "day": "days din दिन", "week": "weeks hafte hafta हफ्ते हफ़्ते हफ्ता", "month": "months mahine mahina महीने", "second": "seconds sec secs सेकंड सेकेंड", "baad": "बाद", "mein": "में main", "pehle": "पहले pahle", "aadhi": "आधी adhi", "aadhe": "आधे आधा aadha adha adhe", "saadhe": "साढ़े साढे sadhe saade sadhey", "sava": "सवा sawa", "paune": "पौने pone", "dedh": "डेढ़ डेढ derh", "dhai": "ढाई dhaai adhai",
                       "har": "हर", "daily": "रोज रोज़ roz rozana रोज़ाना रोजाना everyday", "lunch": "लंच", "dinner": "डिनर", "khane": "खाने khaane", "tomorrow": "tmrw tomorow tommorow", "tonight": "tonite", "noon": "midday", "tareekh": "तारीख tarikh", "agle": "अगले agla agli", "yaad": "याद yad", "dila": "दिला", "dilana": "दिलाना dilaana dilane दिलाने dilao दिलाओ dilaiye दिलाइए dilaiyega", "mujhe": "मुझे muje mujhko", "liye": "लिए lie", "aur": "और",
                       "sunday": "रविवार इतवार ravivar raviwar itvaar itwar", "monday": "सोमवार somvar somwar", "tuesday": "मंगलवार mangalvar mangalwar mangalvaar tues", "wednesday": "बुधवार budhvar budhwar", "thursday": "गुरुवार बृहस्पतिवार guruvar guruwar thurs", "friday": "शुक्रवार shukravar shukrawar jumma", "saturday": "शनिवार shanivar shaniwar"] { for w in l.split(separator: " ") { o[String(w)] = k } }
        o["me"] = nil; return o
    }()
    /// Building them takes far longer than using them, so each is built once.
    private static var built: [String: NSRegularExpression] = [:], lock = NSLock()
    static func pattern(_ p: String) -> NSRegularExpression? { lock.lock(); defer { lock.unlock() }; if let x = built[p] { return x }; let x = try? NSRegularExpression(pattern: "(?<!\\S)(?:\(p))(?!\\S)"); built[p] = x; return x }
    /// The words side by side with one spelling for each. What was used for the time is blanked out, and the rest keeps the way it was said.
    struct Scan {
        var said: [String], norm: [String], used = Set<Int>()
        init(_ t: String) {
            var s = t.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "\u{202F}", with: " "); s = String(s.map { c in c.wholeNumberValue.map { c.isASCII || $0 > 9 ? c : Character("\($0)") } ?? c })
            for (p, r) in [("(\\d) ?([ap])\\.? ?m\\b\\.?", "$1 $2m"), ("(\\d)(st|nd|rd|th)\\b", "$1$2"), ("\\bo ?'? ?clock\\b", "oclock"), ("(\\d{1,2})\\.(\\d{2})(?= ?(am|pm|baje|bje|oclock|बजे)\\b)", "$1:$2"), ("(\\d)-(?=[a-z])", "$1 "), ("(\\d)(?=(min|mins|minutes?|hrs?|hours?|baje|bje|ghante|sec)\\b)", "$1 "), ("(?<=[\\p{L}\\p{N}])([,;!?।])(?=\\S)", "$1 "), ("\\b(\\d{4}-\\d\\d-\\d\\d)T(?=\\d)", "$1 ")] { s = s.replacingOccurrences(of: p, with: r, options: [.regularExpression, .caseInsensitive]) }
            said = s.split(whereSeparator: \.isWhitespace).map(String.init)
            norm = said.map { w in let x = w.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".,;!?।\"“”'()…-–")); return Moment.same[x] ?? x }
            for i in norm.indices where norm[i].isEmpty { used.insert(i); norm[i] = "•" }
        }
        var line: String { norm.indices.map { used.contains($0) ? "•" : norm[$0] }.joined(separator: " ") }
        func find(_ p: String) -> (m: [String], r: ClosedRange<Int>)? {
            let l = line; guard let x = Moment.pattern(p), let m = x.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)), m.range.length > 0, let r = Range(m.range, in: l) else { return nil }
            let a = l[..<r.lowerBound].filter { $0 == " " }.count, n = l[r].filter { $0 == " " }.count
            return ((0..<m.numberOfRanges).map { Range(m.range(at: $0), in: l).map { String(l[$0]) } ?? "" }, a...(a + n))
        }
        mutating func take(_ p: String) -> [String]? { guard let f = find(p) else { return nil }; used.formUnion(f.r); return f.m }
        var rest: String { said.indices.filter { !used.contains($0) }.map { said[$0] }.joined(separator: " ") }
    }
    private static func value(_ s: String) -> Int? { Int(s) ?? numbers[s.replacingOccurrences(of: " ", with: "")] }
    private static let num = "\\d{1,4}|(?:twenty|thirty|forty|fifty) (?:one|two|three|four|five|six|seven|eight|nine)|" + numbers.keys.sorted { $0.count > $1.count }.joined(separator: "|")
    private static let wd = "sunday|monday|tuesday|wednesday|thursday|friday|saturday", mon = "january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec"
    private static func weekday(_ s: String) -> Int { (wd.split(separator: "|").firstIndex { s.hasPrefix($0) } ?? 0) + 1 }
    private enum Part { case morning, noon, evening, night }

    /// job: it is for Blinky, which may act while nobody looks, so less is guessed.
    /// rest: the words without the time.
    static func read(_ text: String, now: Date, _ c: Calendar, job: Bool = false) -> (read: Read, rest: String) { var s = Scan(text); let r = read(&s, now: now, c, job: job); return (r, s.rest) }
    static func read(_ s: inout Scan, now: Date, _ c: Calendar, job: Bool = false) -> Read {
        let W = wall(now, c), n = num, u = "minute|hour|day|week"; var notes: [String] = []
        func on(_ add: Int, _ h: Int, _ m: Int) -> Wall? { c.date(byAdding: .day, value: add, to: c.startOfDay(for: now).addingTimeInterval(43_200)).map { var w = wall($0, c); w.h = h; w.m = m; return w } }
        // 2026-12-26 14:00, for what Claude had to work out itself
        if let m = s.take("(\\d{4})-(\\d\\d)-(\\d\\d) (\\d{1,2}):(\\d\\d)") { let w = Wall(y: Int(m[1])!, mo: Int(m[2])!, d: Int(m[3])!, h: Int(m[4])!, m: Int(m[5])!); guard let d = date(w, c) else { return .ask("That day or time doesn't exist. Which one?") }; return d > now ? .at(Moment(at: d, wall: w, dated: true)) : .ask("\(say(d, now, c)) is over. Which time?") }
        if s.find("(?:am|pm|baje|oclock|\\d{1,2}(?::\\d\\d)?|noon|midnight) (?:ist|est|edt|cst|pst|pdt|gmt|utc|cet|bst|(?:in )?(?:[^ •]+ ){1,2}time)") != nil, s.find("(?:lunch|dinner|bed|this|same|that|the) time") == nil { return .ask("What time is that here?") }
        if s.find("(?:every|each|har) (?:other|second|\(n)) (?:day|week|month)|(?:every|each|har) (?:year|saal)|yearly") != nil { return .ask("I can repeat daily, on weekdays, weekly or monthly. Which one?") }

        // comes again
        var rule: Rule?
        if let m = s.take("(?:every|each|har) (?:(half) (?:an )?|(\(n)) )?(minute|hour)") ?? s.take("(hourly)()()") {
            let k = m[1] == "half" ? 1800 : (value(m[2]) ?? 1) * (m[3] == "minute" ? 60 : 3600); guard k >= (job ? 900 : 300) else { return .ask("That is too often. Every \(job ? 15 : 5) minutes at least?") }
            return .at(Moment(at: now.addingTimeInterval(Double(k)), rule: Rule(every: k)))
        }
        if s.take("(?:(?:on|every|each|har) )?(?:weekdays?|working day|monday (?:to|se) friday)") != nil { rule = Rule(days: [2, 3, 4, 5, 6]) }
        else if s.take("(?:every|each|har) weekend|(?:on )?weekends") != nil { rule = Rule(days: [1, 7]) }
        else if let m = s.take("(?:every|each|har|daily) ((?:\(wd))s?(?: (?:and |aur |& )?(?:\(wd))s?)*)(?: ko)?") ?? s.take("(?:on )?((?:\(wd))s(?: (?:and |aur )?(?:\(wd))s)*)") { rule = Rule(days: Array(Set(m[1].split(separator: " ").filter { $0.count > 5 }.map { weekday(String($0)) })).sorted()) }
        else if let m = s.take("(?:every|each|har) month (?:on )?(?:the )?(\\d{1,2})(?:st|nd|rd|th)?(?: tareekh)?(?: ko)?") ?? s.take("(?:on )?(?:the )?(\\d{1,2})(?:st|nd|rd|th)? (?:of )?(?:every|each|har) month") { guard let d = Int(m[1]), (1...31).contains(d) else { return .ask("Which day of the month?") }; rule = Rule(day: d) }
        else if s.find("(?:every|each|har) month|monthly") != nil { return .ask("On which day of the month?") }
        else if s.find("(?:every|each|har) week|weekly") != nil { _ = s.take("(?:every|each|har) week|weekly"); guard let m = s.take("(?:on )?(\(wd))(?: ko)?") else { return .ask("On which day of the week?") }; rule = Rule(days: [weekday(m[1])]) }
        else if s.take("(?:every|each|har) day|(?:har )?daily") != nil { rule = Rule() }
        else if let f = s.find("(?:every|each|har) (?:morning|afternoon|evening|night|subah|dopahar|shaam|raat)") { s.used.insert(f.r.lowerBound); rule = Rule() }

        // a stretch from now
        var lead = 0
        if let m = s.take("(?:(\(n)|half an|an|a) (minute|hour) )(?:before|pehle)") { lead = m[1] == "half an" ? 30 : (value(m[1]) ?? 1) * (m[2] == "hour" ? 60 : 1) }
        let after = "(?: from now| later| baad| mein| me| ke baad| ke andar)", fixed: [String: Double] = ["half an": 0.5, "half": 0.5, "aadhe": 0.5, "an": 1, "a": 1, "dedh": 1.5, "dhai": 2.5, "a couple of": 2, "a few": 5]
        if rule == nil, lead == 0 {
            let amount = "(\(n)|half an|a couple of|a few|an|a|half|aadhe|dedh|dhai|sava)", tail = "( and a half| (?:and )?(?:\(n)) minute)?"
            var m = s.take("(?:in|after|within) (?:about |around |exactly |like )?(?:the next )?\(amount) (\(u)|second)\(tail)(?: time)?\(after)?") ?? s.take("(?:about |abhi )?\(amount) (\(u)|second)\(tail)\(after)")
            if m == nil, let x = s.take("(?:in|after) (an) (hour) and (\(n))") { m = [x[0], x[1], x[2], " and \(x[3]) minute"] }
            if m == nil, let x = s.take("(?:in|after|within) (?:about )?(\(n)) and a half (hour|minute)") { m = [x[0], String(Double(value(x[1]) ?? 1) + 0.5), x[2], ""] }
            if m == nil, let x = s.take("(?:in|after|within) (?:about )?(\\d{1,2}\\.\\d{1,2}) (hour|minute)") ?? s.take("(\\d{1,2}\\.\\d{1,2}) (hour|minute)\(after)") { m = [x[0], x[1], x[2], ""] }
            if m == nil, let x = s.take("(paune|sava|saadhe) (\(n)) (hour)\(after)") { m = [x[0], "x", x[3], ""]; let v = Double(value(x[2]) ?? 1) + (x[1] == "paune" ? -0.25 : x[1] == "sava" ? 0.25 : 0.5); m![1] = String(v) }
            if let m {
                let k = fixed[m[1]] ?? (m[1] == "sava" ? 1.25 : value(m[1]).map(Double.init) ?? Double(m[1]) ?? 1), x = m[3].contains("half") ? 0.5 : 0, more = Double(m[3].split(separator: " ").dropLast().last.flatMap { value(String($0)) } ?? 0) * (x == 0 ? 60 : 0)
                if m[2] == "day" || m[2] == "week" {
                    let d = Int(k) * (m[2] == "week" ? 7 : 1); guard d > 0, d < 740 else { return .ask("When exactly?") }
                    if let t = time(&s, job: job, day: true) { switch t { case .ask(let q): return .ask(q); case .at(let h, let mi, _): guard let w = on(d, h, mi), let at = date(w, c) else { return .ask("When exactly?") }; return .at(Moment(at: at, wall: w, notes: notes, dated: true)) } }
                    guard let w = on(d, W.h, W.m), let at = date(w, c) else { return .ask("When exactly?") }; return .at(Moment(at: at, wall: w, dated: true))
                }
                let sec = ((k + x) * (m[2] == "hour" ? 3600 : m[2] == "minute" ? 60 : 1) + more).rounded(); guard sec >= 10, sec <= 86_400 * 7 else { return .ask("When exactly?") }
                if s.find("(?:at|by) (?:\(n))(?: (?:am|pm))?|(?:\(n)) (?:am|pm|baje)") != nil, s.find("(?:that|ki|to|for) .*") == nil { return .ask("In \(m[1]) \(m[2])s, or at that time?") }
                return .at(Moment(at: now.addingTimeInterval(sec), notes: m[1] == "a few" ? ["I took five for a few"] : []))
            }
            if s.find("(?:in (?:a (?:bit|while)|some time)|later|sometime|thodi der (?:mein|baad)|baad mein)") != nil, s.find("(?:\(n)) (?:am|pm|baje)|at (?:\(n))") == nil { _ = s.take("(?:in (?:a (?:bit|while)|some time)|later|sometime|thodi der (?:mein|baad)|baad mein)"); return .ask("When exactly?") }
        }

        // the day
        var off: Int?, date_: (y: Int?, mo: Int, d: Int)?, week: Int?, spoken = "", tonight = false
        if rule == nil {
            if s.take("(?:the )?day after (?:tomorrow|kal)|parso(?: ko)?|overmorrow") != nil { off = 2 }
            else if s.take("tomorrow(?: ko)?|kal(?: ko)?") != nil { off = 1; spoken = "tomorrow" }
            else if s.take("aaj raat(?: ko)?|(?:for |later )?tonight|this night") != nil { off = 0; tonight = true; spoken = "today" }
            else if s.take("(?:later )?today|aaj(?: ko)?") != nil { off = 0; spoken = "today" }
            else if let m = s.take("(?:on )?(?:the )?(\\d{1,2})(?:st|nd|rd|th)?(?: of)? (\(mon))(?: (\\d{4}))?(?: ko)?") { date_ = (Int(m[3]), month(m[2]), Int(m[1])!) }
            else if let m = s.take("(?:on )?(\(mon)) (?:the )?(\\d{1,2})(?:st|nd|rd|th)?(?: (\\d{4}))?(?: ko)?") { date_ = (Int(m[3]), month(m[1]), Int(m[2])!) }
            else if let m = s.take("(?:on )?the (\\d{1,2})(?:st|nd|rd|th)|(\\d{1,2}) tareekh(?: ko)?") { let d = Int(m[1].isEmpty ? m[2] : m[1])!; date_ = (nil, d >= W.d ? W.mo : W.mo % 12 + 1, d) }
            else if let m = s.take("(?:on |this |coming |is )?(next |agle )?(\(wd))(?: ko)?( next week)?") {
                week = weekday(m[2]); var d = (week! - c.component(.weekday, from: now) + 7) % 7; let far = !m[1].isEmpty || !m[3].isEmpty
                if far { if d == 0 { d = 7 } else if d <= 3, let a = on(d, 0, 0), let b = on(d + 7, 0, 0) { return .ask("\(days[week!]) \(a.d) or \(b.d) \(months[b.mo])?") } }; off = d
            } else if s.take("(?:on |this |over )?(?:the )?weekend") != nil { off = (7 - c.component(.weekday, from: now) + 7) % 7; notes.append("I took Saturday") }
            else if s.find("next (?:week|month|year)|agle (?:week|month)") != nil { return .ask("Which day?") }
        }
        if let d = date_, !(1...31).contains(d.d) { return .ask("Which day?") }
        let dated = off != nil || date_ != nil

        // the time
        var h = 0, m = 0, clock = true; let part_ = tonight ? Part.night : nil
        switch time(&s, job: job, day: dated || rule != nil, part: part_, now: W.h, again: rule != nil) {
        case .ask(let q)?: return .ask(q)
        case .at(let a, let b, let k)?: h = a; m = b; clock = k.isEmpty; if !k.isEmpty { notes.append(k) }
        case nil:
            guard dated || rule != nil else { return .none }; if job || rule != nil { return .ask("At what time?") }
            if tonight { guard W.h < 21 else { return .ask("At what time tonight?") }; h = 21; notes.append("No time named, so 9 PM") } else { guard spoken != "today" else { return .ask("At what time today?") }; h = 9; notes.append("No time named, so 9 AM") }; clock = false
        }
        if case .at? = time(&s, job: job, day: true, only: true) { return .ask("Which of the two times? One at a time") }
        let deep = h < 5 && (tonight || s.used.contains { s.norm[$0] == "raat" || s.norm[$0] == "night" })          // "raat ko 2 baje" belongs to the evening before

        if var r = rule { r.h = h; r.m = m; guard var at = next(r, after: now, c) else { return .ask("When exactly?") }; if lead > 0 { let t = h * 60 + m - lead; guard t >= 0 else { return .ask("At what time?") }; r.h = t / 60; r.m = t % 60; at = next(r, after: now, c) ?? at }; return .at(Moment(at: at, rule: r, notes: notes, clock: clock)) }
        // After midnight "tomorrow" may mean the day that has begun.
        if spoken == "tomorrow", W.h < 4, let a = on(0, h, m).flatMap({ date($0, c) }), a > now, let b = on(1, h, m).flatMap({ date($0, c) }) { return .ask("\(days[c.component(.weekday, from: a)]) or \(days[c.component(.weekday, from: b)]) at \(time(h, m))?") }
        var w: Wall
        if let d = date_ { w = Wall(y: d.y ?? W.y, mo: d.mo, d: d.d, h: h, m: m); if d.y == nil, let x = date(w, c), x <= now { if wall(x, c).mo == W.mo, wall(x, c).d == W.d { return .ask("\(time(h, m)) is over today. Which day?") }; w.y += 1; notes.append("That day is over this year, so next year") } else if d.y == nil, d.mo < W.mo { w.y += 1 } }
        else {
            let night = deep && (dated ? !(off == 0 && W.h < 5) : false); guard let x = on((off ?? 0) + (night ? 1 : 0), h, m) else { return .ask("When exactly?") }; w = x; if night, off == 1 { notes.append("The night after tomorrow evening") }
        }
        guard var at = date(w, c) else { return .ask("That day doesn't exist. Which one?") }
        if lead > 0 { at.addTimeInterval(-Double(lead) * 60); w = wall(at, c) }
        if at <= now {
            let t = time(at, c); if now.timeIntervalSince(at) < 60, !dated { return .ask("It is \(t) right now. Now or tomorrow?") }
            if week != nil { at = c.date(byAdding: .day, value: 7, to: at) ?? at; notes.append("\(t) is over today, so next week") }
            else if dated { return .ask("\(t) is over today. Tomorrow at \(t)?") }
            else { guard let x = on(1, w.h, w.m), let d = date(x, c) else { return .ask("When exactly?") }; at = d; if h >= 5 { notes.append(clock ? "\(t) is over today, so tomorrow" : "Today it is over, so tomorrow") } }
            w = wall(at, c); w.h = lead > 0 ? w.h : h; w.m = lead > 0 ? w.m : m
        }
        guard at.timeIntervalSince(now) < 86_400 * 740 else { return .ask("That is over two years away. Which day?") }
        if lead == 0, case let r = wall(at, c), r.h != h || r.m != m { notes.append("The clocks change that night: \(time(h, m)) doesn't exist, so \(time(r.h, r.m))") }
        return .at(Moment(at: at, wall: w, notes: notes, clock: clock, dated: dated))
    }
    private static func month(_ s: String) -> Int { (months.dropFirst().firstIndex { $0.lowercased().hasPrefix(s.prefix(3)) } ?? 1) }

    private enum Time { case at(Int, Int, String), ask(String) }          // the last one: what was assumed, empty when the time was named
    /// The time of day. day: a day or a rhythm was named, so a bare "at 9" means the morning. again: it repeats. only: just whether there is another one.
    private static func time(_ s: inout Scan, job: Bool, day: Bool, part p0: Part? = nil, now: Int = 0, again: Bool = false, only: Bool = false) -> Time? {
        let n = num; var part = p0, h = -1, m = 0, ap = "", exact = false
        func set(_ a: String, _ b: Int, _ c: String = "") { h = value(a) ?? -1; m = b; ap = c }
        let pre = "(?:(?:at|by|around|about|till|until|for|exactly|sharp) )?", post = "(?: (?:sharp|ko|par|pe|tak|ke baad|exactly))?"
        // the part of the day comes first, because "raat ko 2 baje" and "2 in the night" need it
        let half = s.take("\(pre)(aadhi raat|midnight)\(post)") != nil, noon = !half && s.take("\(pre)(?:12 )?noon\(post)") != nil
        if !only, !half, !noon, let x = s.take("(?:early |late )?(?:in the |this |at |by )(?:early |late )?(morning|afternoon|evening|night)") ?? s.take("(?:(?<=• )|(?<=\\d )|^)(?:early |late )?(morning|afternoon|evening|night)") ?? s.take("(?:early |late )?(?:in the |this |at |by )?(?:early |late )?(subah|dopahar|shaam|raat)(?: subah)?(?: (?:ko|mein|me|tak))?") ?? s.take("(?:is |us )(subah|shaam|raat)(?: ko)?") { part = ["morning": .morning, "subah": .morning, "afternoon": .noon, "dopahar": .noon, "evening": .evening, "shaam": .evening][x[1]] ?? .night }
        if half { h = 0; exact = true } else if noon { h = 12; exact = true }
        else if let x = s.take("\(pre)(\\d{1,2}):(\\d\\d)(?: (am|pm))?(?: baje| oclock)?\(post)") { set(x[1], Int(x[2])!, x[3]); exact = x[1].hasPrefix("0") && x[3].isEmpty }
        else if let x = s.take("\(pre)half past (\(n))(?: (am|pm))?") { set(x[1], 30, x[2]) }
        else if let x = s.take("\(pre)(?:a )?(quarter|\(n))(?: minutes?)? (past|to) (\(n))(?: (am|pm))?(?! (?:minute|hour|people|percent))"), x[2] == "past" || x[1] == "quarter" || (value(x[1]) ?? 0) % 5 == 0 { let k = x[1] == "quarter" ? 15 : value(x[1]) ?? 0; set(x[3], k, x[4]); if x[2] == "to" { m = 60 - k; h = h == 1 ? 12 : h - 1 } }
        else if let x = s.take("(saadhe|sava|paune) (\(n))(?: baje)?\(post)") { set(x[2], x[1] == "saadhe" ? 30 : 15); if x[1] == "paune" { m = 45; h = h == 1 ? 12 : h - 1 } }
        else if let x = s.take("(dedh|dhai) baje\(post)") { h = x[1] == "dedh" ? 1 : 2; m = 30 }
        else if let x = s.take("(\(n)) baj(?: ke| kar)? (\(n)) minute\(post)") { set(x[1], value(x[2]) ?? 0) }
        else if let x = s.take("\(pre)(\(n))(?: ([0-5]\\d|fifteen|thirty|forty five))? (am|pm)\(post)") { set(x[1], value(x[2]) ?? 0, x[3]) }
        else if let x = s.take("\(pre)(\(n)) (?:baje|oclock)\(post)") { set(x[1], 0) }
        else if let x = s.take("(?:at|by|around) (?:about |around )?(\(n))(?: ([0-5]\\d|fifteen|thirty|forty five))?(?= •|$| (?:to|that|about|for|on|in|and|please|sharp|i|we|ki|every|or|upload|post|send)(?: |$))(?: sharp)?") { set(x[1], value(x[2]) ?? 0) }
        else if let x = s.take("(?:(?<=• |remind me |dilana )|^)(?:at|by|around) (\(n))(?: ([0-5]\\d|fifteen|thirty|forty five))?(?= \\p{L})(?! (?:\(num)|minute|hour|day|week|month|percent|people|places|different|street)(?: |$))") { set(x[1], value(x[2]) ?? 0) }
        else if !only, part != nil || day, let x = s.take("(?:(?<=• )|^)(\(n))(?: ([0-5]\\d))?(?= *$|(?: •)+ *$)") { set(x[1], value(x[2]) ?? 0) }
        else if !only, s.norm.count - s.used.count == 1, let x = s.take("(\(n))") { set(x[1], 0) }
        if h < 0 {
            guard !only else { return nil }
            if let x = s.take("(?:right )?(before|after|at|during|ke baad|se pehle) (?:the |my )?(lunch|dinner|breakfast)(?: time| break)?") ?? s.take("(lunch|dinner|breakfast|khane)(?: time)? (?:ke |se |ka )?(baad|pehle|time)").map({ [$0[0], $0[2], $0[1]] }) ?? s.take("()(lunch|dinner) ?time") {
                let b = ["before", "pehle"].contains(x[1]), a = ["after", "baad"].contains(x[1]), meal = x[2] == "khane" ? (now < 14 ? "lunch" : "dinner") : x[2]
                let t = meal == "lunch" ? (b ? (12, 30) : a ? (14, 0) : (13, 0)) : meal == "dinner" ? (b ? (19, 30) : a ? (21, 0) : (20, 0)) : (b ? (7, 30) : a ? (10, 0) : (9, 0)); if job { return .ask("At what time exactly?") }
                return .at(t.0, t.1, "I took \(time(t.0, t.1)) for \(b ? "before" : a ? "after" : "") \(meal)".replacingOccurrences(of: "  ", with: " "))
            }
            if s.take("(?:before|at) bed ?time|before (?:bed|sleeping|i sleep)|sone se pehle") != nil { return job ? .ask("At what time exactly?") : .at(22, 0, "I took 10 PM for bedtime") }
            guard let p = part else { return nil }; if job { return .ask("At what time exactly?") }; let t = p == .morning ? 9 : p == .noon ? 15 : p == .evening ? 18 : 21
            if day, p == .night, p0 != nil, now >= 21 { return .ask("At what time tonight?") }; return .at(t, 0, "I took \(time(t, 0)) for the \(p == .morning ? "morning" : p == .noon ? "afternoon" : p == .evening ? "evening" : "night")")
        }
        guard h < 24, m < 60 else { return .ask("Which time is that?") }; if only { return .at(h, m, "") }
        if !ap.isEmpty { if h > 12 { return .at(h, m, "") }; h = h % 12 + (ap == "pm" ? 12 : 0); return .at(h, m, "") }
        if exact || h > 12 || h == 0 { return .at(h, m, "") }
        switch part {
        case .morning?: return .at(h % 12, m, "")
        case .noon?: return .at(h == 11 ? 11 : h % 12 + 12, m, "")
        case .evening?: return .at(h % 12 + 12, m, "")
        case .night?: return .at(h == 12 ? 0 : h < 6 ? h : h + 12, m, "")
        case nil: break
        }
        // Only a number. In the daytime it is clear enough, at the edges of the night it is asked.
        let a = h % 12, b = a + 12, ask = Time.ask("\(time(a, m)) or \(time(b, m))?")
        if day { return h >= 7 && h < 12 ? .at(a, m, "") : h == 12 ? .at(12, m, "") : job || h > 4 && again ? ask : .at(b, m, "") }
        func till(_ x: Int) -> Int { x > now ? x - now : x + 24 - now }; let first = till(a) < till(b) ? a : b
        if (7..<23).contains(first) { return .at(first, m, "") }; return first < 7 && first > 4 || till(first) <= 9 || job ? ask : .at(first == a ? b : a, m, "")
    }
}
