// PhoneDesk: the app's side of phone control. It carries out what comes through the socket, see Phone, and shows the switch for it.
import AppKit
import SwiftUI
import Combine

final class PhoneDesk: ObservableObject {
    static let shared = PhoneDesk()
    @Published private(set) var on = false
    @Published private(set) var trouble = ""
    @Published private(set) var used: Date?             // when the phone last asked for something
    private let flag = Paths.share + "/phone.on", pid = Paths.share + "/phone.pid"
    private lazy var door = Phone.Door { [weak self] t, a, back in guard let self else { back(["error": "Blinkline is closing."]); return }; self.take(t, a) { back(self.safe($0)) } }
    private var watch: Timer?, bag = Set<AnyCancellable>(), last: (text: String, at: Date)?, began = Date.distantPast, asked = false, turn = 0
    /// The window with Claude's Remote Control is open.
    var linked: Bool { (try? String(contentsOfFile: pid, encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }.map { $0 > 1 && kill($0, 0) == 0 } ?? false }

    /// After a restart of the app it goes on when it was on before.
    func start() { guard !Helper.testing, Paths.exists(flag) else { return }; set(true) }
    func set(_ v: Bool) {
        turn += 1; trouble = ""; guard v else { try? FileManager.default.removeItem(atPath: flag); end(); return }; begin(30)
    }
    /// Off and on again quickly: the last window is still closing, so this waits for it, up to 15 seconds.
    private func begin(_ tries: Int) {
        if linked, !Paths.exists(flag) {
            guard tries > 0 else { trouble = "The last window doesn't close. Close it, then switch this on again."; return }
            trouble = "One moment, the last window is closing"; let me = turn; after(0.5) { [weak self] in guard let self, self.turn == me else { return }; self.begin(tries - 1) }; return
        }
        trouble = ""; guard let c = Paths.claude, let me = Bundle.main.executablePath else { trouble = "This needs Claude Code on this Mac"; return }
        if let bad = door.start(Phone.socket(Paths.share)) { trouble = bad; return }
        if !linked {
            do { let s = try Phone.prepare(claude: c, app: me, share: Paths.share, screen: true); NSWorkspace.shared.open(URL(fileURLWithPath: s)) } catch { door.stop(); trouble = "The files for it couldn't be written"; return }
        }
        on = true; watch?.invalidate(); watch = every(2) { [weak self] in guard let self, self.on, !Paths.exists(self.flag) else { return }; self.end() }          // the window was closed
        // What a task ended with, kept for the phone. On the Mac it is gone after a moment.
        bag = []; Helper.shared.$state.receive(on: RunLoop.main).sink { [weak self] s in guard let self, [.done, .failed].contains(s) else { return }; let h = Helper.shared; self.last = ((s == .failed ? "Problem: " : "") + h.line + (h.facts.isEmpty ? "" : "\n" + h.facts), Date()) }.store(in: &bag)
    }
    private func end() { on = false; watch?.invalidate(); watch = nil; bag = []; door.stop() }
    /// The app quits, but phone control stays switched on for the next start.
    func close() { door.stop() }

    // MARK: what comes in

    /// Codes, keys and passwords stay on the Mac, whatever was asked for. Only an open question goes out word for word, because the yes counts for exactly these words.
    private func safe(_ o: [String: Any]) -> [String: Any] {
        var o = o; let q = Helper.shared.pending.map(words) ?? ""
        for k in ["text", "error"] { if let t = o[k] as? String { o[k] = q.isEmpty ? Secret.hide(t) : t.components(separatedBy: q).map(Secret.hide).joined(separator: q) } }; return o
    }
    private func take(_ tool: String, _ a: [String: Any], _ back: @escaping ([String: Any]) -> Void) {
        func say(_ t: String) { back(["text": t]) }; func no(_ t: String) { back(["error": t]) }
        used = Date(); let h = Helper.shared
        switch tool {
        case "status": more(a["more"] as? String ?? "") { say($0) }
        case "wait": back(state())
        case "stop": h.stop(); if AskStore.shared.busy { AskStore.shared.clear() }; last = nil; asked = false; say("Stopped. Nothing more is clicked.")
        case "do":
            let t = Phone.clean(a["task"] as? String ?? ""); if let w = blocked { no(w); return }
            if let q = h.pending { no("Blinky has a question open first. " + words(q)); return }
            NotchModel.shared.close(); last = nil; asked = false; began = Date(); h.phoneRun(t); back(state())
        case "approve":
            guard let q = h.pending else { no("No question is open any more. Nothing was done."); return }
            guard a["id"] as? String == q.id, Phone.same(a["question"] as? String ?? "", q.text) else { no("That isn't the question that is open now, so nothing was done. " + words(q)); return }
            guard fits(q.text) else { no("This question is too long to check on a phone, so it can only get a yes at the Mac. Nothing was done."); return }
            guard !Helper.isLocked else { no("The Mac is locked, so Blinky can't go on. Nothing was done."); return }
            last = nil; began = Date(); h.reply(true); say("Yes passed on. Call wait for how it went.")
        case "decline":
            guard let q = h.pending else { no("No question is open any more."); return }; guard a["id"] as? String == q.id else { no("That isn't the question that is open now. " + words(q)); return }
            h.reply(false); say("Told Blinky no. Nothing was done.")
        case "screen":
            guard !Helper.isLocked else { no("The Mac is locked, so there is nothing to see."); return }; guard Hands.canSee else { no("Screen Recording isn't allowed for \(Paths.appName) on the Mac. Only someone there can allow it."); return }
            let busy = h.underway; Task.detached { if !busy { _ = Hands.shared.look() }; let p = await Hands.shared.picture(); await MainActor.run { guard let p else { no("The picture didn't work. Try again."); return }; back(["text": "The screen now. Password managers are left out.", "image": p.base64EncodedString()]) } }
        default:
            let o = Phone.order(tool, a); if let b = o.bad { no(b); return }
            act(o) { t, ok in ok ? say(t) : no(t) }
        }
    }
    private var blocked: String? {
        let h = Helper.shared; if !AccountStore.shared.on || Paths.claude == nil { return "Blinky isn't set up: Claude is missing on the Mac." }
        if !Hands.allowed { return "Blinky isn't allowed to use the Mac: Accessibility is off for \(Paths.appName). Only someone at the Mac can allow it." }
        if !h.enabled { return "Blinky is switched off. Switch it on with setting, action blinky, value on, if the user wants that." }
        return Helper.isLocked ? "The Mac is locked. Only the user can unlock it, at the Mac. control and status still work." : nil
    }
    private func fits(_ q: String) -> Bool { q.count <= Phone.longest }
    /// The question in full. One that is too long, or that was cut before, says so: nobody says yes to words they can't see.
    private func words(_ q: (id: String, text: String)) -> String {
        guard fits(q.text) else { return "Blinky asks something too long for the phone. It starts with: \(q.text.prefix(600))…\nid: \(q.id)\nThis is cut, \(q.text.count) letters in all. A yes is only possible at the Mac. decline works." }
        return "Blinky asks: \(q.text)\nid: \(q.id)\nquestion: \(q.text)\nOnly the user can answer: call approve or decline." + (q.text.contains("(more follows)") ? "\nThe question is longer than this. Tell the user that the rest is only on the Mac." : "")
    }
    /// Notifications that went by, without those of password managers.
    private var notices: [(peek: Peek, at: Date)] {
        Live.shared.recent.filter { n in guard case .file(let p) = n.peek.icon, let b = Bundle(url: URL(fileURLWithPath: p))?.bundleIdentifier else { return true }; return Guard.enter(b) == .fine }
    }
    private static func told(_ p: Peek) -> String { Phone.masked(Phone.clean(p.sub.isEmpty ? p.title : p.title + ": " + p.sub)) }
    /// How the task stands. going: ask again in a moment.
    private func state() -> [String: Any] {
        let h = Helper.shared, k = AskStore.shared
        if let q = h.pending { return ["text": words(q)] }
        if h.underway { return ["text": "Blinky is working: \(h.line)" + (h.steps > 0 ? " (step \(h.steps))" : ""), "going": true] }
        if asked { if k.busy { return ["text": "Claude is answering.", "going": true] }; if !k.answer.isEmpty { return ["text": "Answer: " + k.answer] } }
        if let g = h.goal { return ["text": (g.phase == .held ? "On hold: \(g.label)\nIt goes on with control, action task_go_on." : "Still open: \(g.label)\nBlinky goes on by itself when that happens. This can take long, so don't keep calling wait.") + (last.map { "\nLast: " + $0.text } ?? "")] }
        if let l = last { return ["text": l.text.isEmpty ? "Done." : l.text] }
        if Date().timeIntervalSince(began) < 4 { return ["text": "Blinky is starting.", "going": true] }
        return ["text": "Nothing is under way."]
    }

    // MARK: every button and switch

    private func act(_ o: Phone.Order, _ done: @escaping (String, Bool) -> Void) {
        let C = ControlStore.shared, L = Levels.shared, F = FocusStore.shared, M = MediaStore.shared, N = NoteStore.shared, S = ShelfStore.shared, K = AskStore.shared, P = Prefs.shared, h = Helper.shared, panel = NotchModel.shared, t = o.text, v = o.on
        func ok(_ s: String) { done(s, true) }; func no(_ s: String) { done(s, false) }; func onOff(_ s: String) { ok("\(s) is \(v ? "on" : "off").") }
        func find<T>(_ l: [T], _ name: (T) -> String, exact: Bool = false, _ f: (T) -> Void) { let r = Phone.pick(t, l.map(name), exact: exact); if let i = r.at { f(l[i]) } else { no(r.bad) } }
        func item(exact: Bool = false, _ f: (ShelfItem) -> Void) { find(S.items, \.name, exact: exact, f) }
        /// These read the switch first, because a button only turns it over.
        func flip(_ c: Ctl, _ want: Bool, _ s: String) { C.refresh(); after(0.8) { C.set(c, want); ok(s) } }
        func ai(_ f: () -> Void) { guard AccountStore.shared.on, Paths.claude != nil else { no("Claude isn't set up on the Mac."); return }; asked = true; last = nil; f(); ok("Asked. Call wait for the answer.") }
        var secret: Bool { NSPasteboard.general.types?.contains(.init("org.nspasteboard.ConcealedType")) == true }
        func clip() -> String? { secret ? nil : NSPasteboard.general.string(forType: .string).flatMap { $0.isEmpty ? nil : $0 } }
        func music(_ c: String, _ s: String) { guard M.has else { no("Nothing is playing on the Mac."); return }; M.send(c); ok(s) }
        func shelve(_ f: (NSPasteboard) -> Void, own: Bool) { let b = own ? NSPasteboard.withUniqueName() : .general; if own { b.clearContents() }; f(b); let good = S.take(b); if own { b.releaseGlobally() }; good ? ok("On the shelf.") : no("There is nothing to put there.") }
        func accounts(_ f: ([Account]) -> [Account]) { AccountStore.shared.save(f(Account.all)); P.objectWillChange.send(); ok("Accounts: " + Account.all.map(\.name).joined(separator: ", ")) }
        /// The guide and the teleprompter would stay in front of what you asked for.
        func clear() { if panel.setup != nil { panel.setup = nil }; if N.prompting { N.prompting = false; N.playing = false; N.camera = false } }
        func quits(_ f: @escaping () -> Void, _ s: String) { ok(s); after(1.2, f) }
        switch o.act {
        // sound, light and switches
        case .volume: L.setVolume(Double(o.number) / 100); ok("Volume is \(o.number)%.")
        case .louder, .quieter: L.read(); L.setVolume(L.volume + (o.act == .louder ? 0.15 : -0.15)); ok("Volume is \(Int((L.volume * 100).rounded()))%.")
        case .mute: L.setMuted(true); ok("Muted.")
        case .unmute: L.setMuted(false); ok("Sound is on.")
        case .brightness: L.setBrightness(Double(o.number) / 100); ok("Brightness is \(o.number)%.")
        case .dark: C.refresh(); C.set(.dark, v); ok("Dark mode is \(v ? "on" : "off").")
        case .awake:
            if t == "off" { flip(.awake, false, "Awake is off."); return }
            guard let c = C.choices(.awake).first(where: { $0.0 == (t == "on" ? "No limit" : t) }) else { no("That isn't possible on this Mac."); return }; c.1(); ok("Awake: \(c.0).")
        case .power:
            let n = ["normal": "Off", "beast": "On", "low": "Low", "beast 1h": "1 hour", "beast until render": "Until render"][t]; guard C.hasMacctl, let c = C.choices(.beast).first(where: { $0.0 == n }) else { no("This Mac has no power modes."); return }; c.1(); ok("Power: \(t).")
        case .mic_off: flip(.mic, true, "The microphone is off.")
        case .mic_on: flip(.mic, false, "The microphone is on.")
        case .wifi_on: flip(.wifi, true, "Wi-Fi is on.")
        case .wifi_off: ok("Switching Wi-Fi off."); after(1.2) { C.refresh(); after(0.8) { C.set(.wifi, false) } }
        case .hidden_files: flip(.hidden, v, "Hidden files are \(v ? "shown" : "hidden").")
        case .desktop_icons: flip(.desk, !v, "Desktop icons are \(v ? "shown" : "hidden").")
        case .lock: C.tap(.lock); ok("Locked. Only someone at the Mac can unlock it.")
        case .screen_off: C.tap(.saver); ok("The screen goes off. That often locks the Mac too, and then Blinky can't work until someone unlocks it there.")
        case .screenshot: C.tap(.shot); ok("The Screenshot tool is open on the Mac.")
        case .pick_color: C.tap(.picker); ok("Someone at the Mac can pick a color now.")
        case .copy_color: find(C.swatches, { $0 }) { copyText($0); ok("Copied on the Mac: \($0)") }
        case .mirror: if v { clear(); panel.open(pinned: true); C.tap(.mirror) } else { withAnimation(Move.open) { panel.mirror = false } }; onOff("The mirror")
        case .read_aloud: if v, clip() == nil { no("No text is copied on the Mac.") } else { C.set(.read, v); onOff("Reading aloud") }
        case .empty_trash: C.armed = true; C.tap(.trash); ok("Emptying the Trash.")
        // timer
        case .timer: F.start(o.number); ok("Timer: \(o.number) minutes.")
        case .timer_add: guard F.active else { no("No timer is running."); return }; F.add(o.number); ok("\(span(Int(F.left))) left.")
        case .timer_pause: guard F.running else { no("No timer is running."); return }; F.pause(); ok("Timer paused.")
        case .timer_resume: guard F.paused != nil else { no("No timer is paused."); return }; F.resume(); ok("Timer goes on.")
        case .timer_stop: guard F.active else { no("No timer is running."); return }; F.stop(); ok("Timer stopped.")
        case .take_break: F.rest(o.number); ok("Break: \(o.number) minutes.")
        case .skip_break: guard F.resting else { no("There is no break now."); return }; F.skip(); ok("Break skipped.")
        case .timer_length: F.minutes = o.number; Prefs.d.set(o.number, forKey: "focusMinutes"); ok("The timer starts with \(o.number) minutes.")
        case .timer_repeat: F.cycle = v; onOff("Repeat with breaks")
        case .break_cover: P.breakCover = v; onOff("Dimming during breaks")
        // music
        case .play: M.now.playing ? ok("It is playing already.") : music("toggle", "Playing.")
        case .pause: M.now.playing ? music("toggle", "Paused.") : ok("Nothing is playing.")
        case .next: music("next", "Next.")
        case .previous: music("prev", "Previous.")
        case .seek: guard M.has, M.now.duration <= 0 || Double(o.number) <= M.now.duration else { no(M.has ? "It is only \(clock(Int(M.now.duration))) long." : "Nothing is playing on the Mac."); return }; M.seek(Double(o.number)); ok("At \(clock(o.number)).")
        case .music_source: guard M.has else { no("Nothing is playing on the Mac."); return }; M.openSource(); panel.close(); ok("Showing \(M.appName).")
        // notes and teleprompter
        case .note: N.append(t); ok("Added to the notes.")
        case .notes_replace: N.text = t; ok("The notes are replaced.")
        case .notes_copy: guard !N.text.isEmpty else { no("The notes are empty."); return }; copyText(N.text); ok("Notes copied on the Mac.")
        case .notes_paste: guard let s = clip() else { no("No text is copied on the Mac."); return }; N.append(s); ok("Pasted into the notes.")
        case .prompter:
            if t == "start" { guard N.words > 0 else { no("The notes are empty. The teleprompter reads them."); return }; panel.open(.notes, pinned: true); withAnimation(Move.open) { N.prompting = true }; after(1.4) { if N.prompting { N.playing = true } }; ok("The teleprompter runs."); return }
            guard N.prompting else { no("The teleprompter isn't open. Start it first."); return }
            switch t {
            case "stop": withAnimation(Move.open) { N.prompting = false; N.playing = false; N.camera = false }
            case "play": N.playing = true
            case "pause": N.playing = false
            case "rewind": N.rewind += 1
            default: Camera.ask { good in withAnimation(Move.soft) { N.camera = good && !N.camera } }
            }; ok("Teleprompter: \(t).")
        case .prompter_speed: N.speed = 8 + Double(o.number) / 100 * 112; ok("Speed is \(o.number)%.")
        case .prompter_size: N.size = 16 + Double(o.number) / 100 * 32; ok("Text size is \(o.number)%.")
        // shelf and clipboard
        case .shelf_add: shelve({ $0.setString(t, forType: .string) }, own: true)
        case .shelf_paste: guard !secret else { no("What is copied is marked as secret, so it stays off the shelf."); return }; shelve({ _ in }, own: false)
        case .shelf_copy: item { S.copy($0); ok("Copied on the Mac.") }
        case .shelf_show: item { i in guard let u = i.url else { no("That is text, not a file."); return }; NSWorkspace.shared.activateFileViewerSelecting([u]); ok("Shown in Finder.") }
        case .shelf_explain, .shelf_text, .shelf_summarize, .shelf_translate: item { i in ai { S.ask([.shelf_explain: "Explain", .shelf_text: "Get text", .shelf_summarize: "Summarize", .shelf_translate: "Translate"][o.act]!, i) } }
        case .shelf_open: item(exact: true) { i in guard let u = i.url else { no("That is text, not a file."); return }; NSWorkspace.shared.open(u); ok("Opened on the Mac.") }
        case .shelf_remove: item(exact: true) { S.remove($0); ok("Taken off the shelf.") }
        case .shelf_clear: S.clear(); ok("The shelf is empty.")
        case .airdrop: item(exact: true) { i in guard i.url != nil else { no("Only files can go by AirDrop."); return }; S.airdrop([i]); ok("AirDrop is open on the Mac. Someone there chooses who gets it.") }
        case .airdrop_all: guard S.items.contains(where: { $0.url != nil }) else { no("There are no files on the shelf."); return }; S.airdrop(S.items); ok("AirDrop is open on the Mac. Someone there chooses who gets it.")
        case .clip_use: find(ClipStore.shared.items, { $0 }) { ClipStore.shared.use($0); ok("Copied on the Mac.") }
        case .clip_clear: ClipStore.shared.clear(); ok("The clipboard history is empty.")
        case .copy: copyText(t); ok("Copied on the Mac.")
        case .calculate: guard let r = Maths.eval(t.lowercased()) else { no("That is no sum."); return }; ok("\(t) = \(r.formatted(.number.precision(.fractionLength(0...6))))")
        // Claude's page
        case .ask: ai { K.ask(t, "\(t)\n\n(Asked from a phone. Answer in plain words, at most 8 short lines, no headings.)") }
        case .answer_copy: guard !K.answer.isEmpty else { no("There is no answer."); return }; copyText(K.answer); ok("Copied on the Mac.")
        case .answer_clear: K.clear(); asked = false; ok("Cleared.")
        case .rewrite_copied: guard clip() != nil else { no("No text is copied on the Mac."); return }; ai { _ = Commands.perform("humanize") }
        case .chat_open: find(ChatStore.shared.chats, \.title) { c in ChatStore.shared.open(c); panel.close(); ok("Opened on the Mac: \(c.title)") }
        case .chat_hide: find(ChatStore.shared.chats, \.title) { c in ChatStore.shared.remove(c); ok("Off the list until something new happens in it.") }
        case .chats_clear: ChatStore.shared.removeAll(); ok("The list is cleared. Chats that work stay.")
        case .usage_refresh: UsageStore.shared.fetch(now: true); TokenStore.shared.update(minGap: 0); ok("Reading the numbers. Ask for them in a few seconds.")
        // apps and the panel
        case .open:
            guard let a = Commands.app(t) else { no("There is no app called \(t)."); return }; guard Guard.enter(Bundle(url: a.0)?.bundleIdentifier ?? "") == .fine else { no("Password managers stay closed from the phone."); return }
            NSWorkspace.shared.openApplication(at: a.0, configuration: NSWorkspace.OpenConfiguration()); ok("Opening \(a.1).")
        case .quit: let l = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }; find(l, { $0.localizedName ?? "" }, exact: true) { r in r.terminate(); ok("Asked \(r.localizedName ?? "it") to quit. If something isn't saved, it asks at the Mac.") }
        case .panel: let p = Tab(rawValue: t) ?? .home; guard Tab.shown.contains(p) else { no("That page is switched off."); return }; clear(); panel.open(p, pinned: true); ok("The panel shows \(p.title).")
        case .panel_close: clear(); panel.close(); ok("The panel is closed.")
        case .say: Live.shared.flash(Peek(id: "say", icon: .symbol("iphone"), title: t, sub: "From your phone", tint: Color(hex: 0x3D9BFF), mood: .happy), for: 8); ok("Shown on the Mac.")
        case .progress:
            let w = t.split(separator: " ", maxSplits: 2).map(String.init); guard w.count > 1, let n = Double(w[1].replacingOccurrences(of: "%", with: "")), (0...100).contains(n) else { no("Say a name, a percent and a title, such as: film 35 Exporting"); return }
            Live.shared.act(["cmd": "progress", "id": w[0], "value": String(n), "title": w.count > 2 ? w[2] : ""]); ok("Shown: \(w[0]) \(Int(n))%.")
        case .done: let w = t.split(separator: " ", maxSplits: 1).map(String.init); Live.shared.act(["cmd": "done", "id": w[0], "title": w.count > 1 ? w[1] : w[0]]); ok("Shown as done.")
        case .mood: Live.shared.act(["cmd": "mood", "value": t]); ok("The eyes look \(t).")
        case .notice_open: find(notices, { PhoneDesk.told($0.peek) }) { n in clear(); panel.close(); let s = PhoneDesk.told(n.peek); Live.shared.openPeek(n.peek); ok("Opened on the Mac: \(s)") }
        case .notice_close: Live.shared.away(); ok("Closed.")
        // Blinky
        case .bubble_close: guard h.pending == nil else { no("A question is open in it. Use decline or approve."); return }; Bubble.shared.close(); ok("Closed.")
        case .bubble_copy: Bubble.shared.copy(); ok("Copied on the Mac.")
        case .remind, .reminder_done, .agenda_cancel, .agenda_move, .later_job: AgendaDesk.shared.phone(o.act, t, done)
        case .task_go_on: let j = h.goal == nil ? Memory.shared.book.left(named: true, talk: nil, Date()) : nil; guard h.goal?.phase == .held || j != nil else { no(h.goal == nil ? "No task is open." : "The task isn't on hold."); return }; if let w = blocked { no(w); return }; last = nil; began = Date(); if let j { guard h.pickUp(j, mine: false) else { no("That task reached its limit. Only the user at the Mac can start it again."); return } } else { h.resumeGoal() }; ok("Going on. Call wait.")
        case .task_end: guard h.goal != nil else { no("No task is open."); return }; h.endGoal("Stopped the task"); ok("The task is ended.")
        case .watch_end: find(Watch.shared.waits.filter { $0.task == nil }, \.words) { Watch.shared.drop($0.id); ok("It no longer watches for that.") }
        case .listen: if let w = blocked { no(w); return }; h.listen(); ok("Blinky listens at the Mac now.")
        case .stop_listening: guard h.live || h.state == .listening else { no("It isn't listening."); return }; h.stopListening("phone"); ok("The microphone is off.")
        case .voice_check:
            let V = VoiceCheck.shared; guard !V.busy else { no("The voice check runs already."); return }; guard h.pending == nil, !h.underway else { no("Blinky is busy. Wait for it, or stop it first."); return }
            guard Ear.locale(h.tongue).language.languageCode?.identifier == "en" else { no("The voice check is in English. Set language to en-US or en-IN first."); return }
            clear(); V.start(); ok("The voice check opens on the Mac. Someone there reads the lines aloud.")
        case .setup: panel.open(pinned: true); SetupStore.shared.begin(["hello": .hello, "claude": .claude, "pages": .pages, "look": .look][t] ?? .hello, single: t != "hello"); ok("Open on the Mac.")
        case .ask_permissions: h.askAll(); ok("macOS asks on the Mac now. Only someone there can answer.")
        case .blinky: h.enabled = v; if !v { h.stop(); h.stopListening("phone") }; onOff("Blinky")
        case .thinking: h.smart = ["fast": "haiku", "balanced": "sonnet", "smart": "opus"][t]!; ok("Thinking: \(t).")
        case .language: h.tongue = t == "auto" ? "" : t; ok("Language: \(t).")
        case .keep_listening: h.keeps = v; onOff("Keep listening")
        case .listen_limit: h.quiet = ["1": "60", "2": "120", "5": "300", "15": "900", "never": "0"][t]!; ok("It stops listening after: \(t == "never" ? "never" : t + " min").")
        case .ignore_mac_sound: h.clean = v; onOff("Ignoring the Mac's own sound")
        case .watch_screen: h.watches = v; onOff("Watching the screen")
        case .learn: h.learns = v; onOff("Learning")
        case .voice_isolation: h.isolate(); ok("The choice is open on the Mac.")
        case .cursor: h.pace = ["calm": "2.4", "normal": "1", "fast": "0.5"][t]!; ok("Cursor: \(t).")
        case .speak: h.speaks = v; onOff("Speaking")
        case .voice: find(Helper.voices, \.name) { h.voice = $0.id; ok("Voice: \($0.name).") }
        case .bubble_size: Bubble.shared.scale = ["small": 0.85, "normal": 1, "big": 1.25, "bigger": 1.55, "huge": 1.9][t]!; ok("Bubble: \(t).")
        case .rules: h.wishes = t.lowercased() == "none" ? "" : t; h.newRules(); ok(h.wishes.isEmpty ? "Blinky has no standing rules now." : "Blinky's rules: \(h.wishes)")
        case .forget: find(Learn.shared.lessons, LearnedCard.say, exact: true) { Learn.shared.forget($0.id); h.newRules(); ok("Forgotten.") }
        case .forget_all: Learn.shared.forgetAll(); Memory.shared.forgetAll(); Files.forget(); h.newRules(); ok("Everything it learned is forgotten.")
        // look and behaviour
        case .material: guard let l = Look.offered.first(where: { $0.rawValue.lowercased() == t }) else { no("This Mac can't show that. It needs macOS 26."); return }; P.look = l; ok("Material: \(t).")
        case .colors: P.tone = Tone.allCases.first { $0.rawValue.lowercased() == t } ?? .auto; panel.host?.apply(); ok("Colors: \(t).")
        case .opens: P.hoverDelay = ["fast": 0, "normal": 0.08, "slow": 0.3][t]!; ok("Opens: \(t).")
        case .eyes: P.buddy = v; onOff("Eyes")
        case .glow: P.glow = v; onOff("Glow")
        case .sounds: P.sounds = v; onOff("Sounds")
        case .trackpad_taps: P.haptics = v; onOff("Trackpad taps")
        case .last_page: P.rememberTab = v; onOff("Reopen on the last page")
        case .show_blinkline: P.island = v; panel.host?.apply(); onOff("Blinkline at the top of the screen")
        case .show_chats: P.peekChats = v; onOff("Showing chats")
        case .show_music: P.peekMusic = v; Live.shared.changed(); onOff("Showing music")
        case .show_mac: P.peekMac = v; onOff("Showing charger and speakers")
        case .clipboard_history:
            let n = ClipStore.shared.items.count; guard v || n == 0 else { no("Switching it off deletes the \(n) copied things in it. Use sure, action clip_clear, first."); return }
            P.clipboard = v; ClipStore.shared.sync(); onOff("Clipboard history")
        case .full_screen: P.fullScreen = v; panel.host?.apply(); onOff("Use over full screen apps")
        case .card_show, .card_hide:
            let c = ["usage": HomeCard.usage, "now": .now, "ask": .ask, "switches": .switches, "levels": .levels][t]!; guard HomeCard.possible.contains(c) else { no("That card isn't possible now."); return }; c.set(o.act == .card_show); ok("\(c.rawValue) is \(c.on ? "shown" : "hidden") on Home.")
        case .page_show: P.hiddenPages.remove(t); ok("The page \(t) is shown.")
        case .page_hide: P.hiddenPages.insert(t); if panel.tab.rawValue == t { panel.go(.settings) }; ok("The page \(t) is hidden.")
        case .notifications: NoticeStore.shared.set(v); onOff("Showing notifications")
        case .start_with_mac: LoginItem.set(v); LoginItem.on == v ? onOff("Start with the Mac") : no("macOS didn't take that. Change it on the Mac.")
        case .widgets: if CardsControl.shared.hidden == v { CardsControl.shared.toggle() }; onOff("Widgets")
        case .chat_alerts: ClaudeHook.set(v) ? onOff("Telling when a chat needs you") : no("Claude Code's settings file couldn't be changed.")
        case .account_rename, .account_color:
            guard let p = Phone.pair(t) else { no("Write it as: name > new"); return }; let r = Phone.pick(p.0, Account.all.map(\.name)); guard let i = r.at else { no(r.bad); return }
            if o.act == .account_rename { accounts { var l = $0; l[i].name = String(p.1.prefix(60)); return l }; return }
            let x = p.1.replacingOccurrences(of: "#", with: ""); guard x.count == 6, let n = Int(x, radix: 16) else { no("A color looks like #7B85FF."); return }; accounts { var l = $0; l[i].hex = n; return l }
        case .account_add: guard Account.all.count < 4 else { no("Four accounts are the most."); return }; accounts { $0 + [Account(name: t, hex: Account.palette[$0.count % Account.palette.count], app: "/Applications/Claude.app", profiles: [])] }
        case .account_remove: guard Account.all.count > 1 else { no("The last one can't go. Switch claude_pages off instead."); return }; find(Account.all, \.name, exact: true) { a in accounts { $0.filter { $0 != a } } }
        case .claude_pages: AccountStore.shared.save(v ? (Account.all.isEmpty ? AccountStore.find() : Account.all) : []); if AccountStore.shared.on { ChatStore.shared.start(); Reroute.shared.start(); UsageStore.shared.fetch() }; P.objectWillChange.send(); AccountStore.shared.on == v ? onOff("Claude's pages") : no("No Claude was found on the Mac.")
        // the end of it
        case .phone_off: quits({ self.set(false) }, "Phone control ends now. Switch it on again on the Mac, on Blinky's page.")
        case .quit_blinkline: quits({ self.set(false); NightDesk.shared.quit(); NSApp.terminate(nil) }, "Blinkline quits now, and phone control with it.")
        }
    }

    // MARK: looking

    private func more(_ what: String, _ done: @escaping (String) -> Void) {
        let h = Helper.shared, F = FocusStore.shared, M = MediaStore.shared, B = Battery.shared, P = Prefs.shared, L = Levels.shared, C = ControlStore.shared, K = AskStore.shared
        func yn(_ b: Bool) -> String { b ? "on" : "off" }; func lines(_ l: [String], _ none: String) { done(l.isEmpty ? none : l.joined(separator: "\n")) }; func cut(_ s: String, _ n: Int) -> String { s.count > n ? String(s.prefix(n)) + "…" : s }
        func chat(_ c: Chat) -> String { "\([ChatState.needs: "needs you", .working: "working", .done: "done", .idle: "quiet"][c.state]!): \(c.title)" + (c.note.isEmpty ? "" : " (\(cut(c.note, 160)))") }
        switch what {
        case "agenda": let d = AgendaDesk.shared; done(d.agenda.full(Date(), d.cal, trouble: d.trouble))
        case "chats": lines(ChatStore.shared.chats.prefix(30).map { chat($0) + " · \($0.account), \(ago($0.since))" }, "No Claude chats are open.")
        case "notices": lines(notices.map { "\(PhoneDesk.told($0.peek)) · \(ago($0.at))" }, "No notifications since Blinkline started. Only those that Blinkline itself shows are here.")
        case "answer": done(K.busy ? "Claude is still answering: \(K.question)" : K.answer.isEmpty ? "There is no answer." : "\(K.question)\n\(K.answer)")
        case "usage":
            var l: [String] = []
            for a in Account.all {
                let u = UsageStore.shared[a]; if u.limits.isEmpty { l.append("\(a.name): \(u.error ?? "no numbers yet")") }
                for x in u.limits { var t = "\(a.name) \(x.title): \(Int(x.now))% used, resets \(dayTime(x.reset))"; if let r = x.runsOut { t += ", runs out in \(span(Int(r)))" } else if let p = x.projected, !x.lapsed { t += ", about \(Int(min(99, p)))% by then" }; l.append(t) }
                let days = TokenStore.shared.days[a.name] ?? [:], now = TokenStore.day(Date().timeIntervalSince1970), week = days.filter { $0.key > now - 7 && $0.key <= now }.values.reduce(0, +)
                if week > 0 { l.append("  New tokens: \(shortCount(days[now] ?? 0)) today, \(shortCount(week)) in 7 days") }
                let m = (TokenStore.shared.models[a.name] ?? [:]).sorted { $0.value > $1.value }.prefix(4).map { "\($0.key) \(shortCount($0.value))" }; if !m.isEmpty { l.append("  7 days: " + m.joined(separator: ", ")) }
            }
            let d = HelperUsage.shared.today, w = HelperUsage.shared.week; l.append("Blinky today: \(d.tasks) tasks, \(d.instant) without Claude, \(shortCount(d.fresh)) new tokens"); l.append("Blinky in 7 days: \(w.tasks) tasks, \(shortCount(w.fresh)) new tokens")
            if let p = HelperUsage.shared.share { l.append("Blinky's own part of the week: \(Int(p.rounded()))%") }; lines(l, "No plan numbers are known.")
        case "notes": let t = NoteStore.shared.text; done(t.isEmpty ? "The notes are empty." : cut(t, 12000))
        case "shelf": lines(ShelfStore.shared.items.map { cut($0.name, 200) + ($0.path == nil ? " (text)" : "") }, "The shelf is empty.")
        case "clipboard": P.clipboard ? lines(ClipStore.shared.items.map { Secret.looks($0) ? "(one word that looks like a password, only on the Mac)" : cut(Phone.clean(Secret.hide($0)), 300) }, "Nothing was copied yet.") : done("The clipboard history is off.")
        case "learned":
            var l = Learn.shared.lessons.map(LearnedCard.say); if Learn.shared.ready > 0 { l.append("\(Learn.shared.ready) habits, done at once") }
            for w in Watch.shared.waits where w.task == nil { l.append("Watching \(w.app) \(w.gone ? "until this is gone" : "for"): \(w.words)") }; lines(l, "It has learned nothing yet and watches nothing.")
        case "history": lines(h.past.map { "\(cut($0.ask, 120)): \(cut($0.answer, 300))" }, "No tasks yet.")
        case "focus":
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; let days: [String] = (0..<7).map { f.string(from: Date().addingTimeInterval(-86400 * Double($0))) }
            let mins: [Int] = days.map { F.log[$0] ?? 0 }; var l: [String] = zip(days, mins).filter { $0.1 > 0 }.map { "\($0.0): \($0.1) min" }; l.insert("Focus today \(mins[0]) min, 7 days \(mins.reduce(0, +)) min", at: 0); done(l.joined(separator: "\n"))
        case "health":
            func pct(_ x: Double) -> String { "\(Int(x * 100))%" }; func rate(_ x: Double) -> String { "\(bytes(UInt64(max(0, x)))) a second" }
            let H = Health.shared; H.begin(); after(2.6) {
                H.end(); var l: [String] = [H.verdict.0]
                l.append("Processor \(pct(H.cpu))" + (H.fan > 0 ? ", fan \(H.fan) rpm" : "")); l.append("Memory \(pct(H.mem)) of \(bytes(H.ram)), \(bytes(H.swap)) swapped to disk")
                l.append("Disk \(pct(H.disk)) full, \(bytes(H.diskFree)) free"); l.append("Network: \(rate(H.down)) down, \(rate(H.up)) up")
                if B.present { l.append("Battery \(B.level)%" + (B.charging ? ", charging" : "") + (B.minutes.map { ", \(span($0 * 60)) " + (B.charging ? "to full" : "left") } ?? "")) }
                l.append("Most memory: " + H.apps.prefix(6).map { "\($0.name) \(bytes($0.mem))" }.joined(separator: ", ")); done(l.joined(separator: "\n"))
            }
        case "controls":
            C.refresh(); after(0.9) {
                var l = ["Volume \(Int(L.volume * 100))%\(L.muted ? ", muted" : "") on \(L.device)", "Brightness \(Int(L.brightness * 100))%"]; let show: [Ctl] = [.awake, .beast, .dark, .wifi, .mic, .low, .desk, .hidden, .read]
                for c in C.available where show.contains(c) { l.append("\(c.title): " + (C.sub[c] ?? yn(C.on[c] ?? false))) }
                let N = NoteStore.shared, s = Int(((N.speed - 8) / 112 * 100).rounded()), z = Int(((N.size - 16) / 32 * 100).rounded()); l.append("Teleprompter: \(N.prompting ? "open" : "closed"), speed \(s)%, size \(z)%")
                if !C.swatches.isEmpty { l.append("Picked colors: " + C.swatches.joined(separator: ", ")) }; done(l.joined(separator: "\n"))
            }
        case "settings":
            func key(_ m: [String: String], _ v: String) -> String { m.first { $0.value == v }?.key ?? v }
            let a: [(Phone.Act, String)] = [(.blinky, yn(h.enabled)), (.thinking, key(["fast": "haiku", "balanced": "sonnet", "smart": "opus"], h.smart)), (.language, h.tongue.isEmpty ? "auto" : h.tongue), (.keep_listening, yn(h.keeps)), (.listen_limit, key(["1": "60", "2": "120", "5": "300", "15": "900", "never": "0"], h.quiet)), (.ignore_mac_sound, yn(h.clean)), (.watch_screen, yn(h.watches)), (.learn, yn(h.learns)), (.voice_isolation, yn(h.isolated)), (.cursor, key(["calm": "2.4", "normal": "1", "fast": "0.5"], h.pace)), (.speak, yn(h.speaks)), (.voice, (Helper.voices.first { $0.id == h.voice } ?? Helper.voices.first)?.name ?? "none"), (.bubble_size, "\(Double(Bubble.shared.scale))"), (.rules, h.wishes.isEmpty ? "none" : h.wishes)]
            let b: [(Phone.Act, String)] = [(.timer_length, "\(F.minutes)"), (.timer_repeat, yn(F.cycle)), (.break_cover, yn(P.breakCover)), (.material, P.look.rawValue), (.colors, P.tone.rawValue), (.opens, P.hoverDelay < 0.05 ? "fast" : P.hoverDelay < 0.2 ? "normal" : "slow"), (.eyes, yn(P.buddy)), (.glow, yn(P.glow)), (.sounds, yn(P.sounds)), (.trackpad_taps, yn(P.haptics)), (.last_page, yn(P.rememberTab)), (.show_blinkline, yn(P.island)), (.show_chats, yn(P.peekChats)), (.show_music, yn(P.peekMusic)), (.show_mac, yn(P.peekMac)), (.clipboard_history, yn(P.clipboard)), (.full_screen, yn(P.fullScreen))]
            let c: [(Phone.Act, String)] = [(.notifications, yn(NoticeStore.shared.on)), (.start_with_mac, yn(LoginItem.on)), (.widgets, yn(!CardsControl.shared.hidden)), (.chat_alerts, yn(ClaudeHook.on))]
            var l: [String] = (a + b + c).map { "\($0.0.rawValue): \($0.1)" }
            l.append("voices: " + Helper.voices.map { $0.name }.joined(separator: ", ")); l.append("pages shown: " + Tab.shown.map { $0.rawValue }.joined(separator: ", "))
            l.append("cards on Home: " + HomeCard.possible.filter { $0.on }.map { $0.rawValue }.joined(separator: ", ")); l.append("accounts: " + Account.all.map { $0.name }.joined(separator: ", "))
            l.append("allowed by macOS: Accessibility \(yn(Hands.allowed)), Screen Recording \(yn(Hands.canSee))"); done(l.joined(separator: "\n"))
        default:
            var l = [state()["text"] as? String ?? ""]; if let w = blocked { l.append(w) }; if h.live { l.append("Blinky is listening at the Mac.") }
            if B.present { l.append("Battery \(B.level)%" + (B.charging ? ", charging" : "")) }; if F.active { l.append("\(F.resting ? "Break" : "Timer"): \(span(Int(F.left))) left" + (F.paused != nil ? ", paused" : "")) }
            if M.has { l.append("\(M.now.playing ? "Playing" : "Paused"): \(M.now.title)" + (M.now.artist.isEmpty ? "" : " by \(M.now.artist)")) }
            l += notices.filter { Date().timeIntervalSince($0.at) < 900 }.prefix(3).map { "Notification: \(PhoneDesk.told($0.peek)) (\(ago($0.at)))" }
            l += ChatStore.shared.chats.filter { $0.state != .idle }.prefix(6).map { "Chat " + chat($0) }; done(l.joined(separator: "\n"))
        }
    }
}

/// The switch on Blinky's page.
struct PhoneCard: View {
    @ObservedObject private var p = PhoneDesk.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Toggle2("Use it from your phone", p.trouble.isEmpty ? "Through the Claude app, with your own Claude account" : p.trouble, p.on) { p.set($0) }
            if p.on { Text("On the phone, open the Claude app, tap Code and choose Blinky. Keep the Terminal window open that just appeared. Closing it, or this switch, ends it.\(p.used.map { " Last used \(ago($0))." } ?? "")").quiet(11.5).fixedSize(horizontal: false, vertical: true) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 8).card(18)
    }
}
