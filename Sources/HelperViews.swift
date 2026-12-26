// HelperViews: the voice helper in the closed notch (listening, working, asking, answering) and its own page.
import AppKit
import SwiftUI
import AVFoundation
import Speech

/// The notch shows what the helper is doing right now: listening, what it hears, and the step it is on. What it has to say is in the bubble.
struct HelperPeek: View {
    @ObservedObject private var h = Helper.shared
    @ObservedObject private var model = NotchModel.shared
    static let width: CGFloat = 470, side: CGFloat = 104
    private static let big = NSFont.systemFont(ofSize: 14.5, weight: .semibold)
    static func height() -> CGFloat {
        let one = ceil(big.ascender - big.descender + big.leading) + 1; let t = min(4 * one, max(one, ceil((title as NSString).boundingRect(with: NSSize(width: 316, height: 999), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: big]).height)))
        return t + 40 + (sub.isEmpty ? 0 : 18)
    }
    private static var sub: String { let h = Helper.shared; return [.thinking, .acting].contains(h.state) ? h.heard : "" }
    private static var title: String { let h = Helper.shared; return h.state == .listening ? (h.heard.isEmpty ? "Listening" : h.heard) : Bubble.shared.writing ? "Answering" : h.line }
    private var sign: (icon: String, word: String, tint: Color) {
        switch h.state {
        case .asking: return ("hand.raised.fill", "Your turn", .amber)
        case .failed: return ("exclamationmark.circle.fill", "Problem", .hot)
        case .done: return h.line == "Not listening" ? ("mic.slash.fill", "Not listening", .hot) : ("checkmark.circle.fill", "Done", .good)
        default: return h.shrug ? ("questionmark.circle.fill", "Not for me?", .white.opacity(0.7)) : ("mic.fill", "Listening", .listen)
        }
    }
    var body: some View { if h.small { strip } else { full } }
    /// It says plainly that it listens, and one click ends it.
    private var strip: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) { Image(systemName: sign.icon).font(.system(size: 11, weight: .bold)).foregroundStyle(sign.tint); Text(sign.word).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.9)).fixedSize() }
            Spacer(minLength: 0)
            if h.live {
                HStack(spacing: 7) {
                    VoiceBars(tint: .listen).scaleEffect(0.46).frame(width: 26, height: 20)
                    Button { h.stopListening("button") } label: { Image(systemName: "stop.fill").font(.system(size: 9, weight: .black)).foregroundStyle(.white).frame(width: 22, height: 22).background(Color.hot, in: Circle()) }.buttonStyle(Press()).accessibilityLabel("Stop listening").help("Stop listening")
                }
            }
        }.padding(.horizontal, 12).frame(maxHeight: .infinity)
    }
    private var full: some View {
        HStack(alignment: HelperPeek.sub.isEmpty ? .center : .top, spacing: 14) {
            mark.frame(width: 44, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                if !HelperPeek.sub.isEmpty { Text(HelperPeek.sub).font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).lineLimit(1) }
                Text(HelperPeek.title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white.opacity(h.state == .listening && h.heard.isEmpty ? 0.6 : 1)).lineLimit(4).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if h.busy || h.live || h.state == .listening { Button { h.busy ? h.stop() : h.stopListening("button") } label: { Image(systemName: "stop.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 30, height: 30).background(Color.hot.opacity(0.9), in: Circle()) }.buttonStyle(Press()).accessibilityLabel(h.busy ? "Stop" : "Stop listening") }
        }.padding(.horizontal, 18).padding(.top, model.hasNotch ? model.barHeight - 4 : 0).frame(maxHeight: .infinity)
    }
    @ViewBuilder private var mark: some View {
        let tint = Account.first.light
        switch h.state {
        case .listening: VoiceBars(tint: .listen)
        case .thinking: StateMark(state: .working, color: tint, size: 26)
        case .acting: Image(systemName: "hand.point.up.left.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(tint).frame(width: 40, height: 40).background(tint.opacity(0.18), in: Circle()).symbolEffect(.bounce, value: h.steps)
        default: Color.clear
        }
    }
}
extension Color { /// The microphone is on. macOS uses this orange for the same thing.
    static let listen = Color(hex: 0xFF9F0A) }
/// Five bars that follow your voice.
struct Bars: View {
    var level: CGFloat, tint: Color
    private static let shape: [CGFloat] = [0.5, 0.8, 1, 0.75, 0.45]
    var body: some View { HStack(spacing: 4) { ForEach(0..<5, id: \.self) { i in Capsule().fill(tint).frame(width: 5, height: 7 + 31 * min(1, level * 1.5) * Bars.shape[i]) } }.animation(.spring(response: 0.16, dampingFraction: 0.6), value: level) }
}
/// How loud you are, on its own, so only the bars are drawn again and not everything around them.
final class Loud: ObservableObject {
    static let shared = Loud()
    @Published private(set) var level: CGFloat = 0
    func set(_ v: CGFloat) { let n = v < 0.04 ? 0 : (v * 20).rounded() / 20; if n != level { level = n } }
}
struct VoiceBars: View {
    let tint: Color
    @ObservedObject private var loud = Loud.shared
    init(tint: Color) { self.tint = tint }
    var body: some View { Bars(level: loud.level, tint: tint) }
}

struct HelperPage: View {
    @ObservedObject private var h = Helper.shared
    @ObservedObject private var bubble = Bubble.shared
    @ObservedObject private var accounts = AccountStore.shared
    @Local private var typed = ""
    @Local private var tick = 0
    @Local private var more = false
    @FocusState private var typing: Bool
    @FocusState private var ruling: Bool
    var body: some View {
        VStack(spacing: 10) {
            let _ = tick          // Voice Isolation and permissions change outside the app
            HStack(spacing: 16) {
                Button { h.live ? h.stopListening("button") : h.state == .listening ? h.hear() : h.listen() } label: {
                    ZStack { Circle().fill(LinearGradient(colors: [Color(hex: 0x7B85FF), Color(hex: 0xFF7F4D)], startPoint: .topLeading, endPoint: .bottomTrailing)); if h.state == .listening { VoiceBars(tint: .white) } else { Image(systemName: "mic.fill").font(.system(size: 22, weight: .semibold)).foregroundStyle(.white) } }.frame(width: 64, height: 64).shadow(color: Color(hex: 0x7B85FF).opacity(0.5), radius: 12)
                }.buttonStyle(Press(scale: 0.9)).accessibilityLabel(h.live || h.state == .listening ? "Stop listening" : "Talk to Blinky").disabled(!h.enabled || !h.ready).opacity(h.enabled && h.ready ? 1 : 0.4)
                VStack(alignment: .leading, spacing: 3) { HStack(spacing: 7) { Circle().fill(h.live ? Color.listen : Color.primary.opacity(0.25)).frame(width: 9, height: 9); Text(h.live ? "Listening" : !h.enabled ? "Blinky is off" : !h.ready ? "Almost ready" : "Tap the right Option key and talk").font(.system(size: 16, weight: .bold)); if h.live { Chip("Stop listening", icon: "stop.fill", on: true, tint: .hot) { h.stopListening("button") } } }; Text(!h.enabled ? "Switch it on here, then tap the right Option key and talk." : !h.ready ? "Allow what is still open below." : "To end it: tap again, press Control Option L, or say “stop listening”. Tap twice to type. Esc stops a task, twice ends it all.").quiet(12.5) }
                Spacer(minLength: 0); Toggle2("", "", h.enabled) { let asked = Prefs.d.bool(forKey: "helperAsked"); h.enabled = $0; if $0, asked { h.askAll() } }.frame(width: 44).accessibilityLabel("Blinky, the voice helper")
            }.padding(14).card().arrive(0)
            if !h.ready || !Hands.canSee || !HelperPage.hears { needs.arrive(1) }
            if h.enabled, h.ready {
                HStack(spacing: 10) {
                    TextField("Or type it: summarize this page", text: $typed).textFieldStyle(.plain).font(.system(size: 13.5)).focused($typing).takesKeys().onChange(of: typing) { _, t in if t { NotchModel.shared.host?.key() } }.onSubmit(go)
                    RoundButton(icon: "arrow.up", on: !typed.isEmpty, tint: Color(hex: 0x7B85FF), size: 30, label: nil, says: "Send", act: go)
                }.padding(.leading, 15).padding(.trailing, 7).frame(height: 44).card(22, hover: typing).arrive(1)
                HStack(spacing: 6) { ForEach(["What's on my screen?", "Summarize this page", "Search YouTube for lo-fi music"], id: \.self) { t in Chip(t) { start(t) } }; Spacer(minLength: 0) }.arrive(2)
            }
            Group {
            if let p = h.past.first { VStack(alignment: .leading, spacing: 2) { Text(p.ask).font(.system(size: 12.5, weight: .semibold)).lineLimit(1); Text(p.answer).quiet(12).lineLimit(2) }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 9).card(16) }
            VoiceCheckCard().arrive(3)
            HStack(spacing: 10) { Text("I speak").font(.system(size: 13, weight: .semibold)); Spacer(minLength: 8); Segments(items: Ear.tongues.map { ($0.0, $0.0 == "en-IN" ? "English IN" : $0.0 == "en-US" ? "English US" : $0.0.isEmpty ? "Auto" : $0.1) }, pick: $h.tongue) }.padding(.horizontal, 14).padding(.vertical, 8).card(18).arrive(3)
            PhoneCard().arrive(4)
            AgendaCard().arrive(4)
            LearnedCard().arrive(5)
            VStack(spacing: 8) {
                HStack { VStack(alignment: .leading, spacing: 2) { Text("More settings").font(.system(size: 13, weight: .semibold)); Text("Thinking, listening, voice, cursor and bubble").quiet(11.5) }; Spacer(minLength: 8); Chip(more ? "Hide" : "Show") { withAnimation(Move.tab) { more.toggle() } } }
                if more { settings }
            }.padding(.horizontal, 14).padding(.vertical, 10).card(18).arrive(5)
            TextField("Your own rules, for example: always use Brave", text: $h.wishes).textFieldStyle(.plain).font(.system(size: 13)).takesKeys().focused($ruling).onChange(of: ruling) { _, t in if t { NotchModel.shared.host?.key() } else { h.newRules() } }.onSubmit { h.newRules(); ruling = false }.padding(.horizontal, 15).frame(height: 40).card(18, hover: ruling).arrive(5)
            HelperUsageCard().arrive(5)
            Text("The text of the window in front goes to Claude, and a picture only when it's needed. Your voice is turned into text on your Mac when it can be. I always ask before sending, buying or deleting, and I stay out of passwords. Weather comes from Open-Meteo, exchange rates from ExchangeRate-API.").quiet(11.5).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 14)
            }
        }.onChange(of: h.typeNow, initial: true) { _, n in if n > 0 { after(0.15) { typing = true; NotchModel.shared.host?.key() } } }.task { while !Task.isCancelled { try? await Task.sleep(nanoseconds: 1_500_000_000); tick += 1 } }       // notices when you allow something
    }
    private var settings: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) { Text("Thinking").font(.system(size: 13, weight: .semibold)); Spacer(); Segments(items: [("haiku", "Fast"), ("sonnet", "Balanced"), ("opus", "Smart")], pick: $h.smart) }
            Toggle2("Keep listening after a command", "", h.keeps) { h.keeps = $0 }
            if h.keeps { HStack(spacing: 10) { Text("Stop when I ask nothing for").font(.system(size: 13, weight: .semibold)); Spacer(); Segments(items: [("60", "1 min"), ("120", "2"), ("300", "5"), ("900", "15"), ("0", "Never")], pick: $h.quiet) } }
            Toggle2("Ignore videos and music from this Mac", "Takes what the Mac plays out of the microphone", h.clean) { h.clean = $0 }
            Toggle2("Watch the screen while it listens", "Notices pop-ups and works faster. Pictures stay in memory, a minute at most", h.watches) { h.watches = $0 }
            Toggle2("Learn from me and remember tasks", "Habits, corrections, names and open tasks, only on this Mac", h.learns) { h.learns = $0 }
            HStack(spacing: 10) { VStack(alignment: .leading, spacing: 1) { Text("Voice Isolation").font(.system(size: 13, weight: .semibold)); Text(h.isolated ? "On, so other people and noise are held back too" : "Off. Switch it on so other people and noise are held back").quiet(11.5) }; Spacer(); Chip(h.isolated ? "On" : "Switch on", icon: h.isolated ? "checkmark" : "waveform", on: h.isolated) { h.isolate() } }
            HStack(spacing: 10) { Text("Cursor").font(.system(size: 13, weight: .semibold)); Spacer(); Segments(items: [("2.4", "Calm"), ("1", "Normal"), ("0.5", "Fast")], pick: $h.pace) }
            Toggle2("Say answers out loud", "Off: you only see them in the bubble", h.speaks) { h.speaks = $0 }
            if h.speaks, !Helper.voices.isEmpty { HStack(spacing: 10) { Text("Voice").font(.system(size: 13, weight: .semibold)); Spacer(); Segments(items: Helper.voices.map { ($0.id, $0.name) }, pick: Binding(get: { Helper.voices.contains { $0.id == h.voice } ? h.voice : Helper.voices[0].id }, set: { h.voice = $0 })) } }
            HStack(spacing: 10) { Text("Bubble").font(.system(size: 13, weight: .semibold)); Spacer(); Segments(items: [(0.85, "Small"), (1, "Normal"), (1.25, "Big"), (1.55, "Bigger"), (1.9, "Huge")], pick: Binding(get: { [0.85, 1, 1.25, 1.55, 1.9].min { abs($0 - Double(bubble.scale)) < abs($1 - Double(bubble.scale)) } ?? 1 }, set: { bubble.scale = CGFloat($0); bubble.say("This is how big I write", "Say “bigger bubble” any time") })) }
        }
    }
    private static var mic: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    private static var speech: Bool { SFSpeechRecognizer.authorizationStatus() == .authorized }
    private static var hears: Bool { mic && speech }
    /// macOS asks only once. After a no, only its settings page helps.
    private func hearing(_ refused: Bool, _ page: String) { refused ? Ear.settings(page) : h.askAll() }
    private func start(_ t: String) { NotchModel.shared.close(); after(0.3) { h.run(t) } }
    private func go() { let t = typed.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }; typed = ""; start(t) }
    private func ask() { AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary); Ear.settings("Privacy_Accessibility") }          // macOS shows its own question only once, so the page opens as well
    private var needs: some View {
        VStack(spacing: 0) {
            let _ = tick
            if Paths.claude == nil { row("Claude Code", false, "Isn't on this Mac yet", "How to install") { if let u = URL(string: "https://code.claude.com/docs/en/overview") { NSWorkspace.shared.open(u) } } }
            else { row("Claude", accounts.on, "Needed to understand you", "Set up") { SetupStore.shared.begin(.claude, single: true) } }
            row("Microphone", HelperPage.mic, "Needed to hear you", "Allow") { hearing([.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .audio)), "Privacy_Microphone") }
            row("Speech Recognition", HelperPage.speech, "Turns your voice into text", "Allow") { hearing([.denied, .restricted].contains(SFSpeechRecognizer.authorizationStatus()), "Privacy_SpeechRecognition") }
            row("Accessibility", Hands.allowed, "Needed to click and type", "Allow") { ask() }
            row("Screen Recording", Hands.canSee, "Only for pictures, maps and odd layouts", "Allow") { let asked = Prefs.d.bool(forKey: "helperAsked"); if !CGRequestScreenCaptureAccess(), asked { Ear.settings("Privacy_ScreenCapture") } }
        }.padding(.horizontal, 14).padding(.vertical, 5).card(18, tint: h.ready ? nil : .amber)
    }
    private func row(_ t: String, _ ok: Bool, _ why: String, _ b: String, _ f: @escaping () -> Void) -> some View {
        HStack(spacing: 11) { Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed").font(.system(size: 16, weight: .semibold)).foregroundStyle(ok ? Color.good : .amber); Text(t).font(.system(size: 13, weight: .semibold)); Text(why).quiet(12); Spacer(); if !ok { Chip(b, on: true, act: f) } }.frame(height: 36)
    }
}

/// What it has learned, and what it keeps an eye on. Everything can be taken back.
struct LearnedCard: View {
    @ObservedObject private var l = Learn.shared
    @ObservedObject private var m = Memory.shared
    @ObservedObject private var w = Watch.shared
    @ObservedObject private var h = Helper.shared
    @Local private var open = false
    @Local private var sure = false
    private var sum: String {
        let h = l.ready, n = l.lessons.count; if h + n == 0 { return "Correct it (“no, I meant the other chat”) or teach it (“when I say start work, open…”)" }
        return [h > 0 ? "\(h) \(h == 1 ? "habit" : "habits"), done at once" : "", n > 0 ? "\(n) \(n == 1 ? "thing" : "things") it knows about you" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    static func say(_ x: Learn.Lesson) -> String { x.kind == "wish" ? x.means : x.kind == "routine" ? "“\(x.said)”: \(x.means)" : x.kind == "name" ? "“\(x.said)” is \(x.means)" : "“\(x.said)” means \(x.means)" }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                VStack(alignment: .leading, spacing: 2) { Text("What it learned from you").font(.system(size: 13, weight: .semibold)); Text(sum).quiet(11.5).fixedSize(horizontal: false, vertical: true) }; Spacer(minLength: 8)
                if !l.lessons.isEmpty || !m.book.ways.isEmpty { Chip(open ? "Hide" : "Show") { withAnimation(Move.tab) { open.toggle() } } }
                if l.ready + l.lessons.count + l.slips.count + m.book.jobs.count + m.book.ways.count > 0 || !m.trouble.isEmpty { Chip(sure ? "Sure?" : "Forget", on: sure, tint: .hot) { if sure { l.forgetAll(); m.forgetAll(); Files.forget(); Helper.shared.newRules(); sure = false } else { sure = true; after(3) { sure = false } } } }
            }
            if open { ForEach(l.lessons.reversed().prefix(30)) { x in row("lightbulb.fill", LearnedCard.say(x) + (x.own ? " (found by itself)" : ""), Color(hex: 0xFFB340)) { l.forget(x.id); Helper.shared.newRules() } } }
            if open { ForEach(m.book.ways, id: \.id) { x in row("point.topleft.down.to.point.bottomright.curvepath", "The way for: " + x.key.joined(separator: ", "), Color(hex: 0xFFB340)) { m.forgetWay(x.id) } } }
            if !m.trouble.isEmpty { Text(m.trouble).quiet(11.5) }
            ForEach(m.book.jobs.filter { $0.id != h.goal?.id }) { j in
                row("clock.arrow.circlepath", j.label, Color(hex: 0x3D9BFF)) { m.forget(j.id) }; if h.goal == nil, !h.busy { Chip("Go on", icon: "play.fill", on: true) { NotchModel.shared.close(); h.pickUp(j, mine: true) } }
            }
            if let g = h.goal {
                row("arrow.triangle.2.circlepath", g.label, Color(hex: 0x3D9BFF)) { h.endGoal("Stopped the task") }
                if g.phase == .held { Chip("Go on", icon: "play.fill", on: true) { NotchModel.shared.close(); h.resumeGoal() } }
            }
            ForEach(w.waits.filter { $0.task == nil }) { x in row("eye.fill", "Watching \(x.app): \(x.gone ? "until “\(x.words)” is gone" : "for “\(x.words)”")", Color(hex: 0x3D9BFF)) { w.drop(x.id) } }
        }.padding(.horizontal, 14).padding(.vertical, 10).card(18)
    }
    private func row(_ i: String, _ t: String, _ c: Color, _ f: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 8) { Image(systemName: i).font(.system(size: 11)).foregroundStyle(c).frame(width: 14).padding(.top, 2); Text(t).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 6); Button { haptic(); withAnimation(Move.tab) { f() } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.primary.opacity(0.6)).frame(width: 20, height: 20) }.buttonStyle(Press()).accessibilityLabel("Forget this") }
    }
}
