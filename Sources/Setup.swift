// Setup: the short first-time guide. It looks at the Mac, suggests what fits, and can be opened again from Settings.
import AppKit
import SwiftUI

enum SetupStep: Int, CaseIterable { case hello, claude, pages, look, done }

/// Draft of the accounts while they are being edited.
final class SetupStore: ObservableObject {
    static let shared = SetupStore()
    struct Draft: Identifiable { let id = UUID(); var a: Account }
    @Published var drafts: [Draft] = []
    @Published var uses = true
    @Published var alerts = true
    @Published var single = false
    @Published var blinky = false
    var found: [Account] = []

    func begin(_ s: SetupStep, single one: Bool) {
        found = Account.all.isEmpty ? AccountStore.find() : Account.all
        drafts = found.map { Draft(a: $0) }; uses = !found.isEmpty; alerts = Prefs.shared.ready ? ClaudeHook.on : true; single = one; blinky = false
        withAnimation(Move.open) { NotchModel.shared.setup = s }
    }
    func add() { withAnimation(Move.tab) { drafts.append(Draft(a: Account(name: "Claude \(drafts.count + 1)", hex: Account.palette[drafts.count % Account.palette.count], app: "/Applications/Claude.app", profiles: []))) } }
    func color(_ id: UUID) {
        guard let i = drafts.firstIndex(where: { $0.id == id }) else { return }; let p = Account.palette, n = p.firstIndex(of: drafts[i].a.hex) ?? -1
        haptic(); withAnimation(Move.pop) { drafts[i].a.hex = p[(n + 1) % p.count] }
    }
    /// Saves the Claude step. Also switches on everything that was waiting for an account.
    func saveClaude() {
        AccountStore.shared.save(uses ? drafts.map(\.a) : [])
        if uses, !drafts.isEmpty { if alerts != ClaudeHook.on, !ClaudeHook.set(alerts) { ControlStore.shared.say("Couldn't change Claude Code's settings") } } else if ClaudeHook.on, !Paths.legacy { ClaudeHook.set(false) }
        if AccountStore.shared.on { ChatStore.shared.start(); Reroute.shared.start(); UsageStore.shared.fetch(force: true); after(2) { TokenStore.shared.update(minGap: 0) } }
        UsagePage.pick = Account.first.name; Prefs.shared.objectWillChange.send()
    }
    func next() {
        haptic(); let m = NotchModel.shared; guard let s = m.setup else { return }
        if s == .claude { saveClaude() }
        if single { finish(); return }
        guard let n = SetupStep(rawValue: s.rawValue + 1) else { finish(); return }
        withAnimation(Move.tab) { m.setup = n }
        if n == .done { Live.shared.feel(.happy, 4); after(0.35) { Live.shared.sparkle() } }
    }
    func back() { haptic(); if let s = NotchModel.shared.setup, let p = SetupStep(rawValue: s.rawValue - 1) { withAnimation(Move.tab) { NotchModel.shared.setup = p } } }
    /// Leaves one step that was opened on its own, without saving it.
    func cancel() { haptic(); withAnimation(Move.open) { NotchModel.shared.setup = nil }; NotchModel.shared.unpin() }
    func finish() {
        Prefs.shared.ready = true
        withAnimation(Move.open) { NotchModel.shared.setup = nil }; if !single { NotchModel.shared.close() } else { NotchModel.shared.unpin() }
        if blinky, !single {
            blinky = false; let asked = Prefs.d.bool(forKey: "helperAsked"); Helper.shared.enabled = true
            if Hands.allowed { after(1.2) { Bubble.shared.say("Blinky is on", "Tap the right Option key and say: open Safari") } } else if asked { after(0.5) { NotchModel.shared.open(.helper, pinned: true) } }
        }
    }
}

struct SetupPage: View {
    @ObservedObject private var model = NotchModel.shared
    @ObservedObject private var s = SetupStore.shared
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var live = Live.shared
    var body: some View {
        let step = model.setup ?? .done
        VStack(spacing: 16) {
            Group {
                switch step {
                case .hello: hello
                case .claude: claude
                case .pages: pages
                case .look: look
                case .done: done
                }
            }.id(step).transition(.modifier(active: Haze(amount: 1, x: 40, y: 0), identity: Haze(amount: 0, y: 0)))
            ZStack {
                if !s.single { HStack(spacing: 6) { ForEach(SetupStep.allCases, id: \.self) { i in Capsule().fill(.primary.opacity(i == step ? 0.9 : 0.22)).frame(width: i == step ? 18 : 6, height: 6) } } }
                HStack {
                    if s.single { if step == .claude { Chip("Cancel") { s.cancel() } } } else if step != .hello { Chip("Back") { s.back() } }
                    Spacer()
                    Button { s.next() } label: { Text(s.single ? (step == .claude ? "Save" : "Done") : step == .hello ? "Set it up" : step == .done ? "Start using it" : "Continue").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 20).frame(height: 36).background(Color(hex: 0x3D7BFF).gradient, in: Capsule()) }.buttonStyle(Press()).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(.horizontal, 14).padding(.top, 2)
    }
    private func title(_ t: String, _ n: String) -> some View { VStack(spacing: 4) { Text(t).font(.system(size: 21, weight: .bold)); Text(n).quiet(13).multilineTextAlignment(.center) }.frame(maxWidth: .infinity) }

    private var hello: some View {
        VStack(spacing: 20) {
            Buddy(mood: live.mood, size: 3, color: .primary).frame(height: 70).padding(.top, 6)
            title("Hi, I live up here", "I'm a small line at the top of your screen. Move your pointer to me and I open.")
        }.frame(height: 176)
    }
    private var claude: some View {
        VStack(spacing: 14) {
            title(s.found.isEmpty ? "Do you use Claude?" : s.found.count == 1 ? "I found Claude" : "I found \(s.found.count) Claude accounts",
                  s.found.isEmpty ? "I didn't find it on this Mac. That's fine: everything else works without it." : "Names and colors are only for you. Click a dot to change its color.")
            VStack(spacing: 6) {
                Toggle2("Show Claude's pages", "Live chats, a box to ask, and Blinky, the voice helper", s.uses) { v in s.uses = v; if v, s.drafts.isEmpty { s.add() } }
                if s.uses {
                    ForEach($s.drafts) { $d in
                        HStack(spacing: 11) {
                            Button { s.color(d.id) } label: { Circle().fill(Color(hex: d.a.hex).gradient).frame(width: 20, height: 20) }.buttonStyle(Press(scale: 0.8)).accessibilityLabel("Change color")
                            TextField("Name", text: $d.a.name).textFieldStyle(.plain).font(.system(size: 13.5, weight: .semibold)).takesKeys()
                            if s.drafts.count > 1 { Chip("", icon: "xmark", label: "Remove this account") { let id = d.id; withAnimation(Move.tab) { s.drafts.removeAll { $0.id == id } } } }
                        }.padding(.leading, 13).padding(.trailing, 6).frame(height: 40).background(.primary.opacity(0.07), in: Capsule())
                    }
                    HStack { if s.drafts.count < 4 { Chip("Add an account", icon: "plus") { s.add() } }; Spacer() }
                    Toggle2("Tell me when a chat needs me", "Adds Blinkline to Claude Code's own settings, and keeps a copy of the old ones", s.alerts) { s.alerts = $0 }
                }
            }.padding(.horizontal, 14).padding(.vertical, 10).card()
        }
    }
    private var pages: some View {
        VStack(spacing: 14) {
            title("Pick your pages", "You can change this any time in Settings.")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Tab.allCases.filter { $0 != .settings && $0 != .home && $0.possible }) { t in
                    let on = !prefs.hiddenPages.contains(t.rawValue)
                    Button { haptic(); withAnimation(Move.pop) { if on { prefs.hiddenPages.insert(t.rawValue) } else { prefs.hiddenPages.remove(t.rawValue) } } } label: {
                        HStack(spacing: 10) {
                            Image(systemName: t.symbol).font(.system(size: 14, weight: .semibold)).frame(width: 22)
                            VStack(alignment: .leading, spacing: 0) { Text(t.title).font(.system(size: 13, weight: .semibold)); Text(t.about).font(.system(size: 11)).foregroundStyle(.primary.opacity(0.65)).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
                            Spacer(minLength: 0); Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 15, weight: .semibold)).foregroundStyle(on ? Color(hex: 0x3D9BFF) : .primary.opacity(0.3)).contentTransition(.symbolEffect(.replace))
                        }.padding(.horizontal, 12).frame(height: 54).card(16, hover: on).opacity(on ? 1 : 0.6)
                    }.buttonStyle(Press()).accessibilityValue(on ? "On" : "Off")
                }
            }
        }
    }
    private var look: some View {
        VStack(spacing: 14) {
            title("Make it yours", "It changes right away, so just try them.")
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 7) { Text("Material").quiet(); Segments(items: Look.offered.map { ($0, $0.rawValue) }, pick: $prefs.look) }
                VStack(alignment: .leading, spacing: 7) { Text("Colors").quiet(); Segments(items: Tone.allCases.map { ($0, $0.rawValue) }, pick: Binding(get: { prefs.tone }, set: { prefs.tone = $0; model.host?.apply() })) }
            }.padding(14).frame(maxWidth: .infinity).card()
            VStack(spacing: 3) {
                Toggle2("Eyes", "They follow you and show the mood", prefs.buddy) { prefs.buddy = $0 }
                Toggle2("Small view while music plays", "", prefs.peekMusic) { prefs.peekMusic = $0; Live.shared.changed() }
                LoginToggle()
            }.padding(.horizontal, 14).padding(.vertical, 9).card()
        }
    }
    private var done: some View {
        VStack(spacing: 16) {
            title("You're all set", "Three things worth knowing")
            HStack(spacing: 10) {
                tip("cursorarrow.rays", "Open", "Pointer to the top, or Control Option N"); tip("tray.and.arrow.down.fill", "Keep", "Drag any file up here"); tip("hand.draw.fill", "Move", "Swipe sideways with two fingers")
            }
            if AccountStore.shared.on, Paths.claude != nil, !Helper.shared.enabled, !prefs.hiddenPages.contains(Tab.helper.rawValue) {
                Toggle2("Switch on Blinky", "Tap the right Option key and talk. macOS will ask for the microphone, speech, the screen and Accessibility.", s.blinky) { s.blinky = $0 }.padding(.horizontal, 14).padding(.vertical, 9).card()
            }
        }
    }
    private func tip(_ i: String, _ t: String, _ n: String) -> some View {
        VStack(spacing: 7) { Image(systemName: i).font(.system(size: 22, weight: .semibold)).frame(height: 28); Text(t).font(.system(size: 13.5, weight: .semibold)); Text(n).quiet(12).multilineTextAlignment(.center) }.padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 116).card()
    }
}
struct LoginToggle: View {
    @Local private var on = LoginItem.on
    var body: some View { Toggle2("Start with the Mac", "If you quit it, press Command Space and type Blinkline to open it again.", on) { LoginItem.set($0); on = LoginItem.on } }
}
