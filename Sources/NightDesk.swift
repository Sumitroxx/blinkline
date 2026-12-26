// NightDesk: keeps the jobs at a set time. It looks at the Mac, asks Night what to do, and does that.
// It never clicks anything itself: at the time it hands your own words to Helper as a task, with all the limits a task has.
import AppKit
import IOKit
import IOKit.pwr_mgt

final class NightDesk: ObservableObject {
    static let shared = NightDesk()
    @Published private(set) var list: [Night] = []
    private let born = Date()
    private var clock: Timer?, awake: NSObjectProtocol?, woke: Date?, task: (job: UUID, goal: UUID)?, reading = false, was: [UUID: [Night.File]] = [:]

    func start() {
        guard !Helper.testing else { return }
        reload()          // AgendaDesk has the file and has read it
        clock = every(15, tolerance: 3) { [weak self] in self?.tick() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.woke = Date(); after(8) { self?.tick() } }          // the network needs a moment
        after(5) { [weak self] in self?.tick() }
    }
    @discardableResult private func save() -> Bool { AgendaDesk.shared.keep(list) }
    func reload() { let l = AgendaDesk.shared.agenda.nights; if l != list { list = l } }
    private func change(_ id: UUID, _ f: (inout Night) -> Void) -> Bool { guard let i = list.firstIndex(where: { $0.id == id }) else { return false }; let old = list[i]; f(&list[i]); if list[i] == old { return true }; if save() { return true }; list[i] = old; return false }

    // MARK: every fifteen seconds

    /// Nobody touched the Mac for a while, so a job that works now makes no sound.
    var quiet: Bool { (task != nil || Date().timeIntervalSince(closed) < 180) && Helper.still > 300 }
    private var closed = Date.distantPast          // the last words of a job come after its end
    private func now(_ j: Night) -> Night.Now {
        let h = Helper.shared, b = Battery.shared; var n = Night.Now(at: Date()); n.able = NightDesk.able; n.locked = Helper.isLocked; n.online = Line.up; n.plugged = !b.present || b.charging; n.level = b.present ? b.level : nil
        n.alive = task?.job == j.id && h.goal?.id == task?.goal; if n.able.isEmpty, h.goal != nil, !n.alive { n.able = "Another task was still open" }
        n.busy = h.busy || h.live && !h.idle || Helper.still < 20 || (!Helper.shared.live && BreakCover.onCall); n.full = NightDesk.full; n.born = born; n.woke = woke; return n
    }
    private static var able: String { !AccountStore.shared.on || Paths.claude == nil ? "Claude isn't set up" : !Hands.allowed ? "Accessibility is off for \(Paths.appName)" : !Helper.shared.enabled ? "Blinky is switched off" : "" }
    /// Until when the plan is used up, if it is.
    private static var full: Date? { let u = UsageStore.shared[Account.named(HelperUsage.shared.account)]; return [u.five, u.week].compactMap { $0 }.filter { $0.now >= 100 }.compactMap(\.reset).max() }

    func tick() {
        for j in list where !(j.over && j.told) {
            let n = now(j); var x = j, d = x.step(n); if d == .start, task != nil { d = .rest }; guard change(j.id, { $0 = x }) else { continue }          // nothing goes on that couldn't be written down
            switch d {
            case .rest: break
            case .look: look(j.id)
            case .start: begin(j.id)
            case .stop: if n.alive { Helper.shared.endGoal("I stopped here", x.why) }; task = nil
            case .tell: if x.over, task?.job == j.id { task = nil }; tell(j.id)
            }
        }
        hold()
    }
    /// Only against falling asleep by itself. The screen may go dark, and the lock works as always. It ends with the app, whatever happens.
    private func hold() {
        let need = list.contains { $0.holds(now($0)) }; if need == (awake != nil) { return }
        if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil } else { awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "A job Blinky was asked to do later") }; Helper.shared.note(need ? "keeps the Mac awake for a job" : "the Mac may sleep again")
    }
    private func begin(_ id: UUID) {
        guard task == nil, change(id, { $0.starts(Date()) }), let j = list.first(where: { $0.id == id }) else { return }
        // Wakes a dark screen, as a touch on the mouse would. It opens no lock.
        var a = IOPMAssertionID(0); IOPMAssertionDeclareUserActivity("Blinky begins a job" as CFString, kIOPMUserActiveLocal, &a); after(5) { if a != 0 { IOPMAssertionRelease(a) } }
        guard let g = Helper.shared.night(j.ask, own: j.free(), files: (was[id] ?? []).filter { $0.born > j.made }.map(\.name), until: "what they asked for is done and can be seen", then: j.then, phone: j.phone) else { _ = change(id) { $0.ends(false, "Blinky couldn't begin", Date()) }; return }; task = (id, g); Helper.shared.note("a job at its time begins")
    }

    // MARK: the other chat

    private func look(_ id: UUID) {
        guard !reading, let j = list.first(where: { $0.id == id }) else { return }; reading = true
        see(j.app, j.kind, since: j.made.addingTimeInterval(-6 * 3600), was: was[id]) { [weak self] o, f in
            guard let self else { return }; self.reading = false; self.was[id] = f; guard let j = self.list.first(where: { $0.id == id }) else { return }
            var n = self.now(j), x = j; n.other = o; let d = x.step(n, looked: true); guard self.change(id, { $0 = x }) else { return }; if d == .start, self.task == nil { self.begin(id) }
        }
    }
    private static let types = ["video": ["mp4", "mov", "m4v", "webm", "mkv"], "image": ["png", "jpg", "jpeg", "webp", "gif", "heic"], "audio": ["mp3", "wav", "m4a", "aac"], "pdf": ["pdf"], "document": ["docx", "pages", "txt", "md", "rtf"], "presentation": ["pptx", "key"], "spreadsheet": ["xlsx", "csv", "numbers"]]
    static let kinds = types.keys.sorted()
    /// Its window, and the files that came since. Only names, dates and sizes of files, nothing in them.
    private func see(_ app: String, _ kind: String, since: Date, was: [Night.File]?, _ back: @escaping (Night.Other, [Night.File]) -> Void) {
        // Without a chat there is nothing to wait for: the file may lie there for weeks. The task finds it itself.
        if app.isEmpty { if kind.isEmpty { back(.none, []) } else { DispatchQueue.global(qos: .utility).async { let f = NightDesk.files(kind, since); DispatchQueue.main.async { back(.none, f) } } }; return }
        DispatchQueue.global(qos: .utility).async {
            let w = app.isEmpty ? nil : Windows.all().first { $0.app.localizedCaseInsensitiveContains(app) }, e = w.flatMap(Windows.element), busy = e.map { Hands.contains($0, "stop response") }
            var full = Hands.Seen.no; if let e, busy == .no { full = Hands.contains(e, "limit reached"); if full != .yes { full = Hands.contains(e, "hit your limit") } }
            let files = kind.isEmpty ? [] : NightDesk.files(kind, since), open = app.isEmpty || e != nil && busy != .gone, tail = app.isEmpty || busy == .no ? full == .yes ? "limit reached" : "" : nil
            let o = Night.other(open: open, busy: busy == .yes, tail: tail, kind: kind, files: files, was: was, since: since); DispatchQueue.main.async { back(o, files) }
        }
    }
    private static func files(_ kind: String, _ since: Date) -> [Night.File] {
        guard let t = types[kind] else { return [] }; let p = Process(), o = Pipe(), day = max(0, Int(Date().timeIntervalSince(since) / 86400)) + 1
        p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind"); p.arguments = ["-onlyin", NSHomeDirectory(), "kMDItemFSContentChangeDate >= $time.today(-\(day)) && (" + t.map { "kMDItemFSName == \"*.\($0)\"c" }.joined(separator: " || ") + ")"]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; guard (try? p.run()) != nil else { return [] }
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }; DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: stop); let d = o.fileHandleForReading.readDataToEndOfFile(); stop.cancel()
        return String(decoding: d, as: UTF8.self).split(separator: "\n").map(String.init).filter(Files.mine).compactMap { f in guard let a = try? FileManager.default.attributesOfItem(atPath: f), let m = a[.modificationDate] as? Date, m > since else { return nil }; return Night.File(name: f, born: m, size: (a[.size] as? NSNumber)?.intValue ?? 0) }.sorted { $0.name < $1.name }
    }

    // MARK: what Helper tells

    private func mine(_ g: UUID, _ f: (inout Night) -> Void) -> Bool { guard let t = task, t.goal == g else { return true }; return change(t.job, f) }
    /// Before a step that counts. False: it couldn't be written down, so it must not be done.
    func crosses(_ g: UUID, _ what: String) -> Bool { mine(g) { $0.crosses(what) } }
    func asks(_ g: UUID, _ q: String) { _ = mine(g) { $0.asks(q, Date()) } }
    func goesOn(_ g: UUID) { _ = mine(g) { $0.goesOn() } }
    func ended(_ g: UUID, _ ok: Bool, seen: Bool = true, _ why: String) { guard task?.goal == g else { return }; closed = Date(); let here = Helper.still < 60 && !Helper.isLocked; _ = mine(g) { $0.ends(ok, seen: seen, why, Date()); if here, !quitting { $0.told = true } };          // they are here and hear it from Blinky itself
        task = nil; after(1) { [weak self] in self?.tick() } }
    /// You said go on before it began again by itself: then that is this job, and it isn't started a second time.
    func picked(_ ask: String, _ g: UUID) { guard task == nil, let j = list.first(where: { ($0.phase == .running || $0.phase == .open && $0.begun > 0) && Memory.clean($0.ask, 600) == ask }), change(j.id, { $0.starts(Date()) }) else { return }; task = (j.id, g) }
    /// You chose Quit. What was under way doesn't begin again by itself after that.
    private var quitting = false
    func quit() { quitting = true; if let t = task { ended(t.goal, false, "You quit \(Paths.appName)") } }
    var soon: Date? { list.filter { $0.phase == .open || $0.phase == .running }.map(\.at).min() }

    // MARK: telling

    /// Once, when you are really there. Until then it waits, also over a restart.
    private func tell(_ id: UUID) {
        guard let j = list.first(where: { $0.id == id }), !j.told, !Helper.isLocked, Helper.still < 60, !Helper.shared.busy, Helper.shared.state != .listening || Helper.shared.idle, !(!Helper.shared.live && BreakCover.onCall) else { return }
        let r = j.report(); guard change(id, { $0.told = true }) else { return }; Helper.shared.tells(j.ask, r.line, r.facts)
    }

    // MARK: the promise

    /// What stands between now and that time on this Mac.
    func can(_ at: Date, app: String, kind: String, due: Date?, asks: String, _ back: @escaping (String) -> Void) {
        run("/usr/sbin/sysadminctl", ["-screenLock", "status"], timeout: 4) { [weak self] lock, _ in
            self?.see(app, kind, since: Date().addingTimeInterval(-6 * 3600), was: nil) { o, _ in
                let b = Battery.shared, end = max(at, due ?? at).addingTimeInterval(Night.hours * 3600); var p = Night.Place(); p.able = NightDesk.able; p.plugged = !b.present || b.charging; p.level = b.present ? b.level : nil; p.laptop = b.present
                p.screen = NSScreen.screens.contains { s in (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDisplayIsBuiltin($0.uint32Value) == 0 } ?? false }
                p.locks = Night.locks(lock) && (ControlStore.shared.screenUntil.map { $0 < end } ?? true); p.online = Line.up; p.full = NightDesk.full; p.login = LoginItem.on; p.other = o; p.asks = asks; if let g = Helper.shared.goal, g.phase != .working { p.open = String(g.ask.prefix(40)) }
                let r = Night.can(at, p, due: due, now: Date()); back("It is \(dayTime(Date())). For \(dayTime(at)), answer with exactly these lines:\n\(r.line)\n\(r.facts.joined(separator: "\n"))\n(If they ask more: \(Night.truth))")
            }
        }
    }
    func drop(_ id: UUID) { if task?.job == id { Helper.shared.endGoal("Stopped the task") }; list.removeAll { $0.id == id }; save(); hold() }
    func again(_ id: UUID) -> Bool { let ok = change(id) { $0.again(Date()) }; after(1) { [weak self] in self?.tick() }; return ok }
}
