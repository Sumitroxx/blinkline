// Live: what the closed notch shows. Short moments (a chat finished, volume, charger) and ongoing things
// (timer, a render, music). Any script can add its own with the `blinkline` command.
import AppKit
import SwiftUI

enum PeekIcon: Equatable { case none, symbol(String), app(String), file(String), art, swatch(String), battery(Int), ring }

struct Peek: Identifiable, Equatable {
    var id: String, icon: PeekIcon = .none, title = "", sub = "", value = "", tint: Color = .white, mood: Mood? = nil
    var progress: Double? = nil, wave = false, clock = false, chat: Chat? = nil, act: (() -> Void)? = nil
    /// Tall banners carry a title and a line under it; slim ones only an icon and a value.
    var tall: Bool { !title.isEmpty }
    static func == (a: Peek, b: Peek) -> Bool { a.id == b.id && a.icon == b.icon && a.title == b.title && a.sub == b.sub && a.value == b.value && a.progress == b.progress && a.mood == b.mood && a.tint == b.tint }
}

final class Live: ObservableObject {
    static let shared = Live()
    @Published private(set) var peek: Peek? = nil
    @Published private(set) var mood: Mood = .idle
    private(set) var lastChat = Date.distantPast
    @Published private(set) var burst = 0                    // sparks
    private var shownAt = Date.distantPast
    private var queue: [(Peek, Double)] = [], showing: (Peek, Date)?, timer: Timer?
    private var jobs: [String: (Peek, Date)] = [:], order: [String] = []
    private var moodUntil = Date.distantPast, forced: Mood?
    private var inbox: FileWatch?, offset: UInt64 = 0, renderDir: FileWatch?
    private let file = Paths.share + "/blinkline.jsonl"

    func start() {
        let P = Prefs.shared
        ChatStore.shared.onNeeds = { [weak self] c in
            guard P.peekChats else { return }; self?.lastChat = Date()
            self?.flash(Peek(id: "chat-" + c.id, icon: .symbol("hand.raised.fill"), title: c.title, sub: c.note.isEmpty ? "Needs you" : c.note, tint: .amber, mood: .alert, chat: c), for: 7); chime("Glass")
        }
        ChatStore.shared.onDone = { [weak self] c, took in
            if Live.looking(at: c) { ChatStore.shared.seen(c); return }
            guard P.peekChats, took > 8 else { return }; self?.lastChat = Date()
            self?.flash(Peek(id: "chat-" + c.id, icon: .symbol("checkmark.circle.fill"), title: c.title, sub: c.note.isEmpty ? "Finished" : c.note, value: took >= 60 ? span(Int(took)) : "", tint: Account.named(c.account).light, mood: .happy, chat: c), for: 5)
            self?.sparkle()
        }
        UsageStore.shared.onHigh = { [weak self] a, l in
            let b = UsageStore.shared.better, tip = b != nil && b != a ? "\(b!.name) has \(Int(UsageStore.shared[b!].free))% free" : "Resets " + dayTime(l.reset)
            self?.flash(Peek(id: "high-\(a.name)-\(l.key)", icon: .symbol("gauge.with.dots.needle.100percent"), title: "\(a.name): \(l.title) at \(Int(l.pct))%", sub: tip, tint: l.pct >= 95 ? .hot : .amber, mood: .hot), for: 7)
            if !NoticeStore.shared.active { notify("\(a.name): \(l.title) at \(Int(l.pct))%", tip) }
        }
        UsageStore.shared.onReset = { [weak self] a, l in
            self?.flash(Peek(id: "reset-\(a.name)", icon: .symbol("arrow.counterclockwise.circle.fill"), title: "\(a.name): \(l.title) limit has reset", sub: "Now at \(Int(l.pct))%. You're good to go.", tint: .good, mood: .happy), for: 6); self?.sparkle()
        }
        Battery.shared.onPlug = { [weak self] on in
            guard P.peekMac else { return }
            let b = Battery.shared
            self?.flash(Peek(id: "battery", icon: .battery(b.level), title: on ? "Charging" : "On battery", sub: b.minutes.map { on ? "Full in \(span($0 * 60))" : "\(span($0 * 60)) left" } ?? "", value: "\(b.level)%", tint: on ? .good : .white, mood: on ? .happy : .curious), for: 3)
        }
        Battery.shared.onLow = { [weak self] l in
            self?.flash(Peek(id: "battery", icon: .battery(l), title: "Battery is low", sub: "Plug in soon", value: "\(l)%", tint: .hot, mood: .sleepy), for: 6)
        }
        Levels.shared.onDevice = { [weak self] n in
            guard P.peekMac, !n.isEmpty else { return }
            let pods = n.lowercased().contains("airpods") || n.lowercased().contains("bud") || n.lowercased().contains("head")
            self?.flash(Peek(id: "device", icon: .symbol(pods ? "airpodspro" : n.contains("MacBook") ? "laptopcomputer" : "hifispeaker.fill"), title: n, sub: "Sound plays here now", tint: Color(hex: 0x3D9BFF), mood: .groove), for: 2.6)
        }
        MediaStore.shared.onTrack = { [weak self] n in
            guard P.peekMusic, !(NSWorkspace.shared.frontmostApplication?.bundleIdentifier == n.app) else { self?.changed(); return }
            self?.flash(Peek(id: "track", icon: .art, title: n.title, sub: n.artist, tint: Color(nsColor: MediaStore.shared.tint), mood: .groove, wave: true), for: 2.8)
        }
        FocusStore.shared.onEnd = { [weak self] rested in
            chime("Hero"); haptic(.levelChange)
            self?.flash(Peek(id: "focus", icon: .symbol(rested ? "figure.walk" : "party.popper.fill"), title: rested ? "Break's over" : "Time's up", sub: rested ? "Ready when you are" : FocusStore.shared.cycle ? "Break time" : "Nice work. Stretch a little.", tint: .good, mood: .happy), for: 8); self?.sparkle()
        }
        if !Paths.exists(file) { FileManager.default.createFile(atPath: file, contents: nil) }
        offset = (try? FileManager.default.attributesOfItem(atPath: file)[.size] as? UInt64) ?? 0
        inbox = FileWatch(file) { [weak self] in self?.read() }
        if Paths.exists(Paths.state + "/render") { renderDir = FileWatch(Paths.state + "/render") { [weak self] in self?.render() }; render() }
        let c = DistributedNotificationCenter.default()
        c.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.feel(.sleepy, 1.2); after(1.2) { self?.feel(.happy, 2) }; self?.greet() }
        changed()
    }
    /// This very chat is open in the front window, so there is nothing to announce.
    private static func looking(at c: Chat) -> Bool {
        guard let f = NSWorkspace.shared.frontmostApplication else { return false }
        if c.host.isEmpty { return ChatStore.window(of: c.pid)?.processIdentifier == f.processIdentifier }
        guard f.bundleIdentifier?.hasPrefix("com.anthropic.claudefordesktop") == true else { return false }
        return ChatStore.front(f.processIdentifier) == c.account && ChatStore.onScreen(c.account) == c.id
    }
    private func greet() {
        let h = Calendar.current.component(.hour, from: Date())
        let n = ChatStore.shared.finished.count + ChatStore.shared.needing.count
        guard n > 0, Prefs.shared.peekChats else { return }
        flash(Peek(id: "hello", icon: .symbol(h < 5 || h > 20 ? "moon.stars.fill" : "sun.max.fill"), title: "Welcome back", sub: n == 1 ? "1 chat is waiting for you" : "\(n) chats are waiting for you", tint: .amber, mood: .happy), for: 4)
    }

    // MARK: what to show

    /// The last ones that lead somewhere, newest first. Only in memory, so your phone can still read and open one that went by.
    private(set) var recent: [(peek: Peek, at: Date)] = []
    func flash(_ p: Peek, for s: Double) {
        if p.tall, p.chat != nil || p.act != nil { recent.removeAll { $0.peek.id == p.id || $0.peek.title == p.title && $0.peek.sub == p.sub }; recent.insert((p, Date()), at: 0); if recent.count > 12 { recent.removeLast() } }
        if let (cur, _) = showing, cur.id == p.id { show(p, s); return }              // same thing again: update in place
        if let (cur, _) = showing {
            let a = Live.rank(cur), b = Live.rank(p), left = 1.8 - Date().timeIntervalSince(shownAt)
            if a > b { wait(p, s); return }
            if a == b, cur.tall, p.tall, left > 0 {          // two of the same weight: the first one stays long enough to be read
                wait(p, s); timer?.invalidate()
                timer = Timer.scheduledTimer(withTimeInterval: left, repeats: false) { [weak self] _ in self?.next() }; return
            }
            if a < b, cur.chat != nil { wait(cur, 3) }          // a finished chat that was pushed aside comes back
        }
        queue.removeAll { $0.0.id == p.id }; show(p, s)
    }
    /// In line, the important ones first.
    private func wait(_ p: Peek, _ s: Double) {
        queue.removeAll { $0.0.id == p.id }
        queue.insert((p, s), at: queue.firstIndex { Live.rank($0.0) < Live.rank(p) } ?? queue.count)
    }
    /// Which moment wins when two happen together.
    private static func rank(_ p: Peek) -> Int { p.mood == .alert ? 3 : p.mood == .hot ? 2 : p.id == "track" ? 0 : 1 }
    private func show(_ p: Peek, _ s: Double) {
        if showing?.0.id != p.id { shownAt = Date() }; showing = (p, Date().addingTimeInterval(s)); timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self] _ in self?.next() }
        changed()
    }
    private func next() {
        if NotchModel.shared.hovering, showing != nil {     // being read: wait for the pointer to leave
            timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in self?.next() }; return
        }
        showing = nil
        if !queue.isEmpty { let (p, s) = queue.removeFirst(); show(p, s) } else { changed() }
    }
    /// Swiped or closed by hand. A finished chat has then been seen, so it leaves the list too.
    func away() { guard let p = showing?.0 else { return }; haptic(); if let c = p.chat, c.state == .done { ChatStore.shared.seen(c) }; timer?.invalidate(); showing = nil; if queue.isEmpty { changed() } else { next() } }
    var banner: Bool { (!Helper.shared.active || Helper.shared.idle) && showing?.0.tall ?? false }
    /// A click on it, here or from your phone. One that went by already leaves what is shown now alone.
    func openPeek(_ p: Peek) {
        let now = showing.map { $0.0.id == p.id } ?? false; recent.removeAll { $0.peek.id == p.id }
        if let c = p.chat { ChatStore.shared.open(c); if now { dismiss() } }
        else if let f = p.act { f(); if now { away() } }
        else if p.id == "music" || p.id == "track" { NotchModel.shared.open(.music) }
        else if p.id == "timer" { NotchModel.shared.open(.focus) }
        else { NotchModel.shared.open() }
    }
    func dismiss() { timer?.invalidate(); showing = nil; queue = []; changed() }

    /// Works out what the closed notch shows now. Called whenever something changes.
    func changed() {
        var p: Peek?
        let F = FocusStore.shared, M = MediaStore.shared
        if Helper.shared.active, !Helper.shared.idle { p = Peek(id: "helper", title: "Blinky", mood: .focused) }
        else if let s = showing { p = s.0 }
        else if Helper.shared.idle { p = Peek(id: "helper", title: "Blinky", mood: .curious) }          // a small sign that it is listening
        else if F.active { p = Peek(id: "timer", icon: .ring, tint: F.resting ? .good : Color(hex: 0xFF9F0A), mood: F.paused != nil ? .sleepy : .focused, clock: true) }
        else if let k = order.last, let j = jobs[k] { p = j.0 }
        else if M.now.playing, Prefs.shared.peekMusic { p = Peek(id: "music", icon: .art, tint: Color(nsColor: M.tint), mood: .groove, wave: true) }
        if p != peek { withAnimation(Move.open) { peek = p } }
        remood(); NotchModel.shared.settle()
    }
    func remood() {
        let C = ChatStore.shared, h = Calendar.current.component(.hour, from: Date())
        let m: Mood = Date() < moodUntil ? (forced ?? .idle) : peek?.mood ?? (!C.needing.isEmpty ? .alert : FocusStore.shared.running ? .focused : MediaStore.shared.now.playing ? .groove
            : UsageStore.shared.worst >= 85 ? .hot : !C.working.isEmpty ? .curious : h < 5 ? .sleepy : .idle)
        if m != mood { withAnimation(Move.pop) { mood = m } }
    }
    func feel(_ m: Mood, _ s: Double) { forced = m; moodUntil = Date().addingTimeInterval(s); remood(); after(s + 0.05) { [weak self] in self?.remood() } }
    func sparkle() { if !Move.calm { burst += 1 } }

    // MARK: the `blinkline` command, and renders started with render-run

    private func read() {
        guard let h = FileHandle(forReadingAtPath: file) else { return }
        defer { try? h.close() }
        let size = h.seekToEndOfFile(); if size < offset { offset = 0 }
        guard size > offset else { return }
        h.seek(toFileOffset: offset); let d = h.readDataToEndOfFile(); offset = size
        for l in d.split(separator: 10) { if let o = try? JSONSerialization.jsonObject(with: Data(l)) as? [String: Any] { act(o) } }
        if size > 200_000, let w = FileHandle(forWritingAtPath: file) { w.truncateFile(atOffset: 0); try? w.close(); offset = 0 }
    }
    /// Only ever shows things. Nothing in here can run a command.
    func act(_ o: [String: Any]) {
        func s(_ k: String, _ n: Int = 90) -> String { String((o[k] as? String ?? "").prefix(n)) }
        let tint = Int(s("color").replacingOccurrences(of: "#", with: ""), radix: 16).map { Color(hex: $0) } ?? Color(hex: 0x3D9BFF)
        let sym = NSImage(systemSymbolName: s("icon"), accessibilityDescription: nil) == nil ? "sparkle" : s("icon")
        switch s("cmd") {
        case "say": flash(Peek(id: "say", icon: .symbol(sym), title: s("title"), sub: s("sub", 160), tint: tint, mood: Mood(rawValue: s("mood")) ?? .happy), for: Double(s("for")) ?? 4)
        case "progress":
            let id = "job-" + s("id"), v = max(0, min(1, (Double(s("value")) ?? 0) / 100)), first = jobs[id] == nil
            jobs[id] = (Peek(id: id, icon: .ring, value: "\(Int(v * 100))%", tint: tint, mood: .focused, progress: v), Date())
            if !order.contains(id) { order.append(id) }
            if first { flash(Peek(id: id + "-new", icon: .symbol(sym), title: s("title").isEmpty ? "Working" : s("title"), sub: "Started", tint: tint, mood: .focused), for: 2) } else { changed() }
        case "done":
            let id = "job-" + s("id"); guard jobs.removeValue(forKey: id) != nil || !s("title").isEmpty else { return }; order.removeAll { $0 == id }
            flash(Peek(id: id + "-done", icon: .symbol("checkmark.circle.fill"), title: s("title").isEmpty ? "Done" : s("title"), sub: "Finished", tint: .good, mood: .happy), for: 5); sparkle(); chime("Glass")
        case "timer": if let m = Commands.minutes(s("value")) { FocusStore.shared.start(m) }
        case "break": if let m = Commands.minutes(s("value")) { FocusStore.shared.rest(m) }
        case "open": NotchModel.shared.open(Tab(rawValue: s("value")) ?? .home, pinned: true)
        case "close": NotchModel.shared.close()
        case "mood": if let m = Mood(rawValue: s("value")) { feel(m, 4) }
        default: break
        }
    }
    private func render() {
        let p = Paths.state + "/render/current.json", id = "job-render"
        if let d = FileManager.default.contents(atPath: p), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let pid = (j["pid"] as? NSNumber)?.int32Value, kill(pid, 0) == 0 {
            let t = Date(timeIntervalSince1970: (j["start"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970)
            jobs[id] = (Peek(id: id, icon: .symbol("film.stack"), value: span(Int(-t.timeIntervalSinceNow)), tint: Color(hex: 0xC77DFF), mood: .focused), t)
            if !order.contains(id) { order.insert(id, at: 0) }
            after(20) { [weak self] in self?.render() }; changed()
        } else if jobs.removeValue(forKey: id) != nil {
            order.removeAll { $0 == id }
            flash(Peek(id: id + "-done", icon: .symbol("film.stack.fill"), title: "Render finished", sub: "Ready to watch", tint: .good, mood: .happy), for: 6); sparkle(); chime("Glass")
        }
    }
}
