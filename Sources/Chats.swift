// Chats: every Claude Code chat on this Mac, what it is doing now, and a way to ask Claude something.
import AppKit
import SwiftUI
import Carbon

enum ChatState: Int { case needs = 0, working, done, idle }

struct Chat: Identifiable, Equatable {
    let id: String
    var title: String, account: String, state: ChatState, since: Date, note = "", model = "", live = true, host = "", pid: Int32 = 0
    var transcript: String?
}

final class ChatStore: ObservableObject {
    static let shared = ChatStore()
    @Published private(set) var chats: [Chat] = []
    var onNeeds: ((Chat) -> Void)?, onDone: ((Chat, TimeInterval) -> Void)?
    /// True while a page shows chats, so details are only read when someone is looking.
    private var watchers = 0
    var watching: Bool { watchers > 0 }
    /// Counted, because one page can appear before the last one has gone.
    func watch(_ on: Bool) { watchers = max(0, watchers + (on ? 1 : -1)); if on { refresh() } }

    private struct Mark { var needs: Bool, t: Double, text: String }
    /// Chats you swiped away, and the state they were in. They come back when that state changes.
    private var hidden: [String: ChatState] = [:]
    @Published var over: String?                        // the row under the pointer
    @Published var slide: (id: String, x: CGFloat)?     // a row being swiped
    static let fresh = 15 * 60.0                        // a finished chat is only news for this long
    private var marks: [String: Mark] = [:], started: [String: Double] = [:], transcripts: [String: String] = [:]
    private let events = Paths.share + "/alerts.jsonl"
    private var offset: UInt64 = 0, watch: FileWatch?, tick: Timer?, n = 0
    private let queue = DispatchQueue(label: "blinkline.chats", qos: .userInitiated)

    var working: [Chat] { chats.filter { $0.state == .working } }
    var needing: [Chat] { chats.filter { $0.state == .needs } }
    var finished: [Chat] { chats.filter { $0.state == .done } }

    private var begun = false
    func start() {
        guard AccountStore.shared.on, !begun else { return }; begun = true
        if !Paths.exists(events) { FileManager.default.createFile(atPath: events, contents: nil) }
        else { _ = truncate(events, 0) }          // from before the start: old news
        offset = 0
        watch = FileWatch(events) { [weak self] in self?.poll() }
        tick = every(2, tolerance: 0.5) { [weak self] in
            guard let self else { return }
            self.n += 1; if self.watching || self.n % 3 == 0 { self.refresh() }
        }
        refresh()
    }

    // MARK: who owns a chat

    private struct Card { var id: String, title: String, account: String, model: String, note: String, last: Double, seen: Double, host: String }
    private static var cards: [String: (Double, Card)] = [:]
    private static let lock = NSLock()
    /// All chats known to the Claude apps, read once and again only when their file changes.
    private static func known() -> [String: Card] {
        lock.lock(); defer { lock.unlock() }
        var out: [String: Card] = [:]; let fm = FileManager.default
        for a in Account.all { for p in a.profiles {
            let root = Paths.home + "/Library/Application Support/\(p)/claude-code-sessions"
            guard let e = fm.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            for case let u as URL in e where u.pathExtension == "json" && u.lastPathComponent.hasPrefix("local_") {
                let m = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate?.timeIntervalSince1970) ?? 0
                var c: Card
                if let old = cards[u.path], old.0 == m { c = old.1 }
                else {
                    guard let d = fm.contents(atPath: u.path), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let id = j["cliSessionId"] as? String else { continue }
                    c = Card(id: id, title: j["title"] as? String ?? "Untitled", account: a.name, model: TokenStore.family(j["model"] as? String ?? ""),
                             note: (j["turnWrapUp"] as? [String: Any])?["description"] as? String ?? "", last: ((j["lastActivityAt"] as? NSNumber)?.doubleValue ?? 0) / 1000, seen: (j["lastFocusedAt"] as? NSNumber)?.doubleValue ?? 0, host: j["sessionId"] as? String ?? u.deletingPathExtension().lastPathComponent)
                    cards[u.path] = (m, c)
                }
                if let o = out[c.id], o.last > c.last { continue }     // the same chat can exist in an old and a new profile
                out[c.id] = c
            }
        } }
        return out
    }
    /// The chat that is open in this account's Claude window: the one looked at last.
    static func onScreen(_ account: String) -> String? { known().values.filter { $0.account == account }.max { $0.seen < $1.seen }?.id }
    static func owners() -> [String: String] { known().mapValues(\.account) }

    // MARK: events from the Claude Code hook

    private func poll() {
        guard let h = FileHandle(forReadingAtPath: events) else { return }
        defer { try? h.close() }
        let size = h.seekToEndOfFile()
        if size < offset { offset = 0 }
        guard size > offset else { return }
        h.seek(toFileOffset: offset); let d = h.readDataToEndOfFile(); offset = size
        for l in d.split(separator: 10) { handle(Data(l)) }
        // What is read isn't needed any more. When something new came in this moment, the next round takes care of it.
        if let w = FileHandle(forWritingAtPath: events) { if w.seekToEndOfFile() == size { w.truncateFile(atOffset: 0); offset = 0 }; try? w.close() }
        refresh()
    }
    private func handle(_ line: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let d = o["d"] as? [String: Any],
              let sid = d["session_id"] as? String, let ev = d["hook_event_name"] as? String else { return }
        let t = (o["t"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970
        if let p = d["transcript_path"] as? String { transcripts[sid] = p }
        switch ev {
        case "UserPromptSubmit": marks[sid] = nil; if started[sid] == nil { started[sid] = t }
        case "Notification":
            let m = d["message"] as? String ?? ""
            if m.lowercased().contains("waiting for your input") { return }        // a reminder about something already shown
            let told = early.removeValue(forKey: sid).map { t - $0 < 20 } ?? false      // already shown when it was asked
            if told, d["notification_type"] as? String == "permission_prompt" { marks[sid]?.text = m; return }
            marks[sid] = Mark(needs: true, t: t, text: m); announce(sid, needs: true, took: 0)
        case "Stop":
            let took = started[sid].map { t - $0 } ?? 0; started[sid] = nil
            marks[sid] = Mark(needs: false, t: t, text: ChatStore.plain(d["last_assistant_message"] as? String ?? ""))
            announce(sid, needs: false, took: took)
        default: break
        }
    }
    /// Claude's log shows a question the moment it is asked. Its usual alert only follows about 6 seconds later.
    private var early: [String: Double] = [:]
    func asked(_ host: String, _ tool: String) {
        queue.async { [self] in
            guard let c = ChatStore.known().values.first(where: { $0.host == host }) else { return }
            DispatchQueue.main.async {
                let now = Date().timeIntervalSince1970; if now - (self.early[c.id] ?? 0) < 2 { return }
                // Already looking at it? Then the later alert is soon enough.
                if let f = NSWorkspace.shared.frontmostApplication, f.bundleIdentifier?.hasPrefix("com.anthropic.claudefordesktop") == true, ChatStore.front(f.processIdentifier) == c.account, ChatStore.onScreen(c.account) == c.id { return }
                self.early[c.id] = now; self.marks[c.id] = Mark(needs: true, t: now, text: "Claude needs your permission to use " + (tool.hasPrefix("mcp__") ? "a connected app" : tool))
                self.announce(c.id, needs: true, took: 0); self.refresh()
            }
        }
    }
    private func announce(_ sid: String, needs: Bool, took: TimeInterval) {
        if let m = marks[sid], Date().timeIntervalSince1970 - m.t > 60 { return }          // old news, for example after the Mac slept
        hidden[sid] = nil
        queue.async { [self] in
            // Chats started in a terminal aren't in the Claude app's own list, so read those from the running session.
            let r = ChatStore.running(sid)
            guard let c = ChatStore.known()[sid] ?? r.map({ Card(id: sid, title: $0.name, account: Account.first.name, model: "", note: "", last: 0, seen: 0, host: "") }) else { return }
            DispatchQueue.main.async {
                let m = self.marks[sid]
                let chat = Chat(id: sid, title: c.title, account: c.account, state: needs ? .needs : .done, since: Date(), note: m?.text ?? "", model: c.model, host: c.host, pid: r?.pid ?? 0)
                needs ? self.onNeeds?(chat) : self.onDone?(chat, took)
            }
        }
    }
    /// Markdown down to one readable line.
    static func plain(_ s: String) -> String {
        var t = s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty && !$0.hasPrefix("```") && !$0.hasPrefix("|") } ?? ""
        t = t.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"[*_`#>]+"#, with: "", options: .regularExpression)
        return String(t.trimmingCharacters(in: .whitespaces).prefix(180))
    }

    // MARK: the list

    func refresh() {
        let now = Date().timeIntervalSince1970
        self.marks = self.marks.filter { $0.value.needs ? now - $0.value.t < 12 * 3600 : now - $0.value.t < ChatStore.fresh }
        let marks = self.marks, started = self.started, paths = transcripts, detail = watching
        queue.async { [self] in
            let fm = FileManager.default, dir = Paths.home + "/.claude/sessions", cards = ChatStore.known()
            var out: [Chat] = [], seen = Set<String>()
            for f in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".json") {
                guard let d = fm.contents(atPath: dir + "/" + f), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let sid = o["sessionId"] as? String,
                      let pid = (o["pid"] as? NSNumber)?.int32Value, kill(pid, 0) == 0, !seen.contains(sid) else { continue }
                seen.insert(sid)
                let c = cards[sid], st = o["status"] as? String ?? "idle", m = marks[sid]
                let t = ((o["statusUpdatedAt"] as? NSNumber)?.doubleValue ?? 0) / 1000
                var chat = Chat(id: sid, title: c?.title ?? o["name"] as? String ?? "Chat", account: c?.account ?? Account.first.name, state: .idle,
                                since: Date(timeIntervalSince1970: t), note: c?.note ?? "", model: c?.model ?? "", host: c?.host ?? o["hostSessionId"] as? String ?? "", pid: pid, transcript: paths[sid])
                // Once the chat writes again after asking, the question has been answered.
                let wrote = (paths[sid].flatMap { try? fm.attributesOfItem(atPath: $0)[.modificationDate] as? Date })?.timeIntervalSince1970 ?? 0
                if let m, m.needs, wrote < m.t + 5 { chat.state = .needs; chat.since = Date(timeIntervalSince1970: m.t); chat.note = m.text }
                else if st == "busy" { chat.state = .working; if let s = started[sid] { chat.since = Date(timeIntervalSince1970: s) } }
                else if st == "waiting" { chat.state = .needs; chat.note = o["waitingFor"] as? String ?? "Waiting for you" }
                else if let m, !m.needs, (c?.seen ?? 0) / 1000 < m.t + 1 { chat.state = .done; chat.since = Date(timeIntervalSince1970: m.t); if !m.text.isEmpty { chat.note = m.text } }
                if chat.state == .working {
                    chat.note = ""
                    if detail { chat.note = ChatStore.activity(chat.transcript ?? ChatStore.find(sid)) ?? "Thinking" }
                }
                out.append(chat)
            }
            out.removeAll { $0.state == .idle }                 // live only: working, needs you, or just finished
            out.sort { ($0.state.rawValue, $0.live ? 0 : 1, -$0.since.timeIntervalSince1970) < ($1.state.rawValue, $1.live ? 0 : 1, -$1.since.timeIntervalSince1970) }
            DispatchQueue.main.async {
                for (id, was) in self.hidden where out.first(where: { $0.id == id })?.state != was { self.hidden[id] = nil }
                let list = out.filter { self.hidden[$0.id] == nil }
                if self.chats != list { withAnimation(Move.soft) { self.chats = list } }
            }
        }
    }
    private static var found: [String: String] = [:]
    private static func find(_ sid: String) -> String? {
        if let f = found[sid] { return f }
        let root = Paths.home + "/.claude/projects"
        for d in (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [] {
            let p = "\(root)/\(d)/\(sid).jsonl"; if Paths.exists(p) { found[sid] = p; return p }
        }
        return nil
    }
    /// What a busy chat is doing right now, from the last few kilobytes of its log.
    private static func activity(_ path: String?) -> String? {
        guard let path, let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let end = h.seekToEndOfFile(); h.seek(toFileOffset: end > 90_000 ? end - 90_000 : 0)
        for l in h.readDataToEndOfFile().split(separator: 10).reversed() {
            guard let j = try? JSONSerialization.jsonObject(with: l) as? [String: Any], j["type"] as? String == "assistant",
                  let c = (j["message"] as? [String: Any])?["content"] as? [[String: Any]], let b = c.last else { continue }
            guard b["type"] as? String == "tool_use", let name = b["name"] as? String else { return b["type"] as? String == "text" ? "Writing" : "Thinking" }
            let i = b["input"] as? [String: Any] ?? [:], file = ((i["file_path"] as? String ?? "") as NSString).lastPathComponent
            switch name {
            case "Bash": return i["description"] as? String ?? "Running a command"
            case "Read": return "Reading \(file)"
            case "Edit", "Write", "NotebookEdit": return "Editing \(file)"
            case "Grep", "Glob": return "Searching files"
            case "WebSearch", "WebFetch": return "Searching the web"
            case "Agent", "Task": return "Working with a helper: " + (i["description"] as? String ?? "")
            default: return "Using " + (name.components(separatedBy: "__").last ?? name).replacingOccurrences(of: "_", with: " ")
            }
        }
        return nil
    }

    // MARK: actions

    func seen(_ c: Chat) { marks[c.id] = nil; refresh() }
    /// Takes a chat off the list. It returns by itself when something new happens in it.
    func remove(_ c: Chat) {
        if c.state == .done { marks[c.id] = nil } else { hidden[c.id] = c.state }
        haptic(); withAnimation(Move.tab) { chats.removeAll { $0.id == c.id }; slide = nil }
    }
    func removeAll() { chats.filter { $0.state != .working }.forEach { marks[$0.id] = nil; hidden[$0.id] = $0.state }; haptic(); withAnimation(Move.tab) { chats.removeAll { $0.state != .working } } }
    /// Two-finger swipe on a row: it follows the fingers and leaves when pulled far enough.
    func pull(_ dx: CGFloat, ended: Bool) -> Bool {
        guard let id = slide?.id ?? over, let c = chats.first(where: { $0.id == id }) else { return false }
        let x = (slide?.x ?? 0) + dx
        if !ended { slide = (id, x); return true }
        if abs(x) > 90 { withAnimation(.easeOut(duration: 0.16)) { slide = (id, x < 0 ? -700 : 700) }; after(0.14) { self.remove(c) } } else { withAnimation(Move.pop) { slide = nil } }
        return true
    }
    /// Opens this exact chat in the Claude app of its account, starting that app first if it is closed.
    func open(_ c: Chat) {
        seen(c); let host = ChatStore.known()[c.id]?.host ?? c.host
        if host.isEmpty, let r = ChatStore.window(of: c.pid) { ChatStore.front(r); return }
        ChatStore.go(to: host, Account.named(c.account))
    }
    /// The app a chat runs in when it isn't the Claude app: Terminal, iTerm, VS Code and so on.
    static func window(of pid: Int32) -> NSRunningApplication? {
        var p = pid
        for _ in 0..<14 where p > 1 {
            if let r = NSRunningApplication(processIdentifier: p), r.activationPolicy == .regular { return r }
            var i = kinfo_proc(), n = MemoryLayout<kinfo_proc>.stride, mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, p]
            guard sysctl(&mib, 4, &i, &n, nil, 0) == 0, n > 0 else { return nil }; p = i.kp_eproc.e_ppid
        }
        return nil
    }
    private static func running(_ sid: String) -> (name: String, pid: Int32)? {
        let dir = Paths.home + "/.claude/sessions"
        for f in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".json") {
            guard let d = FileManager.default.contents(atPath: dir + "/" + f), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], o["sessionId"] as? String == sid else { continue }
            return (o["name"] as? String ?? ((o["cwd"] as? String ?? "Chat") as NSString).lastPathComponent, (o["pid"] as? NSNumber)?.int32Value ?? 0)
        }
        return nil
    }
    static func go(to host: String, _ a: Account) {
        if let r = process(of: a) { link(host, r); front(r); return }
        guard let app = a.appURL else { ControlStore.shared.say("I can't find the Claude app for \(a.name)"); return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        func wait(_ n: Int) { after(0.5) { if let r = process(of: a) { after(3) { link(host, r); front(r) } } else if n > 0 { wait(n - 1) } } }
        wait(50)
    }
    /// macOS only lets the active app hand over the front spot, and the notch is never active. So it steps forward for a moment and passes it on.
    static func front(_ r: NSRunningApplication) {
        r.unhide(); NSApp.activate(ignoringOtherApps: true); r.activate(from: .current, options: [.activateAllWindows])
        after(0.45) {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier != r.processIdentifier else { return }
            sh("osascript -e 'tell application \"System Events\" to set frontmost of (first process whose unix id is \(r.processIdentifier)) to true'")
        }
    }
    /// The running Claude app of an account. Copies share one app ID, so they are told apart by the profile folder they use.
    static func process(of a: Account) -> NSRunningApplication? {
        let all = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier?.hasPrefix("com.anthropic.claudefordesktop") == true && $0.activationPolicy == .regular }
        return all.first { r in a.profiles.contains { uses(Int(r.processIdentifier), $0) } }
            ?? (a.profiles.contains("Claude") ? all.first { r in !Account.all.contains { o in o != a && o.profiles.contains { uses(Int(r.processIdentifier), $0) } } } : nil)
    }
    /// Hands Claude's own "continue this chat" link to that one process. Opening the link the usual way lets macOS
    /// pick between the copies, and it often picks the wrong account, which then says the session was not found.
    static func link(_ host: String, _ r: NSRunningApplication) {
        guard host.range(of: "^local_[0-9a-fA-F-]{36}$", options: .regularExpression) != nil else { return }
        let e = NSAppleEventDescriptor(eventClass: AEEventClass(kInternetEventClass), eventID: AEEventID(kAEGetURL), targetDescriptor: NSAppleEventDescriptor(processIdentifier: r.processIdentifier),
                                       returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        e.setParam(NSAppleEventDescriptor(string: "claude://code/continue?session=\(host)"), forKeyword: AEKeyword(keyDirectObject))
        do { _ = try e.sendEvent(options: [.noReply], timeout: 3) } catch { NSLog("blinkline: couldn't hand over the chat link: \(error)") }
    }
    /// The chat this account had open last.
    static func lastHost(of a: Account) -> String? { let id = onScreen(a.name); return id.flatMap { known()[$0]?.host }.flatMap { $0.isEmpty ? nil : $0 } }
    static func owner(ofHost h: String) -> Account? { known().values.first { $0.host == h }.map { Account.named($0.account) } }
    /// Which account the Claude app with this process id is signed in to.
    static func front(_ pid: Int32) -> String? {
        Account.all.first { a in a.app != "/Applications/Claude.app" && a.profiles.contains { uses(Int(pid), $0) } }?.name ?? Account.all.first { $0.app == "/Applications/Claude.app" }?.name
    }
    private static func uses(_ pid: Int, _ profile: String) -> Bool {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, Int32(pid)], size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return false }
        var buf = Data(count: size)
        guard buf.withUnsafeMutableBytes({ sysctl(&mib, 3, $0.baseAddress, &size, nil, 0) }) == 0 else { return false }
        return buf.prefix(size).range(of: Data("/Application Support/\(profile)\0".utf8)) != nil
    }
}

/// macOS sends a click on a Claude notification to whichever copy of Claude it likes, because the copies share an app ID.
/// When the wrong one gets it, it opens a "session not found" page and notes that in its log. This spots it and
/// takes you to the chat in the right app. If Claude's log ever changes, nothing breaks: clicks just behave as before.
final class Reroute {
    static let shared = Reroute()
    private let file = ProcessInfo.processInfo.environment["BLINKLINE_CLAUDE_LOG"] ?? Paths.home + "/Library/Logs/Claude/main.log"      // the variable is for testing
    private var watch: FileWatch?, offset: UInt64 = 0, focus: (String, Date)?, rest = Data()
    private let queue = DispatchQueue(label: "blinkline.reroute", qos: .userInitiated)
    func start() {
        guard watch == nil, Paths.exists(file) else { return }
        offset = size; watch = FileWatch(file) { [weak self] in self?.queue.async { self?.read() } }
    }
    private var size: UInt64 { (try? FileManager.default.attributesOfItem(atPath: file)[.size] as? UInt64) ?? 0 }
    private func read() {
        let now = size; if now < offset { offset = 0; rest = Data() }        // the log started a new file
        guard now > offset, let h = FileHandle(forReadingAtPath: file) else { return }
        defer { try? h.close() }
        if now - offset > 400_000 { offset = now - 400_000; rest = Data() }
        h.seek(toFileOffset: offset); let d = h.readDataToEndOfFile(); offset += UInt64(d.count); rest.append(d)
        guard let nl = rest.lastIndex(of: 10) else { return }
        for l in rest[rest.startIndex...nl].split(separator: 10) {
            let t = String(decoding: l.prefix(400), as: UTF8.self)
            if let q = Reroute.ask(t) { asks[q.0] = Date(); ChatStore.shared.asked(q.0, q.1) }
            else if Account.all.count > 1, let s = Reroute.step(t, &focus) { send(s) }
        }
        rest = Data(rest[rest.index(after: nl)...])
    }
    /// Returns a chat id when a chat was just opened somewhere that doesn't have it. Fires once per click.
    static func step(_ line: String, _ focus: inout (String, Date)?) -> String? {
        guard let r = line.range(of: "local_[0-9a-fA-F-]{36}", options: .regularExpression) else { return nil }
        let id = String(line[r])
        if line.contains("setFocusedSession: sessionId=") { focus = (id, Date()); return nil }
        guard line.contains("not found after session load"), let f = focus, f.0 == id, Date().timeIntervalSince(f.1) < 5 else { return nil }
        focus = nil; return id
    }
    /// The chat and the tool, when Claude has just asked for permission.
    static func ask(_ line: String) -> (String, String)? {
        guard line.contains("Emitted tool permission request"), let r = line.range(of: "local_[0-9a-fA-F-]{36}", options: .regularExpression),
              let a = line.range(of: " for "), let b = line.range(of: " in session "), a.upperBound < b.lowerBound else { return nil }
        return (String(line[r]), String(line[a.upperBound..<b.lowerBound]))
    }
    private var asks: [String: Date] = [:], jumped: [String: Date] = [:], healed: (String, Date)?
    private func send(_ host: String) {
        if let h = healed, h.0 == host, Date().timeIntervalSince(h.1) < 10 { return }         // never go round in circles
        guard let a = ChatStore.owner(ofHost: host) else { return }
        // The same missing chat again without a new question: the app was only left on that page. Then stay where you are.
        let again = jumped[host].map { j in Date().timeIntervalSince(j) < 3 * 3600 && (asks[host] ?? .distantPast) < j } ?? false
        DispatchQueue.main.async { [self] in
            // Put the app that took the click back on its own last chat. Otherwise it keeps showing "session could not be found".
            let others = Account.all.filter { $0 != a && ChatStore.process(of: $0) != nil }, front = NSWorkspace.shared.frontmostApplication.flatMap { ChatStore.front($0.processIdentifier) }
            let wrong = others.count == 1 ? others[0] : others.first { $0.name == front }
            if let w = wrong, let r = ChatStore.process(of: w), let own = ChatStore.lastHost(of: w), own != host { queue.async { self.healed = (own, Date()) }; ChatStore.link(own, r) }
            if !again { queue.async { self.jumped[host] = Date() }; after(wrong == nil ? 0 : 0.6) { ChatStore.go(to: host, a) }
                // An app that is still loading its chat can step in front again a little later.
                if let w = wrong.flatMap({ ChatStore.process(of: $0) }) { for t in [1.7, 2.6] { after(t) { if NSWorkspace.shared.frontmostApplication?.processIdentifier == w.processIdentifier, let r = ChatStore.process(of: a) { ChatStore.front(r) } } } }
            }
        }
    }
}

// MARK: ask or do

/// The one text box: small commands run at once, everything else goes to Claude.
final class AskStore: ObservableObject {
    static let shared = AskStore()
    @Published var text = "" { didSet { hint = Commands.preview(text) } }
    @Published var hint: String? = nil
    @Published var question = ""
    @Published var focus = 0
    @Published var answer = ""
    @Published var busy = false
    @Published var ok = true
    var active: Bool { busy || !answer.isEmpty }
    private(set) var answered = Date.distantPast
    /// Keeps the notch open while an answer is on its way, and for a moment after it arrives.
    var hot: Bool { busy || Date().timeIntervalSince(answered) < 7 }
    private var turn = 0

    func submit() {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines); guard !q.isEmpty else { return }
        text = ""
        if let done = Commands.perform(q) { if done.isEmpty { return }; withAnimation(Move.soft) { question = q; answer = done; busy = false; ok = true }; return }
        ask(q, "\(q)\n\n(Asked from a small panel on a Mac. Answer in plain words, at most 8 short lines, no headings.)")
    }
    func ask(_ title: String, _ prompt: String, tools: [String] = [], file: String? = nil, then: ((String) -> Void)? = nil) {
        guard AccountStore.shared.on, let exe = Paths.claude else { question = title; answer = "I don't know that one. Try: timer 10, volume 40, dark, open Safari, 23*7."; ok = false; return }
        turn += 1; let mine = turn
        withAnimation(Move.soft) { question = title; answer = ""; busy = true; ok = true }
        // Only the tools a question needs: looking at one file, or searching the web. Never running or changing anything,
        // whatever a file or a web page may ask for, and none of your other connected tools.
        let use = tools.isEmpty ? ["WebSearch"] : tools
        // Nothing of it is kept on disk, and a file is read from an empty folder with only a copy of it. There Read needs no yes, and everywhere else it gets none.
        var a = ["-p", "--model", "sonnet", "--output-format", "text", "--strict-mcp-config", "--no-session-persistence", "--setting-sources", "", "--tools", use.joined(separator: ",")]; if file == nil { a += ["--allowedTools", use.joined(separator: ",")] }
        let room = NSTemporaryDirectory() + "blinkline-ask-" + UUID().uuidString
        func go(_ q: String) { run(exe, a, env: ["USAGECARD_SKIP": "1"], input: q, timeout: 180, dir: room, done: back) }
        func back(_ s: String, _ code: Int32) {
            try? FileManager.default.removeItem(atPath: room); guard self.turn == mine else { return }
            self.answered = Date()
            if !NotchModel.shared.open { Live.shared.flash(Peek(id: "answer", icon: .symbol("sparkle"), title: title, sub: ChatStore.plain(s), tint: Color(hex: 0xFF8552), mood: .happy, act: { NotchModel.shared.open(.claude, pinned: true) }), for: 8) }
            withAnimation(Move.soft) { self.busy = false; self.ok = code == 0; self.answer = s.isEmpty ? "Claude didn't answer. Try again." : code == 0 ? s : Brain.plain(s)?.text ?? s }
            if code == 0 { then?(s) }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default; do {
                try fm.createDirectory(atPath: room, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); guard let file else { go(prompt); return }
                let u = URL(fileURLWithPath: file).resolvingSymlinksInPath(), e = u.pathExtension, to = room + "/file" + (e.isEmpty ? "" : "." + e); var dir: ObjCBool = false
                guard fm.fileExists(atPath: u.path, isDirectory: &dir), !dir.boolValue else { DispatchQueue.main.async { back("That is a folder or it is gone. I can only read one file.", 1) }; return }
                try fm.copyItem(atPath: u.path, toPath: to); go(prompt + "\n\nFile: \(to)")
            } catch { DispatchQueue.main.async { back("That file couldn't be opened.", 1) } }
        }
    }
    func clear() { turn += 1; withAnimation(Move.soft) { answer = ""; question = ""; busy = false } }
}

enum Commands {
    /// Shown under the box while typing, e.g. "= 1,610" or "Starts a 10 minute timer".
    static func preview(_ s: String) -> String? { parse(s)?.0 }
    static func perform(_ s: String) -> String? { guard let c = parse(s) else { return nil }; return c.1() }

    private static func parse(_ raw: String) -> (String, () -> String)? {
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased(); guard !s.isEmpty else { return nil }
        let w = s.split(separator: " ").map(String.init), num = w.compactMap { Double($0.replacingOccurrences(of: "%", with: "")) }.first
        let C = ControlStore.shared
        switch w[0] {
        case "timer", "focus":
            guard let m = minutes(w.dropFirst().joined()) else { return nil }
            return ("Starts a \(m) minute timer", { FocusStore.shared.start(m); return "Timer started: \(m) minutes." })
        case "break":
            guard let m = minutes(w.dropFirst().joined()) else { return nil }
            return ("Starts a \(m) minute break", { FocusStore.shared.rest(m); return "Break started: \(m) minutes." })
        case "vol", "volume", "sound": guard let n = num else { return nil }
            return ("Sets the volume to \(Int(n))%", { Levels.shared.setVolume(n / 100); return "Volume is \(Int(n))%." })
        case "bright", "brightness": guard let n = num else { return nil }
            return ("Sets the brightness to \(Int(n))%", { Levels.shared.setBrightness(n / 100); return "Brightness is \(Int(n))%." })
        case "dark" where w.count <= 2: return ("Turns dark mode on", { C.set(.dark, true); return "Dark mode is on." })
        case "light" where w.count <= 2: return ("Turns dark mode off", { C.set(.dark, false); return "Light mode is on." })
        case "awake" where w.count <= 2: let on = w.last != "off"; return ("Turns Awake \(on ? "on" : "off")", { C.set(.awake, on); return "Awake is \(on ? "on" : "off")." })
        case "beast" where w.count == 1: return ("Turns Beast Mode on", { C.set(.beast, true); return "Beast Mode is on." })
        case "normal" where w.count == 1: return ("Back to normal power", { C.set(.beast, false); return "Back to normal." })
        case "humanize", "rewrite":     // rewrites the text you copied and puts the result back on the clipboard
            guard w.count == 1, let t = NSPasteboard.general.string(forType: .string), !t.isEmpty else { return nil }
            return ("Rewrites the text you copied", {
                AskStore.shared.ask("Rewriting what you copied", "Rewrite the text below so it reads like a person wrote it. Keep the meaning, the language and roughly the length. Output only the rewritten text.\n\n---\n\(t)") { copyText($0); ControlStore.shared.say("Copied, ready to paste") }
                return "" })
        case "lock" where w.count == 1: return ("Locks the screen", { C.tap(.lock); return "Locked." })
        case "mute" where w.count == 1: return ("Mutes the sound", { Levels.shared.setMuted(true); return "Muted." })
        case "unmute" where w.count == 1: return ("Turns the sound back on", { Levels.shared.setMuted(false); return "Sound is on." })
        case "note" where w.count > 1:
            let t = String(raw.trimmingCharacters(in: .whitespaces).dropFirst(5))
            return ("Adds this to your notes", { NoteStore.shared.append(t); return "Added to your notes." })
        case "open" where w.count > 1:
            guard let a = app(w.dropFirst().joined(separator: " ")) else { return nil }
            return ("Opens \(a.1)", { NSWorkspace.shared.openApplication(at: a.0, configuration: NSWorkspace.OpenConfiguration()); return "Opening \(a.1)." })
        case "quit" where w.count > 1:
            let n = w.dropFirst().joined(separator: " ")
            guard let r = NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && ($0.localizedName ?? "").lowercased().hasPrefix(n) }) else { return nil }
            return ("Quits \(r.localizedName ?? n)", { r.terminate(); return "Asked \(r.localizedName ?? n) to quit." })
        default: break
        }
        if let v = Maths.eval(s) {
            let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 6
            let t = f.string(from: v as NSNumber) ?? "\(v)"
            return ("= \(t)", { copyText(t.replacingOccurrences(of: ",", with: "")); return "= \(t)   (copied)" })
        }
        return nil
    }
    static func minutes(_ s: String) -> Int? {
        let t = s.replacingOccurrences(of: "minutes", with: "m").replacingOccurrences(of: "mins", with: "m").replacingOccurrences(of: "min", with: "m").replacingOccurrences(of: "hours", with: "h").replacingOccurrences(of: "hour", with: "h")
        if let n = Int(t) { return n > 0 && n <= 600 ? n : nil }
        var total = 0, cur = ""
        for c in t { if c.isNumber { cur.append(c) } else if c == "h", let n = Int(cur) { total += n * 60; cur = "" } else if c == "m", let n = Int(cur) { total += n; cur = "" } else { return nil } }
        return cur.isEmpty && total > 0 && total <= 600 ? total : nil
    }
    static func app(_ n: String) -> (URL, String)? { Apps.named(n).map { ($0.url, $0.name) } }
}

/// Small calculator: + - * / ^ % and brackets.
enum Maths {
    static func eval(_ s: String) -> Double? {
        let c = Array(s.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "x", with: "*").replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/").filter { $0 != " " })
        guard c.contains(where: \.isNumber), c.contains(where: { "+-*/^%".contains($0) }), c.allSatisfy({ $0.isNumber || "+-*/^%().".contains($0) }) else { return nil }
        var i = 0, bad = false
        func atom() -> Double {
            guard i < c.count else { bad = true; return 0 }
            if c[i] == "-" { i += 1; return -power() }
            if c[i] == "(" { i += 1; let v = sum(); if i < c.count, c[i] == ")" { i += 1 } else { bad = true }; return v }
            var t = ""; while i < c.count, c[i].isNumber || c[i] == "." { t.append(c[i]); i += 1 }
            guard let v = Double(t) else { bad = true; return 0 }
            return v
        }
        func percent() -> Double { var v = atom(); while i < c.count, c[i] == "%", i + 1 == c.count || "+-*/)".contains(c[i + 1]) { v /= 100; i += 1 }; return v }
        func power() -> Double { let b = percent(); if i < c.count, c[i] == "^" { i += 1; return pow(b, power()) }; return b }
        func product() -> Double { var v = power(); while i < c.count, "*/%".contains(c[i]) { let o = c[i]; i += 1; let r = power(); v = o == "*" ? v * r : o == "/" ? v / r : v.truncatingRemainder(dividingBy: r) }; return v }
        func sum() -> Double { var v = product(); while i < c.count, "+-".contains(c[i]) { let o = c[i]; i += 1; let r = product(); v = o == "+" ? v + r : v - r }; return v }
        let v = sum(); return bad || i != c.count || !v.isFinite ? nil : v
    }
}
