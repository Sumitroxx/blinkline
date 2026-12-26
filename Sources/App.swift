// App: starts everything and owns the menu bar item.
import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox

@main enum Main {
    static func main() {
        signal(SIGPIPE, SIG_IGN)          // a helper program that has just died must not take the notch with it when something is still written to it
        if CommandLine.arguments.contains("--phone") { Phone.run(Paths.share) }          // the tools for Claude on your phone, see Phone
        if CommandLine.arguments.contains("--self-test") { SelfTest.run() }
        if #available(macOS 26, *), CommandLine.arguments.contains("--second-ear") { SelfTest.secondEar() }
        if let i = CommandLine.arguments.firstIndex(of: "--voices") {          // which voices the notch can really speak with
            let f = CommandLine.arguments[i + 1]; let all = Speaker.find("en_IN"); var o = all.map { "\($0.id) = \($0.name)" }.joined(separator: ", ") + "\n"
            for v in all { let t = Date(), p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-v", v.id, "-o", f + v.id + ".aiff", "Done, shall I send it?"]; try? p.run(); p.waitUntilExit(); o += "\(v.id): \((try? FileManager.default.attributesOfItem(atPath: f + v.id + ".aiff")[.size] as? Int) ?? 0) bytes in \(String(format: "%.2f", Date().timeIntervalSince(t))) s\n" }
            try? o.write(toFile: f, atomically: true, encoding: .utf8); exit(0)
        }
        if CommandLine.arguments.contains("--rehearse") { SelfTest.rehearse() }
        if CommandLine.arguments.contains("--judge") { Judge.run() }; if CommandLine.arguments.contains("--flow") { Flow.run() }
        if CommandLine.arguments.contains("--speed") { SelfTest.speed() }
        if let i = CommandLine.arguments.firstIndex(of: "--look") {            // what Claude would get to read of an app, also when it isn't in front
            let id = CommandLine.arguments.count > i + 1 ? CommandLine.arguments[i + 1] : ""; Hands.pretend = id.isEmpty ? nil : NSRunningApplication.runningApplications(withBundleIdentifier: id).first ?? NSWorkspace.shared.runningApplications.first { $0.localizedName == id || $0.bundleURL?.deletingPathExtension().lastPathComponent == id }
            AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1); let H = Hands.shared; var s = ""; for k in 0..<3 { let t = Date(); s = H.look(new: k == 0); print(String(format: "look %d: %.0f ms, %d letters, %d lines, %d controls%@", k, Date().timeIntervalSince(t) * 1000, s.count, s.split(separator: "\n").count, H.items?.count ?? 0, H.cut ? ", cut" : "")) }; print(s)
            if CommandLine.arguments.contains("page") { let t = Date(), p = H.page(0); print(String(format: "== page: %.0f ms, %d letters", Date().timeIntervalSince(t) * 1000, p.count)); print(p.prefix(3000)) }; exit(0)
        }
        if CommandLine.arguments.contains("--dump-helper") { print(String(decoding: try! JSONSerialization.data(withJSONObject: ["prompt": Helper.prompt, "tools": Helper.tools]), as: UTF8.self)); exit(0) }
        if CommandLine.arguments.contains("--accounts") {      // shows which running Claude belongs to which account
            for a in Account.all { let r = ChatStore.process(of: a); print("\(a.name): app \(a.appURL?.path ?? "not found"), running as \(r.map { "\($0.processIdentifier) \($0.bundleURL?.path ?? "")" } ?? "nothing")") }; return
        }
        let app = NSApplication.shared; let d = AppDelegate(); app.delegate = d
        app.setActivationPolicy(.accessory); withExtendedLifetime(d) { app.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let notch = NotchController(), status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var bag = Set<AnyCancellable>(), clockTick: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        // Only one notch at a time: two would both listen, and macOS would ask for the microphone twice.
        if !Helper.testing, let id = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).map(\.processIdentifier).filter { $0 != getpid() }
            func there() -> Bool { others.contains { kill($0, 0) == 0 } }
            let t = Date(); while Keeper.mine, there(), Date().timeIntervalSince(t) < 4 { usleep(50_000) }          // the copy that handed over is just leaving
            if there() || Keeper.handOver() { exit(0) }
        }
        Parts.unpack()
        CardsControl.shared.show(); UsageStore.shared.start(); ChatStore.shared.start(); MediaStore.shared.start(); Levels.shared.start(); Battery.shared.start()
        notch.start(); Live.shared.start(); Reroute.shared.start(); NoticeStore.shared.start(); Helper.shared.start(); AgendaDesk.shared.start(); if !Helper.testing, Helper.shared.enabled, let j = Memory.shared.book.left(named: false, talk: nil, Date()), j.why.isEmpty { after(4) { if Helper.shared.goal == nil, !Helper.shared.busy, NightDesk.shared.list.allSatisfy({ $0.over || Memory.clean($0.ask, 600) != j.ask }) { Bubble.shared.say("I was interrupted", "Say “go on”, or ask what I was doing") } } }; PhoneDesk.shared.start(); NightDesk.shared.start(); ClipStore.shared.sync()
        status.button?.target = self; status.button?.action = #selector(clicked); status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp]); title()
        UsageStore.shared.$usage.receive(on: RunLoop.main).sink { [weak self] _ in self?.title(); Live.shared.remood(); CardsControl.shared.render() }.store(in: &bag)
        ChatStore.shared.$chats.receive(on: RunLoop.main).sink { _ in Live.shared.remood() }.store(in: &bag)
        Helper.shared.$live.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] _ in self?.title() }.store(in: &bag)
        MediaStore.shared.$now.map(\.playing).removeDuplicates().receive(on: RunLoop.main).sink { _ in Live.shared.changed() }.store(in: &bag)
        Publishers.Merge3(FocusStore.shared.$end.map { _ in () }, FocusStore.shared.$resting.map { _ in () }, Prefs.shared.$breakCover.map { _ in () })
            .receive(on: RunLoop.main).sink { BreakCover.shared.update() }.store(in: &bag)
        Prefs.shared.$minutes.dropFirst().receive(on: RunLoop.main).sink { _ in UsageStore.shared.schedule() }.store(in: &bag)
        Prefs.shared.$autoHide.dropFirst().receive(on: RunLoop.main).sink { _ in Live.shared.changed() }.store(in: &bag)
        clockTick = every(60) { UsageStore.shared.objectWillChange.send(); TokenStore.shared.update(minGap: 600) }     // countdowns move on
        after(6) { TokenStore.shared.update() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in after(3) { UsageStore.shared.fetch() } }
        HotKeys.shared.add(kVK_ANSI_N, controlKey | optionKey) { NotchModel.shared.open ? NotchModel.shared.close() : NotchModel.shared.open(pinned: true) }
        HotKeys.shared.add(kVK_ANSI_L, controlKey | optionKey) { Helper.shared.toggleListening("shortcut") }
        HotKeys.shared.add(kVK_ANSI_K, controlKey | optionKey) { NotchModel.shared.open(.claude, pinned: true) }
        if Helper.bench, let t = ProcessInfo.processInfo.environment["BLINKLINE_TASK"] {            // for testing: one or more tasks, split by |
            setbuf(stdout, nil); if ProcessInfo.processInfo.environment["BLINKLINE_LIVE"] != nil { Helper.shared.rehearseLive(true) }; let t0 = Date(); var last = "", todo = t.split(separator: "|").map(String.init), quiet = Date(), asked = Date()
            Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
                let h = Helper.shared, l = "\(h.state) \(h.line)"; if l != last { last = l; asked = Date(); print(String(format: "%.2f", Date().timeIntervalSince(t0)), l) }
                if h.busy || h.live && !h.idle { quiet = max(quiet, Date()); if h.state == .asking, Date().timeIntervalSince(asked) > 15 { print("nobody answered, so No"); h.reply(false) } }
                else if Date().timeIntervalSince(quiet) > (Double(ProcessInfo.processInfo.environment["BLINKLINE_GAP"] ?? "") ?? 3) {
                    if todo.isEmpty { print("all done"); exit(0) }; let n = todo.removeFirst(); quiet = Date(); print("== \(n)")
                    if ProcessInfo.processInfo.environment["BLINKLINE_LIVE"] != nil { if !h.live { h.rehearseLive(true) }; quiet = Date().addingTimeInterval(h.hearWords(n) + 1); after(Double(n.split(separator: " ").count) * 0.26) { print(String(format: "%.2f", Date().timeIntervalSince(t0)), "(last word)") } } else { h.run(n) }          // spoken word by word, or typed
                }
            }
        }
        if !Prefs.shared.ready { after(1) { NotchModel.shared.open(.home, pinned: true); SetupStore.shared.begin(.hello, single: false) } }
        if Prefs.shared.ready, Keeper.clicked { after(1) { NotchModel.shared.open(pinned: true) } }
        if let t = ProcessInfo.processInfo.environment["BLINKLINE_OPEN"] { after(1.5) { NotchModel.shared.open(Tab(rawValue: t), pinned: true) } }     // for testing
    }
    func applicationWillTerminate(_ n: Notification) { NoteStore.shared.write(); Memory.shared.flush(); PhoneDesk.shared.close() }
    /// Clicking the icon while the notch is already running opens it.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { NotchModel.shared.open(pinned: true); return false }

    private func title() {
        let p = Account.all.compactMap { a in UsageStore.shared[a].five.map { "\(a.name.prefix(1).uppercased()) \(Int($0.now))" } }
        let b = status.button, on = Helper.shared.live; b?.image = on ? NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "Listening")?.withSymbolConfiguration(.init(paletteColors: [.systemOrange])) : nil; b?.imagePosition = .imageLeading
        b?.title = p.isEmpty ? "✦" : "✦ " + p.joined(separator: " · ")
    }
    /// The menu bar item is a normal Mac menu; everything inside the notch stays inside the notch.
    @objc private func clicked() { let m = menu(); status.menu = m; status.button?.performClick(nil); status.menu = nil }
    private func menu() -> NSMenu {
        let m = NSMenu(), P = Prefs.shared
        @discardableResult func add(_ t: String, to x: NSMenu, on: Bool? = nil, _ f: @escaping () -> Void) -> NSMenuItem { let i = Item(t, f); if let on { i.state = on ? .on : .off }; x.addItem(i); return i }
        func sub(_ t: String, _ f: (NSMenu) -> Void) { let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""), s = NSMenu(); f(s); i.submenu = s; m.addItem(i) }
        if Helper.shared.enabled { add(Helper.shared.live ? "Stop listening" : "Start listening", to: m) { Helper.shared.toggleListening("menu") } }
        add("Open Blinkline", to: m) { NotchModel.shared.open(pinned: true) }
        add("Show Blinkline", to: m, on: P.island) { [weak self] in P.island.toggle(); self?.notch.apply() }
        add("Settings", to: m) { NotchModel.shared.open(.settings, pinned: true) }
        m.addItem(.separator())
        m.addItem(.separator()); add(NightDesk.shared.soon.map { "Quit (no job at \(Night.clock($0)))" } ?? "Quit", to: m) { NightDesk.shared.quit(); NSApp.terminate(nil) }
        return m
    }
    private final class Item: NSMenuItem {
        private let f: () -> Void
        init(_ t: String, _ f: @escaping () -> Void) { self.f = f; super.init(title: t, action: #selector(go), keyEquivalent: ""); target = self }
        required init(coder: NSCoder) { fatalError() }
        @objc private func go() { f() }
    }
}
