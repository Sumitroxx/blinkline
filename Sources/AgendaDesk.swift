// AgendaDesk: keeps the agenda on this Mac and speaks up when it is time. Agenda decides everything, this only asks it, saves what comes back and shows it.
// Jobs at a set time are run by NightDesk, out of the same list. The file is private and stays here.
import AppKit
import SwiftUI

final class AgendaDesk: ObservableObject {
    static let shared = AgendaDesk()
    @Published private(set) var agenda = Agenda()
    /// Why the list can't be read or written. While it stands, nobody says that there is nothing.
    private(set) var trouble = ""
    private let file = Paths.share + "/agenda.json"
    private var clock: Timer?, exact: Timer?, woke: Date?, away = false, shut = false
    var cal: Calendar { Moment.calendar(TimeZone.current) }
    var ringing: Bool { !agenda.ringing.isEmpty && rang.map { Date().timeIntervalSince($0) < 120 } == true }
    private var rang: Date?          // later than that, "thanks" is about something else
    /// The one in the bubble, or the latest.
    private var shown: Agenda.Entry? { let r = agenda.ringing; return r.first { $0.n == Bubble.shared.ring } ?? r.last }
    var text: String { agenda.text(Date(), cal, trouble: trouble) }

    /// Before NightDesk: its jobs come from here.
    func start() {
        guard !Helper.testing else { return }; read(); clock = every(20, tolerance: 4) { [weak self] in self?.tick() }
        let n = NotificationCenter.default, w = NSWorkspace.shared.notificationCenter
        w.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.woke = Date(); after(4) { self?.tick() } }
        for x in [Notification.Name.NSSystemTimeZoneDidChange, .NSSystemClockDidChange] { n.addObserver(forName: x, object: nil, queue: .main) { [weak self] _ in guard let self else { return }; NSTimeZone.resetSystemTimeZone(); var a = self.agenda; a.refit(Date(), self.cal); self.put(a); self.tick() } }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in after(2.5) { self?.returned() } }
        after(6) { [weak self] in self?.tick() }
    }
    private func read() {
        switch Keep.read(file) {
        case .none: break
        case .data(let d):
            switch Agenda.load(d) {
            case .fine(var a): if a.lost > 0 { aside(); a.hurts(Date()); agenda = a; put(a) } else { agenda = a }
            case .newer: trouble = "The list was written by a newer Blinkline"; shut = true
            case .bad: aside(); var a = Agenda(); a.hurts(Date()); agenda = a; put(a)
            }
        default: trouble = "The list can't be opened"; shut = true
        }
    }
    /// The damaged one is kept next to it.
    private func aside() { try? FileManager.default.copyItem(atPath: file, toPath: file + ".unreadable-\(Int(Date().timeIntervalSince1970))"); after(9) { Helper.shared.announce("My list was damaged", "Some reminders may be missing. Tell me again") } }
    /// On the disk first, then it counts.
    @discardableResult func put(_ a: Agenda) -> Bool {
        if a == agenda, trouble.isEmpty, a.hurt == nil { return true }; guard !shut, let d = a.data, Keep.write(d, to: file) else { return false }
        agenda = a; if NightDesk.shared.list != a.nights { NightDesk.shared.reload() }; aim(); return true
    }
    /// What NightDesk did with a job.
    func keep(_ l: [Night]) -> Bool { var a = agenda; a.keep(l, Date(), cal); if a == agenda { return true }; guard !shut, let d = a.data, Keep.write(d, to: file) else { return false }; agenda = a; if a.nights != l { after(0.1) { NightDesk.shared.reload() } }; return true }

    // MARK: when it is time

    /// A timer for the very second. Timers stand still while the Mac sleeps, so the clock above looks as well.
    private func aim() {
        exact?.invalidate(); exact = nil; guard let t = agenda.next, t.timeIntervalSinceNow > 0, t.timeIntervalSinceNow < 86_400 else { return }
        let x = Timer(fire: t, interval: 0, repeats: false) { [weak self] _ in self?.tick() }; x.tolerance = 0.5; RunLoop.main.add(x, forMode: .common); exact = x
    }
    private func returned() { away = false; var a = agenda; a.back(Date()); put(a); tick() }
    func tick() {
        let h = Helper.shared, lock = Helper.isLocked; if Helper.still > 600 || lock { away = true } else if away, Helper.still < 15 { returned(); return }
        guard h.pending == nil else { return }          // a question is open. The next look is in 20 seconds
        var a = agenda; let l = a.tick(Date(), cal, here: !lock); guard a != agenda else { aim(); return }; if !put(a) { agenda = a; aim() }          // it rings, even if it can't be written down
        var first = true
        for c in l {
            switch c {
            case .note(let e): notify("Reminder", e.what)
            case .ring(let e): ring(e, first, l.count - 1); first = false
            }
        }
    }
    private func ring(_ e: Agenda.Entry, _ first: Bool, _ more: Int) {
        let h = Helper.shared, why = woke.map { $0 > (e.due ?? e.at) && Date().timeIntervalSince($0) < 900 } == true ? "The Mac was asleep" : "", r = Agenda.ring(e, Date(), cal, why: why), call = !h.live && BreakCover.onCall
        if e.rings == 1 { notify("Reminder", e.what) }; h.note("a reminder rings, time \(e.rings)")
        Live.shared.flash(Peek(id: "agenda\(e.n)", icon: .symbol("bell.fill"), title: e.what, sub: r.facts.isEmpty ? "Reminder" : r.facts.replacingOccurrences(of: "\n", with: ". "), tint: Color(hex: 0xFFB340), mood: .alert), for: 8)
        guard first, !h.busy || h.idle else { return }          // it works on something: the next ring gets the bubble
        rang = Date(); Bubble.shared.say(r.line, [r.facts, more > 0 ? "and \(more) more, on my page" : ""].filter { !$0.isEmpty }.joined(separator: "\n"), ring: e.n); if !call { chime("Glass", always: true); h.tellsAloud(r.line) }
    }
    func seen(_ n: Int) { var a = agenda; a.seen(n, Date()); put(a); if Bubble.shared.ring == n { Bubble.shared.close() } }
    func later(_ n: Int, _ m: Int = 10) { var a = agenda; a.later(n, Date().addingTimeInterval(Double(m) * 60)); put(a); if Bubble.shared.ring == n { Bubble.shared.close() } }
    func cancel(_ n: Int) { let j = agenda[n]?.night; var a = agenda; a.cancel(n, Date()); guard put(a) else { return }; if let j { NightDesk.shared.drop(j.id) } }

    /// The button on the page: your own hand, so it needs no words.
    func again(_ n: Int) { let o = agenda.call(["action": "now", "id": n], .init(now: Date(), cal: cal, heard: [("now", false)], trouble: trouble)); if let a = o.next, put(a) { after(1) { NightDesk.shared.tick() } } }

    // MARK: what you say

    private func plain(_ t: String) -> Agenda.Heard? { let h = Agenda.hear(t, Date(), cal, ringing: ringing); if case .add? = h, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.reminders" { return nil }; return h }
    /// It can be answered without Claude, so no guess is sent while you still speak.
    func knows(_ t: String) -> Bool { plain(t) != nil || Agenda.ask(t) != nil }
    /// Nil: Claude decides.
    func hears(_ t: String, phone: Bool) -> (line: String, facts: String)? {
        let now = Date(); if let q = Agenda.ask(t) { return agenda.answer(q, now, cal, trouble: trouble) }
        switch plain(t) {
        case .add(let w, let m)?: let o = agenda.adding(w, m, asked: t, phone: phone, .init(now: now, cal: cal, trouble: trouble)); if let a = o.next, !put(a) { return ("I couldn't save it", "So it isn't set. Is the disk full?") }; return (o.line, o.facts)
        case .seen?: guard let e = shown else { return nil }; seen(e.n); return ("OK", "Noted: \(e.what)")
        case .later(let m)?: guard let e = shown else { return nil }; later(e.n, m); return (Moment.short(now.addingTimeInterval(Double(m) * 60), now, cal), "Again: \(e.what)")
        case nil: return nil
        }
    }
    /// Claude's tool. ask puts a question to the user, with what happens after a yes.
    func act(_ a: [String: Any], heard: [(text: String, phone: Bool)], alone: Bool, risky: Bool, sure: Bool = false, ask: (String, @escaping () -> Void) -> Void, _ out: @escaping (String) -> Void) {
        let x = Agenda.Around(now: Date(), cal: cal, heard: heard, alone: alone, risky: risky, sure: sure, trouble: trouble), o = agenda.call(a, x); guard o.next != nil else { out(o.say); return }
        let old = agenda, go = { [weak self] in
            guard let self else { return }; let was = self.agenda, o = was == old ? o : was.call(a, x); guard let n = o.next else { out(o.say); return }          // while the question was open, something may have changed
            guard self.put(n) else { out("It could not be saved, so nothing has changed. Tell the user exactly that. The disk may be full."); return }
            for e in was.open where n[e.n]?.open != true { if let j = e.night { NightDesk.shared.drop(j.id) } }
            guard a["action"] as? String == "add", let e = n.open.first(where: { $0.n == n.last }), let j = e.night else { out(o.say); if o.start != nil { after(1) { NightDesk.shared.tick() } }; return }
            NightDesk.shared.can(j.at, app: j.app, kind: j.kind, due: j.due, asks: j.quiet ? "" : "Sending or publishing") { out("Saved as a\(e.n): “\(e.what)”" + (e.rule.map { ", " + Moment.say($0) } ?? "") + ". " + $0) }
        }
        if let q = o.ask { ask(q, go) } else { go() }
    }
    /// From the phone, after its own yes for the ones under sure.
    func phone(_ a: Phone.Act, _ t: String, _ done: @escaping (String, Bool) -> Void) {
        func call(_ x: [String: Any], _ said: String, sure: Bool) { let was = agenda; act(x, heard: [(said, true)], alone: false, risky: false, sure: sure, ask: { _, go in go() }) { [weak self] s in done(s, self?.agenda != was) } }
        func one(_ v: String) -> Int? { let o = agenda.open, r = Phone.pick(v, o.map(\.what)); if let n = Int(v.drop { $0 == "a" }), agenda[n]?.open == true { return n }; if let i = r.at { return o[i].n }; done(r.bad, false); return nil }
        switch a {
        case .remind, .later_job: guard let p = Phone.pair(t) else { done("Write it as: when > what", false); return }; call(["action": "add", "for": a == .remind ? "user" : "you", "when": p.0, "what": p.1], p.0 + " " + p.1, sure: a == .later_job)
        case .reminder_done: if let n = one(t) { call(["action": "done", "id": n], "done", sure: false) }
        case .agenda_cancel: if let n = one(t) { call(["action": "cancel", "id": n], "cancel it", sure: true) }
        case .agenda_move: guard let p = Phone.pair(t) else { done("Write it as: name > new time", false); return }; if let n = one(p.0) { call(["action": "change", "id": n, "when": p.1], p.1, sure: true) }
        default: done("Unknown.", false)
        }
    }
}

/// On Blinky's page: what is planned, and what is over since today.
struct AgendaCard: View {
    @ObservedObject private var d = AgendaDesk.shared
    var body: some View {
        let now = Date(), o = d.agenda.open, over = d.agenda.ended(now, days: 0.5).filter(\.job)
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) { Text("Reminders and jobs").font(.system(size: 13, weight: .semibold)); Text(!d.trouble.isEmpty ? d.trouble : o.isEmpty ? "Say “remind me at 1 PM to call the bank”, or “at 2 AM upload the videos”" : "\(o.count) planned").quiet(11.5).fixedSize(horizontal: false, vertical: true) }
            ForEach(o.prefix(12)) { e in
                row(e.job ? "moon.fill" : "bell.fill", e.what, (e.due.map { "Since " + Moment.short($0, now, d.cal) } ?? Moment.short(e.at, now, d.cal)) + (e.rule.map { ", " + Moment.say($0) } ?? "") + (e.night.map { $0.phase == .open ? "" : ". " + $0.report().line } ?? ""), e.job ? 0x8E7BFF : 0xFFB340) { d.cancel(e.n) }
                if e.due != nil { HStack(spacing: 8) { Chip("Got it", icon: "checkmark", on: true) { d.seen(e.n) }; Chip("In 10 min") { d.later(e.n) } }.padding(.leading, 22) }
            }
            if o.count > 12 { Text("and \(o.count - 12) more").quiet(11.5) }
            ForEach(over.prefix(3)) { e in row(e.how == "done" ? "checkmark.circle" : "exclamationmark.circle", e.what, e.how, 0x8E8E93, nil); if e.night?.over == true, e.night?.phase != .done { Chip("Do it now", icon: "play.fill", on: true) { NotchModel.shared.close(); d.again(e.n) }.padding(.leading, 22) } }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10).card(18)
    }
    private func row(_ i: String, _ t: String, _ s: String, _ c: Int, _ f: (() -> Void)?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: i).font(.system(size: 11)).foregroundStyle(Color(hex: c)).frame(width: 14).padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) { Text(t).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true); Text(s).quiet(11.5).fixedSize(horizontal: false, vertical: true) }; Spacer(minLength: 6)
            if let f { Button { haptic(); withAnimation(Move.tab) { f() } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.primary.opacity(0.6)).frame(width: 20, height: 20).contentShape(Rectangle()) }.buttonStyle(Press()).accessibilityLabel("Cancel \(t)") }
        }
    }
}
