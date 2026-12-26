// Files: finds files by what you remember about them, through the Mac's own search index, and opens, moves or renames them.
// It stays inside your home folder, never touches hidden or system folders, never overwrites, and can undo its last change.
import AppKit
import UniformTypeIdentifiers

enum Files {
    private static var hits: [Int: URL] = [:], count = 0; private static let lock = NSLock()
    /// What was moved, so a whole tidy-up can be taken back. job: the request it belongs to.
    private static var log = Undo.load(Paths.share + "/undo.json"); static var job = ""
    private static func note(_ u: URL, _ t: URL) { lock.lock(); log.note(u, t, job); log.save(Paths.share + "/undo.json"); lock.unlock() }
    static func forget() { lock.lock(); log = Undo(); try? FileManager.default.removeItem(atPath: Paths.share + "/undo.json"); lock.unlock() }
    static let kinds: [String: String] = ["image": "kMDItemContentTypeTree == \"public.image\"", "screenshot": "kMDItemIsScreenCapture == 1", "pdf": "kMDItemContentTypeTree == \"com.adobe.pdf\"", "video": "kMDItemContentTypeTree == \"public.movie\"", "audio": "kMDItemContentTypeTree == \"public.audio\"",
        "document": "(kMDItemContentTypeTree == \"public.composite-content\" || kMDItemContentTypeTree == \"public.text\" || kMDItemContentTypeTree == \"org.openxmlformats.openxml\")", "spreadsheet": "(kMDItemContentTypeTree == \"public.spreadsheet\" || kMDItemFSName == \"*.csv\"c)", "presentation": "kMDItemContentTypeTree == \"public.presentation\"", "folder": "kMDItemContentTypeTree == \"public.folder\""]
    static let times = ["today": 0, "yesterday": 1, "week": 7, "month": 31, "year": 366]
    static func folder(_ n: String) -> URL? {
        let h = FileManager.default.homeDirectoryForCurrentUser, q = n.lowercased().trimmingCharacters(in: .whitespaces)
        for f in ["Downloads", "Desktop", "Documents", "Pictures", "Movies", "Music"] where f.lowercased().hasPrefix(q) || q.hasPrefix(f.lowercased().dropLast()) { return h.appendingPathComponent(f) }; return q == "home" ? h : nil
    }
    /// The question for the search index. Words have to be in the name, or with inside: true in the text.
    static func query(_ words: [String], _ kind: String, _ since: String, inside: Bool = false) -> String {
        var p = words.prefix(6).map { w -> String in let s = w.filter { $0.isLetter || $0.isNumber || "-_.".contains($0) }; return s.isEmpty ? "" : inside ? "(kMDItemTextContent == \"\(s)*\"cdw || kMDItemDisplayName == \"*\(s)*\"cd)" : "kMDItemDisplayName == \"*\(s)*\"cd" }.filter { !$0.isEmpty }
        if let k = kinds[kind] { p.append(k) }; if let d = times[since] { p.append("(kMDItemFSContentChangeDate >= $time.today(-\(d)) || kMDItemDateAdded >= $time.today(-\(d)))") }
        return p.isEmpty ? "kMDItemContentTypeTree == \"public.data\" && kMDItemFSContentChangeDate >= $time.today(-7)" : p.joined(separator: " && ")
    }
    /// Your own files only.
    static func mine(_ p: String) -> Bool {
        let h = NSHomeDirectory(); guard p.hasPrefix(h + "/") else { return false }; let r = String(p.dropFirst(h.count + 1))
        // iCloud Drive, OneDrive, Google Drive and Dropbox live in the Library folder, but what is in them is yours.
        let cloud = ["Library/CloudStorage/", "Library/Mobile Documents/com~apple~CloudDocs/", "Library/Mobile Documents/com~apple~Keynote/", "Library/Mobile Documents/com~apple~Pages/", "Library/Mobile Documents/com~apple~Numbers/"].contains { r.hasPrefix($0) }
        guard cloud || !r.hasPrefix("Library/"), !("/" + r).contains("/."), !r.contains("/node_modules/"), !r.contains(".app/"), !r.contains(".photoslibrary/"), !r.contains(".keychain"), !r.hasSuffix(".pem"), !r.hasSuffix(".p12"), !r.contains(".key/") else { return false }
        return !r.hasSuffix(".key") || cloud || keynote(p)
    }
    /// Keynote files and private keys both end in .key. A Keynote file is a zip or a folder, so its first two letters tell them apart.
    private static func keynote(_ p: String) -> Bool {
        var d: ObjCBool = false; guard FileManager.default.fileExists(atPath: p, isDirectory: &d) else { return false }; if d.boolValue { return true }
        guard let f = FileHandle(forReadingAtPath: p) else { return false }; defer { try? f.close() }; return (try? f.read(upToCount: 2)) == Data([0x50, 0x4B])
    }
    private static func mdfind(_ q: String, _ at: URL?) -> [String] {
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind"); p.arguments = ["-onlyin", (at ?? FileManager.default.homeDirectoryForCurrentUser).path, q]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; guard (try? p.run()) != nil else { return [] }
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }; DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: stop); let d = o.fileHandleForReading.readDataToEndOfFile(); stop.cancel(); return String(decoding: d, as: UTF8.self).split(separator: "\n").map(String.init).filter(mine)
    }
    private static func date(_ u: URL) -> Date { let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .addedToDirectoryDateKey]); return max(v?.contentModificationDate ?? .distantPast, v?.addedToDirectoryDate ?? .distantPast) }
    /// Not on the main thread. The newest first, with a number for each.
    static func find(_ words: String, kind: String, since: String, at: String) -> String {
        let w = words.split(whereSeparator: { " ,".contains($0) }).map(String.init), f = at.isEmpty || at == "any" ? nil : folder(at); var l = mdfind(query(w, kind, since), f)
        if l.isEmpty, !w.isEmpty { l = mdfind(query(w, kind, since, inside: true), f) }; if l.isEmpty, w.count > 1 { l = mdfind(query([w.max { $0.count < $1.count }!], kind, since), f) }
        if let f, l.isEmpty || w.isEmpty { l += ((try? FileManager.default.contentsOfDirectory(at: f, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).filter { u in !l.contains(u.path) && w.allSatisfy { u.lastPathComponent.localizedCaseInsensitiveContains($0) } && fits(u, kind) && (times[since].map { date(u) > Calendar.current.startOfDay(for: Date()).addingTimeInterval(-86400 * Double($0)) } ?? true) }.map(\.path) }          // brand new files aren't in the index yet
        let s = l.prefix(800).map { URL(fileURLWithPath: $0) }.map { ($0, date($0)) }.sorted { $0.1 > $1.1 }.prefix(12); guard !s.isEmpty else { return "No file fits. Try fewer or other words, another kind, or a longer time." }
        lock.lock(); defer { lock.unlock() }; if count > 900 { count = 0; hits = [:] }
        return (l.count > 12 ? "The newest 12 of \(l.count):\n" : "") + s.map { u, d in count += 1; hits[count] = u; return "f\(count) \(line(u, d))" }.joined(separator: "\n")
    }
    /// "My latest video": the app's own search, with nothing of the model in it. Only the kind and the folder you said.
    static func newest(_ ends: Set<String>, _ said: String) -> [String] {
        guard let k = ends.contains("mp4") ? "video" : ends.contains("png") ? "image" : ends == ["pdf"] ? "pdf" : nil else { return [] }; let f = ["desktop", "downloads", "documents", "movies", "pictures"].first { said.contains($0) }.flatMap(folder)
        return mdfind(query([], k, "month"), f).prefix(800).map { URL(fileURLWithPath: $0) }.map { ($0, date($0)) }.sorted { $0.1 > $1.1 }.prefix(3).map(\.0.path)
    }
    private static func fits(_ u: URL, _ kind: String) -> Bool {
        guard let t = (try? u.resourceValues(forKeys: [.contentTypeKey]))?.contentType else { return kind.isEmpty || kind == "any" }
        switch kind { case "image": return t.conforms(to: .image); case "screenshot": return t.conforms(to: .image) && u.lastPathComponent.lowercased().contains("screen"); case "pdf": return t.conforms(to: .pdf); case "video": return t.conforms(to: .movie); case "audio": return t.conforms(to: .audio); case "folder": return t.conforms(to: .folder)
        case "spreadsheet": return t.conforms(to: .spreadsheet) || u.pathExtension.lowercased() == "csv"; case "presentation": return t.conforms(to: .presentation); case "document": return t.conforms(to: .text) || t.conforms(to: .compositeContent); default: return true }
    }
    private static func line(_ u: URL, _ d: Date) -> String {
        let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]), c = Calendar.current, t = d.formatted(date: .omitted, time: .shortened), day = c.isDateInToday(d) ? "today " + t : c.isDateInYesterday(d) ? "yesterday " + t : d.formatted(date: .abbreviated, time: .omitted)
        let where_ = u.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory() + "/", with: "").replacingOccurrences(of: "Library/Mobile Documents/com~apple~", with: "iCloud ").replacingOccurrences(of: "iCloud CloudDocs", with: "iCloud Drive").replacingOccurrences(of: "Library/CloudStorage/", with: ""); return "“\(u.lastPathComponent)”" + (v?.isDirectory == true ? ", folder" : "") + ", in \(where_.isEmpty ? "home" : where_), \(day)" + (v?.fileSize.map { $0 > 0 ? ", " + ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) : "" } ?? "")
    }
    /// The file that was copied last, or whose path was typed into a file chooser: it is about to be given to somebody.
    static var given: (url: URL, copy: Int)?
    static func url(_ n: Int) -> URL? { lock.lock(); defer { lock.unlock() }; return hits[n].flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } }

    // MARK: doing something with one

    static let actions = ["open", "show", "copy", "move", "rename", "trash", "undo"]
    /// Files that run or install something.
    static func runs(_ u: URL) -> Bool { ["app", "command", "sh", "zsh", "bash", "tool", "pkg", "mpkg", "dmg", "iso", "scpt", "scptd", "applescript", "workflow", "action", "jar", "terminal", "py", "rb", "pl", "js", "mobileconfig", "webloc", "url", "inetloc"].contains(u.pathExtension.lowercased()) || (try? u.resourceValues(forKeys: [.isExecutableKey, .isRegularFileKey])).map { $0.isExecutable == true && $0.isRegularFile == true && u.pathExtension.isEmpty } == true }
    static func guardian(_ what: String, _ u: URL) -> Guard.Say { what == "open" && runs(u) ? .ask("Open “\(u.lastPathComponent)”? It can run or install something.", .trust) : .fine }
    /// Not on the main thread. Returns what is true now, or what went wrong.
    static func act(_ what: String, _ u: URL?, to: String) -> (ok: Bool, say: String) {
        let m = FileManager.default
        if what == "undo" { lock.lock(); defer { lock.unlock() }; let r = log.back(job); log.save(Paths.share + "/undo.json"); return r }
        guard let u, mine(u.path) else { return (false, "That file isn't there any more. Search again.") }; let n = u.lastPathComponent
        func put(_ t: URL, _ say: String) -> (Bool, String) {
            guard !m.fileExists(atPath: t.path) else { return (false, "There is already something called “\(t.lastPathComponent)” there. Nothing was changed.") }
            do { try m.moveItem(at: u, to: t) } catch { return (false, "That didn't work: \(error.localizedDescription)") }; lock.lock(); for (k, v) in hits where v == u { hits[k] = t }; lock.unlock()
            note(u, t); return (true, say)
        }
        switch what {
        case "open": return DispatchQueue.main.sync { NSWorkspace.shared.open(u) } ? (true, "Opened “\(n)”.") : (false, "No app here opens “\(n)”.")
        case "show": DispatchQueue.main.sync { NSWorkspace.shared.activateFileViewerSelecting([u]) }; return (true, "“\(n)” is selected in Finder.")
        case "copy": DispatchQueue.main.sync { let b = NSPasteboard.general; b.clearContents(); b.writeObjects([u as NSURL]); given = (u, b.changeCount) }; return (true, "“\(n)” is copied. Command V puts it in a folder, a chat or a mail. In an open file chooser: cmd+shift+g, then type \(u.path.hasPrefix(NSHomeDirectory() + "/") ? "~" + u.path.dropFirst(NSHomeDirectory().count) : u.path), return, return.")
        case "move":
            let d = folder(to) ?? Int(to.drop { !$0.isNumber }).flatMap(url) ?? mdfind("kMDItemContentTypeTree == \"public.folder\" && kMDItemDisplayName == \"\(to.filter { $0 != "\"" && $0 != "\\" })\"cd", nil).first.map { URL(fileURLWithPath: $0) }
            guard let d, (try? d.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return (false, "I don't know the folder “\(to)”. Find it first, then give its number.") }; return put(d.appendingPathComponent(n), "Moved “\(n)” to \(d.lastPathComponent).")
        case "rename":
            var t = to.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-"); guard !t.isEmpty, !t.hasPrefix(".") else { return (false, "It needs a new name.") }; if !u.pathExtension.isEmpty, (t as NSString).pathExtension.lowercased() != u.pathExtension.lowercased() { t += "." + u.pathExtension }
            return put(u.deletingLastPathComponent().appendingPathComponent(t), "It is called “\(t)” now.")
        case "trash":
            var r: NSURL?; do { try m.trashItem(at: u, resultingItemURL: &r) } catch { return (false, "That didn't work: \(error.localizedDescription)") }
            if let t = r as URL? { note(u, t) }; return (true, "“\(n)” is in the Trash. Undo brings it back.")
        default: return (false, "I can open, show, copy, move, rename, trash or undo.")
        }
    }
}

/// Weather, the time elsewhere and currencies, asked directly because that takes a second instead of eight.
/// Weather and places come from Open-Meteo, rates from ExchangeRate-API. They only get the name of the place or the currency.
enum Facts {
    private static let net: URLSession = { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 6; c.httpCookieStorage = nil; c.urlCache = nil; return URLSession(configuration: c) }()
    private static func json(_ u: String) async -> [String: Any]? { guard let x = URL(string: u), let (d, _) = try? await net.data(from: x) else { return nil }; return try? JSONSerialization.jsonObject(with: d) as? [String: Any] }
    private static func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
    private static func place(_ n: String) async -> [String: Any]? { (await json("https://geocoding-api.open-meteo.com/v1/search?count=1&language=en&format=json&name=" + q(String(n.prefix(60)))))?["results"].flatMap { ($0 as? [[String: Any]])?.first } }
    static func sky(_ c: Int) -> String { switch c { case 0: return "clear"; case 1: return "mostly clear"; case 2: return "partly cloudy"; case 3: return "cloudy"; case 45, 48: return "fog"; case 51...57: return "drizzle"; case 61...67: return "rain"; case 71...77, 85, 86: return "snow"; case 80...82: return "showers"; case 95...99: return "thunderstorms"; default: return "" } }
    static func get(_ what: String, _ of: String) async -> String {
        func n(_ v: Any?) -> String { (v as? NSNumber).map { String(Int($0.doubleValue.rounded())) } ?? "?" }
        switch what {
        case "weather":
            // Without a place: where this Mac's clock is set.
            guard let p = await place(of.isEmpty ? TimeZone.current.identifier.components(separatedBy: "/").last!.replacingOccurrences(of: "_", with: " ") : of), let la = p["latitude"] as? Double, let lo = p["longitude"] as? Double else { return "That place wasn't found." }
            guard let w = await json("https://api.open-meteo.com/v1/forecast?latitude=\(la)&longitude=\(lo)&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code&timezone=auto&forecast_days=4"), let c = w["current"] as? [String: Any], let d = w["daily"] as? [String: Any] else { return "The weather service didn't answer." }
            let days = d["time"] as? [String] ?? [], hi = d["temperature_2m_max"] as? [Any] ?? [], lw = d["temperature_2m_min"] as? [Any] ?? [], r = d["precipitation_probability_max"] as? [Any] ?? [], k = d["weather_code"] as? [NSNumber] ?? []
            return "\(p["name"] as? String ?? of), now: \(n(c["temperature_2m"]))°C, feels like \(n(c["apparent_temperature"]))°C, \(sky((c["weather_code"] as? NSNumber)?.intValue ?? -1)), humidity \(n(c["relative_humidity_2m"]))%, wind \(n(c["wind_speed_10m"])) km/h\n" + days.indices.map { i in "\(days[i]): \(n(lw[i])) to \(n(hi[i]))°C, \(i < k.count ? sky(k[i].intValue) : ""), rain chance \(i < r.count ? n(r[i]) : "?")%" }.joined(separator: "\n")
        case "time":
            guard let p = await place(of), let z = (p["timezone"] as? String).flatMap({ TimeZone(identifier: $0) }) else { return "That place wasn't found." }; let f = DateFormatter(); f.timeZone = z; f.dateFormat = "h:mm a, EEEE d MMMM"; return "In \(p["name"] as? String ?? of) it is \(f.string(from: Date()))."
        case "money":
            // "100 USD to INR", "euro to rupees"
            let names = ["dollar": "USD", "dollars": "USD", "rupee": "INR", "rupees": "INR", "euro": "EUR", "euros": "EUR", "pound": "GBP", "pounds": "GBP", "yen": "JPY", "dirham": "AED", "dirhams": "AED", "$": "USD", "₹": "INR", "€": "EUR", "£": "GBP"], t = of.replacingOccurrences(of: "([$₹€£])", with: " $1 ", options: .regularExpression).replacingOccurrences(of: ",", with: "").split(separator: " ").map(String.init)
            let l = t.compactMap { w in names[w.lowercased()] ?? (w.count == 3 && w.allSatisfy(\.isLetter) && w.lowercased() != "how" ? w.uppercased() : nil) }, a = t.compactMap(Double.init).first ?? 1; guard let from = l.first else { return "Say it like 100 USD to INR." }; let to = l.count > 1 ? l[1] : from == "INR" ? "USD" : "INR"
            guard let j = await json("https://open.er-api.com/v6/latest/" + q(from)), let r = (j["rates"] as? [String: Any])?[to] as? NSNumber else { return "No rate for that." }; let v = a * r.doubleValue
            return "\(a.formatted()) \(from) = \(v.formatted(.number.precision(.fractionLength(v < 1 ? 4 : 2)))) \(to) (1 \(from) = \(r.doubleValue.formatted(.number.precision(.fractionLength(r.doubleValue < 1 ? 4 : 2)))) \(to), rate of \((j["time_last_update_utc"] as? String ?? "").prefix(16)))"
        default: return "what has to be weather, time or money."
        }
    }
}
