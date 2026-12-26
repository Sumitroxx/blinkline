// Pages, part one: the header with its tabs, Home, Claude, Usage and Music.
import AppKit
import SwiftUI

struct OpenView: View {
    @ObservedObject private var model = NotchModel.shared
    @ObservedObject private var notes = NoteStore.shared
    var body: some View {
        VStack(spacing: 0) {
            Header().frame(height: NotchModel.header)
            ZStack(alignment: .top) {
                if model.dropping { DropZone().transition(.modifier(active: Haze(amount: 1, y: 16), identity: Haze(amount: 0, y: 0))) }
                else {
                    page.id(model.setup != nil ? "setup" : notes.prompting ? "prompt" : model.mirror ? "mirror" : model.tab.rawValue)
                        .transition(.asymmetric(insertion: .modifier(active: Haze(amount: 1, x: 54 * model.direction, y: 0), identity: Haze(amount: 0, y: 0)),
                                                removal: .modifier(active: Haze(amount: 1, x: -40 * model.direction, y: 0), identity: Haze(amount: 0, y: 0)).animation(.easeOut(duration: 0.14))))
                }
            }
            .frame(width: NotchModel.width, alignment: .top)
        }
        .frame(width: NotchModel.width, height: model.size.height, alignment: .top)
        .overlay(alignment: .bottom) { Toast().padding(.bottom, 12) }
    }
    @ViewBuilder private var page: some View {
        if model.setup != nil { Page { SetupPage() } }
        else if notes.prompting { Page { PrompterView() } }
        else if model.mirror { Page { MirrorPage() } }
        else {
            switch model.tab {
            case .home: Page { HomePage() }
            case .claude: Page { ClaudePage() }
            case .helper: Page { HelperPage() }
            case .usage: Page { UsagePage() }
            case .music: Page { MusicPage() }
            case .focus: Page { FocusPage() }
            case .controls: Page { ControlsPage() }
            case .shelf: Page { ShelfPage() }
            case .notes: Page { NotesPage() }
            case .mac: Page { MacPage() }
            case .settings: Page { SettingsPage() }
            }
        }
    }
}
/// Measures its page, so the notch always takes exactly the height the page needs.
struct Page<C: View>: View {
    @ViewBuilder var content: C
    @Local private var tall: CGFloat = 0
    @Local private var more = false
    /// As much of the screen as it may use. A longer page scrolls.
    private var most: CGFloat { min(620, NotchController.canvas.height - NotchModel.header - 16) }
    var body: some View {
        let long = tall > most + 1
        ScrollView(.vertical) {
            content.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 16).frame(width: NotchModel.width).fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                    tall = h; let m = NotchModel.shared, n = min(most, h); guard abs(m.pageHeight - n) > 0.5 else { return }
                    withAnimation(Move.tab) { m.pageHeight = n }
                }
        }
        .scrollDisabled(!long).scrollClipDisabled(!long).scrollIndicators(long ? .visible : .never).scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.containerSize.height < $0.contentSize.height - 12 } action: { _, b in withAnimation(Move.tab) { more = b } }
        .frame(width: NotchModel.width, height: tall == 0 ? nil : min(most, tall))
        .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .black.opacity(long && more ? 0.08 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 34) }.padding(long ? 0 : -60) }          // a soft end shows that there is more below
    }
}
struct Toast: View {
    @ObservedObject private var c = ControlStore.shared
    var body: some View {
        if let t = c.toast { Text(t).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 15).frame(height: 32).background(Color(hex: 0x26262C), in: Capsule()).overlay(Capsule().stroke(.white.opacity(0.14))).shadow(color: .black.opacity(0.4), radius: 10, y: 4).transition(.move(edge: .bottom).combined(with: .opacity)) }
    }
}

struct Header: View {
    @ObservedObject private var model = NotchModel.shared
    @ObservedObject private var live = Live.shared
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var chats = ChatStore.shared
    @ObservedObject private var notes = NoteStore.shared
    @Local private var hover: Tab? = nil
    @Local private var poked = 0
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 0) {
            side(Tab.left, .leading).opacity(bare ? 0 : 1).allowsHitTesting(!bare)
            ZStack {
                if prefs.buddy, !model.hasNotch {
                    Sway(live.mood == .groove) { Buddy(mood: live.mood, size: 1.15, color: .primary) }.frame(width: 60, height: 32).opacity((model.tab == .music && !MediaStore.shared.has && model.setup == nil) || model.setup == .hello ? 0 : 1).padding(4).contentShape(Rectangle())
                        .onTapGesture { poked += 1; haptic(.generic); Live.shared.feel(poked % 5 == 0 ? .alert : poked % 2 == 0 ? .wink : .happy, 1.4); if poked % 5 == 0 { Live.shared.sparkle() } }
                }
            }.frame(width: max(76, model.notchWidth + 8))
            side(Tab.right, .trailing).opacity(bare ? 0 : 1).allowsHitTesting(!bare)
        }.padding(.horizontal, 14).padding(.top, 4)
    }
    /// No tabs while reading a script or setting up.
    private var bare: Bool { notes.prompting || model.setup != nil }
    private func side(_ tabs: [Tab], _ edge: Alignment) -> some View {
        let wide = hover.flatMap { tabs.contains($0) ? $0 : nil } ?? (tabs.contains(model.tab) ? model.tab : nil)
        // Beside a camera there is less room. Then the open page has only its symbol, or the last one would be under the camera.
        let pad: CGFloat = Tab.shown.count > 10 ? 7 : 9, room = !model.hasNotch || CGFloat(tabs.count) * (pad * 2 + 21) + 60 <= (NotchModel.width - 36 - model.notchWidth) / 2
        return HStack(spacing: 3) {
            ForEach(tabs) { t in
                let on = model.tab == t
                Button { model.go(t) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: t.symbol).font(.system(size: 13, weight: .semibold)).frame(width: 18).overlay(alignment: .topTrailing) { badge(t) }
                        if wide == t, room { Text(t.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).fixedSize().transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading))) }
                    }
                    .foregroundStyle(.primary.opacity(on ? 1 : hover == t ? 0.9 : prefs.look.glassy ? 0.68 : 0.5)).padding(.horizontal, pad).frame(height: 30)
                    .background { if on { Capsule().fill(.primary.opacity(0.14)).matchedGeometryEffect(id: "tab", in: ns) } else if hover == t { Capsule().fill(.primary.opacity(0.07)) } }
                }.buttonStyle(Press()).onHover { h in withAnimation(Move.tab) { if h { hover = t } else if hover == t { hover = nil } } }.accessibilityLabel(t.title)
            }
        }.frame(maxWidth: .infinity, alignment: edge)
    }
    @ViewBuilder private func badge(_ t: Tab) -> some View {
        if t == .claude, !chats.needing.isEmpty || !chats.finished.isEmpty {
            Circle().fill(chats.needing.isEmpty ? Color.good : Color.amber).frame(width: 7, height: 7).overlay(Circle().stroke(.black.opacity(0.5), lineWidth: 1)).offset(x: 3, y: -3)
        }
    }
}

/// Shown while a file is held over the notch. The eyes watch it; let go and the notch swallows it.
struct DropZone: View {
    @ObservedObject private var model = NotchModel.shared
    @Local private var march = false
    var body: some View {
        HStack(spacing: 10) {
            zone("tray.and.arrow.down.fill", "Keep it here", "Grab it again from any app", Color(hex: 0x3D9BFF), !model.dropRight).frame(maxWidth: .infinity)
            zone("dot.radiowaves.left.and.right", "AirDrop", "Send it to a device", Color(hex: 0x34C7A5), model.dropRight).frame(width: 236)
        }.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 16).frame(height: 176)
        .onAppear { if !Move.calm { withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { march = true } } }
    }
    private func zone(_ i: String, _ t: String, _ s: String, _ c: Color, _ on: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: i).font(.system(size: on ? 34 : 26, weight: .semibold)).foregroundStyle(on ? c : .primary.opacity(0.5)).symbolEffect(.bounce, value: on)
            Text(t).font(.system(size: 15, weight: .semibold)); Text(s).quiet()
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(c.opacity(on ? 0.2 : 0.05), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(on ? c : .primary.opacity(0.2), style: StrokeStyle(lineWidth: on ? 2.4 : 1.4, lineCap: .round, dash: [9, 8], dashPhase: march ? 17 : 0)))
        .scaleEffect(on ? 1 : 0.97)
    }
}

// MARK: Home

/// The rows of Home. Each can be switched off in Settings, and Claude's only exist for people who use Claude.
enum HomeCard: String, CaseIterable, Identifiable {
    case usage = "Plan usage", now = "Now", ask = "Quick box", switches = "Switches", levels = "Sound and brightness"
    var id: String { rawValue }
    static var possible: [HomeCard] { allCases.filter { $0 != .usage || UsageStore.shared.askable } }
    var on: Bool { let h = Prefs.shared.hiddenCards; return self == .ask && Prefs.d.object(forKey: "hiddenCards") == nil ? !AccountStore.shared.on : !h.contains(rawValue) }
    func set(_ v: Bool) {
        var h = Prefs.shared.hiddenCards; if Prefs.d.object(forKey: "hiddenCards") == nil, AccountStore.shared.on { h.insert(HomeCard.ask.rawValue) }
        if v { h.remove(rawValue) } else { h.insert(rawValue) }; Prefs.shared.hiddenCards = h
    }
}
struct HomePage: View {
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var accounts = AccountStore.shared
    @ObservedObject private var ask = AskStore.shared
    @ObservedObject private var usage = UsageStore.shared
    var body: some View {
        let all = accounts.list, cards = HomeCard.possible.filter(\.on)
        VStack(spacing: 10) {
            ForEach(Array(cards.enumerated()), id: \.element) { i, c in
                Group {
                    switch c {
                    case .usage:
                        if all.count == 1 { HStack(spacing: 10) { UsageCard(account: all[0]).tilt(); ChatsGlance().tilt(20, 4).frame(maxHeight: .infinity) }.fixedSize(horizontal: false, vertical: true) }
                        else { ForEach(0..<((min(all.count, 4) + 1) / 2), id: \.self) { r in HStack(spacing: 10) { ForEach(all.dropFirst(r * 2).prefix(2)) { UsageCard(account: $0).tilt() } } } }
                    case .now: HStack(spacing: 10) { MiniPlayer().tilt(20, 4); if all.count > 1 || (all.count == 1 && !HomeCard.usage.on) { ChatsGlance().tilt(20, 4) } else { FocusGlance().tilt(20, 4) } }.frame(height: 84)
                    case .ask: VStack(spacing: 10) { AskBar(); if ask.active { AnswerCard() } }
                    case .switches:
                        HStack(spacing: 8) {
                            PillRow(items: [Ctl.awake, .beast].filter { ControlStore.shared.available.contains($0) }, width: ControlStore.shared.hasMacctl ? 350 : 296)
                            ForEach([Ctl.dark, .wifi, .mic, .lock, .shot] + (ControlStore.shared.hasMacctl ? [] : [.picker])) { CtlRound(c: $0, size: 46) }
                        }
                    case .levels: LevelRow()
                    }
                }.arrive(i)
            }
            if cards.isEmpty { Text("Home is empty. Turn cards on in Settings.").quiet().frame(height: 80) }
        }
    }
}
/// The timer, ready to start or running.
struct FocusGlance: View {
    @ObservedObject private var f = FocusStore.shared
    @Local private var hover = false
    var body: some View {
        HStack(spacing: 13) {
            TimerRing(size: 50, value: f.active ? nil : 1, color: f.resting ? .good : Color(hex: 0xFF9F0A)).overlay { Image(systemName: f.resting ? "cup.and.saucer.fill" : "timer").font(.system(size: 16, weight: .semibold)).foregroundStyle(.primary.opacity(0.8)) }
            VStack(alignment: .leading, spacing: 1) { if f.active { Countdown(size: 21) } else { Text("\(f.minutes) min focus").font(.system(size: 13, weight: .semibold)) }; Text(f.active ? (f.resting ? "Break" : f.paused != nil ? "Paused" : "Stay with it") : "Ready when you are").quiet(11.5) }
            Spacer(minLength: 0)
            RoundButton(icon: f.running ? "pause.fill" : "play.fill", on: true, tint: Color(hex: 0xE88A00), size: 36, label: nil, says: f.running ? "Pause" : "Start") { f.running ? f.pause() : f.paused != nil ? f.resume() : f.start(f.minutes) }
        }.padding(.horizontal, 15).frame(maxWidth: .infinity, maxHeight: .infinity).card(hover: hover).contentShape(Rectangle()).onTapGesture { NotchModel.shared.go(.focus) }.onHover { hover = $0 }
    }
}
struct CtlRound: View {
    let c: Ctl; var size: CGFloat, label = false
    @ObservedObject private var s = ControlStore.shared
    var body: some View {
        RoundButton(icon: c == .trash && s.armed ? "exclamationmark" : c.symbol, on: c == .trash ? s.armed : s.on[c] ?? false, tint: c.tint, size: size, label: label ? (c == .trash && s.armed ? "Tap again" : c.title) : nil) { s.tap(c) }
    }
}
struct LevelRow: View {
    @ObservedObject private var l = Levels.shared
    var body: some View {
        HStack(spacing: 10) {
            FatSlider(icon: l.muted || l.volume == 0 ? "speaker.slash.fill" : l.volume < 0.4 ? "speaker.wave.1.fill" : "speaker.wave.2.fill", value: l.muted ? 0 : l.volume, tint: Color(hex: 0xF4F4F7), label: l.device, set: { l.setVolume($0) }, tap: { l.setMuted(!l.muted) })
            FatSlider(icon: "sun.max.fill", value: l.brightness, tint: Color(hex: 0xFFE08A), label: "Brightness", set: { l.setBrightness($0) }, tap: { l.setBrightness(l.brightness > 0.5 ? 0.3 : 0.8) })
        }
    }
}

/// Asks Claude for the numbers now. Turns while it waits, and says when they are from.
struct UsageRefresh: View {
    let account: Account
    @ObservedObject private var store = UsageStore.shared
    @Local private var hover = false
    init(account: Account) { self.account = account }
    var body: some View {
        let u = store[account], old = u.error != nil && !store.busy
        Button { guard !store.busy else { return }; haptic(); store.fetch(now: true); TokenStore.shared.update(minGap: 0) } label: {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !store.busy || Move.calm)) { t in
                Image(systemName: store.busy && Move.calm ? "ellipsis" : old ? "exclamationmark.arrow.circlepath" : "arrow.clockwise").font(.system(size: 11.5, weight: .bold)).foregroundStyle(old ? Color.amber : .primary.opacity(hover || store.busy ? 0.95 : 0.8))
                    .rotationEffect(.degrees(store.busy && !Move.calm ? t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360 : 0))
            }.frame(width: 26, height: 26).background(.primary.opacity(hover ? 0.2 : 0.12), in: Circle()).contentShape(Circle())
        }.buttonStyle(Press(scale: 0.85)).onHover { hover = $0 }
        .help((old ? "No new numbers from Claude. " : "") + (u.updated.map { "From \(dayTime($0)). " } ?? "") + "Click to refresh")
        .accessibilityLabel("Refresh Claude usage").accessibilityValue(store.busy ? "Refreshing" : old ? "The last try gave no new numbers" : "")
    }
}
struct UsageCard: View {
    let account: Account
    @ObservedObject private var store = UsageStore.shared
    @ObservedObject private var tokens = TokenStore.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.shown) private var up
    @Local private var hover = false
    @Local private var n = 0.0
    var body: some View {
        let u = store[account], five = u.five, week = u.week, v = five?.now ?? 0, hot = v >= 85
        Button { guard store.known else { store.fetch(now: true); return }; UsagePage.pick = account.name; NotchModel.shared.go(.usage) } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    Text(account.name).font(.system(size: 14, weight: .bold)).foregroundStyle(account.text(scheme))
                    if store.better == account { Tag("More room", .good, icon: "arrow.up.right") }
                    Spacer(minLength: 4)
                    if !u.locked, let t = tokens.week[account.name] { Text(shortCount(t.all) + " tokens").quiet(11.5).contentTransition(.numericText()) }
                }.padding(.trailing, 26).frame(height: 20)          // room for the refresh button
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    if five == nil { Text("–").font(.system(size: 32, weight: .bold, design: .rounded)) }
                    else { Counting(value: n).font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(hot ? Color.hot : .primary) }
                    Text("5-hour").quiet()
                    Spacer(minLength: 2)
                    Text(five == nil ? u.error ?? when(five) : when(five)).lineLimit(1).minimumScaleFactor(0.8).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(.primary.opacity(0.92)).contentTransition(.numericText())
                }.padding(.top, 1)
                FuelBar(value: v, pace: five?.elapsed, color: hot ? Color(hex: 0xE0222E) : account.color, light: hot ? .hot : account.light, height: 8)
                HStack(spacing: 9) {
                    Text("Week").quiet()
                    Text(week.map { "\(Int($0.now))%" } ?? "–").font(.system(size: 13, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                    FuelBar(value: week?.now ?? 0, pace: week?.elapsed, color: (week?.now ?? 0) >= 85 ? Color(hex: 0xE0222E) : account.color, light: account.light, height: 5)
                    Text(week?.lapsed == true ? "Reset" : dayTime(week?.reset)).font(.system(size: 12, weight: .medium)).foregroundStyle(.primary.opacity(0.8)).fixedSize()
                }.padding(.top, 9)
            }.padding(.horizontal, 15).padding(.top, 11).padding(.bottom, 12).card(hover: hover)
        }.buttonStyle(Press(scale: 0.98)).overlay(alignment: .topTrailing) { UsageRefresh(account: account).padding(.top, 8).padding(.trailing, 9) }.onHover { hover = $0 }
        .onChange(of: up, initial: true) { _, u in if u { withAnimation(Move.calm ? nil : .spring(response: 0.9, dampingFraction: 0.9).delay(0.1)) { n = v } } }
        .onChange(of: v) { _, x in if up { withAnimation(Move.soft) { n = x } } }
    }
    private func when(_ l: Limit?) -> String {
        guard let l else { return "No numbers yet" }
        guard let r = l.reset else { return "Not started" }
        return l.lapsed ? "Reset at " + dayTime(r).split(separator: " ").dropFirst().joined(separator: " ") : "\(span(Int((r.timeIntervalSinceNow / 60).rounded(.up)) * 60)) left"
    }
}

struct MiniPlayer: View {
    @ObservedObject private var m = MediaStore.shared
    @Local private var hover = false
    var body: some View {
        HStack(spacing: 12) {
            Art(size: 58, corner: 13).shadow(color: Color(nsColor: m.tint).opacity(m.now.playing ? 0.6 : 0), radius: 12).scaleEffect(m.now.playing || !m.has ? 1 : 0.92).animation(Move.pop, value: m.now.playing)
            VStack(alignment: .leading, spacing: 2) {
                Text(m.has ? m.now.title : "Nothing playing").font(.system(size: 13, weight: .semibold)).lineLimit(1).foregroundStyle(.primary.opacity(m.has ? 1 : 0.6))
                Text(m.has ? (m.now.artist.isEmpty ? m.appName : m.now.artist) : "Music and videos show up here").quiet(11.5).lineLimit(1)
                if m.has { HStack(spacing: 2) { tb("backward.fill", "prev"); tb(m.now.playing ? "pause.fill" : "play.fill", "toggle", 16); tb("forward.fill", "next"); Spacer(minLength: 0); if m.now.playing { Wave(color: m.tint.lifted(0.2)).frame(width: 26, height: 14) } }.padding(.leading, -7) }
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 13).frame(maxWidth: .infinity, maxHeight: .infinity).card(hover: hover).contentShape(Rectangle()).onTapGesture { NotchModel.shared.go(.music) }.onHover { hover = $0 }
    }
    private func tb(_ i: String, _ c: String, _ s: CGFloat = 12) -> some View {
        Button { haptic(); m.send(c) } label: { Image(systemName: i).font(.system(size: s, weight: .semibold)).frame(width: 30, height: 24).contentTransition(.symbolEffect(.replace)) }.buttonStyle(Press(scale: 0.8))
    }
}
struct ChatsGlance: View {
    @ObservedObject private var s = ChatStore.shared
    @Local private var hover = false
    var body: some View {
        let list = s.chats.filter { $0.state != .idle }
        Button { NotchModel.shared.go(.claude) } label: {
            VStack(alignment: .leading, spacing: 7) {
                if list.isEmpty {
                    HStack(spacing: 11) { Image(systemName: "checkmark.bubble.fill").font(.system(size: 21)).foregroundStyle(.primary.opacity(0.4))
                        VStack(alignment: .leading, spacing: 2) { Text("All quiet").font(.system(size: 13, weight: .semibold)); Text("No Claude chat is working").quiet(11.5) } }
                } else {
                    ForEach(list.prefix(2)) { c in
                        HStack(spacing: 9) {
                            StateMark(state: c.state, color: Account.named(c.account).light, size: 17)
                            VStack(alignment: .leading, spacing: 0) { Text(c.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1); Text(c.line).font(.system(size: 11.5)).foregroundStyle(.primary.opacity(0.6)).lineLimit(1) }
                        }
                    }
                }
            }.padding(.horizontal, 14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).card(hover: hover)
                .overlay(alignment: .topTrailing) { if list.count > 2 { Text("+\(list.count - 2)").quiet(11).padding(9) } }
        }.buttonStyle(Press(scale: 0.98)).onHover { hover = $0 }.onAppear { s.watch(true) }.onDisappear { s.watch(false) }
    }
}
extension Chat {
    /// "Editing Panel.swift · 4m", "Needs you", "Done · 12m"
    var line: String {
        switch state {
        case .working: return (note.isEmpty ? "Working" : note) + " · " + ago(since)
        case .needs: return note.isEmpty ? "Needs you" : note
        case .done: return note.isEmpty ? "Done · \(ago(since))" : note
        case .idle: return note.isEmpty ? (live ? "Open" : "Closed") : note
        }
    }
}

// MARK: Claude

struct ClaudePage: View {
    @ObservedObject private var s = ChatStore.shared
    @ObservedObject private var ask = AskStore.shared
    var body: some View {
        let n = s.chats.count, old = s.chats.filter { $0.state != .working }.count
        VStack(spacing: 10) {
            AskBar().arrive(0)
            if ask.active { AnswerCard().transition(.modifier(active: Haze(amount: 1, y: -10), identity: Haze(amount: 0, y: 0))) }
            if s.chats.isEmpty { quiet.arrive(1).transition(.opacity) }
            else {
                if old > 1 { HStack { Text(n == 1 ? "1 live chat" : "\(n) live chats").quiet(); Spacer(); Chip("Clear", icon: "xmark") { s.removeAll() } }.padding(.horizontal, 4).transition(.opacity) }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) { ForEach(Array(s.chats.enumerated()), id: \.element.id) { i, c in ChatRow(chat: c).arrive(min(i, 6) + 1).transition(.opacity.combined(with: .scale(scale: 0.94))) } }
                }.frame(height: min(CGFloat(n) * 55 - 5, ask.active ? 160 : 270))
            }
        }.onAppear { s.watch(true) }.onDisappear { s.watch(false); s.over = nil; s.slide = nil }
    }
    private var quiet: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.bubble.fill").font(.system(size: 24)).foregroundStyle(.primary.opacity(0.35))
            Text("All quiet").font(.system(size: 14, weight: .semibold)); Text("Chats show up here while they work, need you, or have just finished.").quiet()
        }.frame(maxWidth: .infinity).frame(height: 116)
    }
}
struct ChatRow: View {
    let chat: Chat
    @ObservedObject private var s = ChatStore.shared
    @Environment(\.colorScheme) private var scheme
    @Local private var hover = false
    var body: some View {
        let a = Account.named(chat.account), x = s.slide?.id == chat.id ? s.slide!.x : 0
        Button { haptic(); NotchModel.shared.close(); ChatStore.shared.open(chat) } label: {
            HStack(spacing: 12) {
                StateMark(state: chat.state, color: scheme == .dark ? a.light : a.color, size: 20).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) { Text(chat.title).font(.system(size: 13, weight: .semibold)).lineLimit(1); if Account.all.count > 1 { Text(a.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(a.text(scheme)).fixedSize() } }
                    Text(chat.line).font(.system(size: 12)).foregroundStyle(.primary.opacity(chat.state == .needs ? 0.9 : 0.6)).lineLimit(1).contentTransition(.opacity)
                }
                Spacer(minLength: 8)
                if hover { Tag("Open", a.color, icon: "arrow.up.forward").padding(.trailing, 32).transition(.opacity) }
                else { VStack(alignment: .trailing, spacing: 1) { Text(chat.model).quiet(11); if chat.state != .working { Text(ago(chat.since)).quiet(11) } }.fixedSize() }
            }.padding(.horizontal, 13).frame(height: 50).card(16, hover: hover, tint: chat.state == .needs ? .amber : nil)
        }.buttonStyle(Press(scale: 0.985))
        .overlay(alignment: .trailing) {
            if hover { Button { s.remove(chat) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.primary.opacity(0.75)).frame(width: 24, height: 24).background(.primary.opacity(0.13), in: Circle()) }.buttonStyle(Press()).padding(.trailing, 12).transition(.opacity).accessibilityLabel("Remove from the list") }
        }
        .offset(x: x).opacity(1 - min(1, abs(x) / 340))
        .onHover { h in withAnimation(.easeOut(duration: 0.14)) { hover = h }; if h { s.over = chat.id } else if s.over == chat.id { s.over = nil } }
    }
}
struct AskBar: View {
    @ObservedObject private var ask = AskStore.shared
    @ObservedObject private var voice = VoiceStore.shared
    @FocusState private var typing: Bool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: voice.on ? "waveform" : ask.hint != nil ? "command" : "sparkle").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(hex: 0xFF8552)).contentTransition(.symbolEffect(.replace)).symbolEffect(.variableColor.iterative, isActive: voice.on).frame(width: 20)
            TextField(voice.on ? "Listening…" : AccountStore.shared.on ? "Ask Claude, or type: timer 10, volume 40, quit Safari, 23*7" : "Type: timer 10, volume 40, dark, open Safari, 23*7", text: $ask.text).textFieldStyle(.plain).font(.system(size: 13.5)).focused($typing).onSubmit { ask.submit() }
            if let h = ask.hint { Text(h).font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary.opacity(0.65)).lineLimit(1).fixedSize().contentTransition(.numericText()) }
            if ask.text.isEmpty || voice.on { RoundButton(icon: voice.on ? "stop.fill" : "mic.fill", on: voice.on, tint: .hot, size: 30, label: nil, says: voice.on ? "Stop listening" : "Speak") { voice.toggle() } }
            else { RoundButton(icon: "arrow.up", on: true, tint: Color(hex: 0xFF7F4D), size: 30, label: nil, says: "Send") { ask.submit() } }
        }.padding(.leading, 13).padding(.trailing, 7).frame(height: 44).card(22, hover: typing)
        .onAppear { if NotchModel.shared.pinned { after(0.25) { typing = true } } }
        .contentShape(Rectangle()).onTapGesture { NotchModel.shared.host?.key(); typing = true }.takesKeys()
        .onChange(of: typing) { _, t in if t { NotchModel.shared.host?.key() } }
        .onChange(of: ask.focus) { _, _ in typing = true }
        .onAppear { if ask.focus > 0, !ask.text.isEmpty { after(0.05) { typing = true } } }
    }
}
struct AnswerCard: View {
    @ObservedObject private var ask = AskStore.shared
    @Local private var copied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(ask.question).font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary.opacity(0.65)).lineLimit(1); Spacer()
                if !ask.busy { Chip(copied ? "Copied" : "Copy", icon: copied ? "checkmark" : "doc.on.doc") { copyText(ask.answer); withAnimation { copied = true }; after(1.2) { withAnimation { copied = false } } } }
                Chip("", icon: "xmark", label: "Clear the answer") { ask.clear() }
            }
            if ask.busy { HStack(spacing: 10) { StateMark(state: .working, color: Color(hex: 0xFF8552), size: 16); Text("Claude is thinking").font(.system(size: 13)) }.frame(height: 24) }
            else { ScrollView { Text(ask.answer).font(.system(size: 13)).lineSpacing(2.5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 150).fixedSize(horizontal: false, vertical: true) }
        }.padding(.horizontal, 14).padding(.vertical, 10).card(18)
    }
}

// MARK: Usage

struct UsagePage: View {
    static var pick = Account.first.name
    @ObservedObject private var store = UsageStore.shared
    @ObservedObject private var tokens = TokenStore.shared
    @Local private var who = UsagePage.pick
    @Local private var five = true
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let a = Account.named(who), u = store[a], l = five ? u.five : u.week
        VStack(spacing: 10) {
            HStack {
                if Account.all.count > 1 { Segments(items: Account.all.map { ($0.name, $0.name) }, pick: $who, tint: { Account.named($0).color }) }
                Spacer()
                Segments(items: [(true, "5-hour"), (false, "Week")], pick: $five, tint: { _ in a.color })
            }.arrive(0)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(l.map { "\(Int($0.now))%" } ?? "–").font(.system(size: 26, weight: .bold, design: .rounded)).contentTransition(.numericText()); Text("used").quiet(); Spacer()
                        Text(l?.reset == nil ? "" : l!.lapsed ? "Reset " + dayTime(l!.reset) : "Resets " + dayTime(l!.reset)).font(.system(size: 12, weight: .medium)).foregroundStyle(.primary.opacity(0.75))
                    }
                    PaceChart(account: a, limit: l, five: five).frame(height: 122).id("\(who)\(five)").transition(.opacity)
                    HStack(spacing: 7) { Image(systemName: story(l).1).font(.system(size: 11, weight: .bold)).foregroundStyle(story(l).2); Text(story(l).0).font(.system(size: 12, weight: .semibold)).lineLimit(1) }
                }.padding(14).frame(maxWidth: .infinity).card()
                VStack(alignment: .leading, spacing: 9) {
                    HStack { Text("Last 5 weeks").font(.system(size: 12, weight: .semibold)); Spacer(); if tokens.scanning { StateMark(state: .working, color: a.light, size: 12) } }
                    HeatMap(account: a, days: tokens.days[who] ?? [:])
                }.padding(14).frame(width: 220, alignment: .leading).frame(maxHeight: .infinity, alignment: .top).card()
            }.fixedSize(horizontal: false, vertical: true).arrive(1)
            ModelBar(account: a, models: tokens.models[who] ?? [:]).arrive(2)
        }.onChange(of: who) { _, n in UsagePage.pick = n }
    }
    /// The forecast in one plain sentence.
    private func story(_ l: Limit?) -> (String, String, Color) {
        guard let l else { return ("No numbers yet", "questionmark.circle", .gray) }
        if l.lapsed { return ("This limit has reset. New numbers are on the way.", "arrow.counterclockwise", .good) }
        if let t = l.runsOut, let r = l.reset { return t <= 0 ? ("Limit reached. Back \(dayTime(r)).", "exclamationmark.octagon.fill", .hot) : ("At this pace it runs out in \(span(Int(t))), \(span(Int(r.timeIntervalSinceNow - t))) too early", "flame.fill", .hot) }
        if let p = l.projected { return ("At this pace you'll be at \(Int(min(99, p)))% when it resets", p > 80 ? "gauge.with.dots.needle.67percent" : "checkmark.seal.fill", p > 80 ? .amber : .good) }
        return ("Just started, plenty of room", "checkmark.seal.fill", .good)
    }
}
/// Use so far, and where it is heading. Move the pointer over it to read any moment.
struct PaceChart: View {
    let account: Account, limit: Limit?, five: Bool
    @ObservedObject private var store = UsageStore.shared
    @Local private var grow = 0.0
    @Local private var at: CGFloat? = nil
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height - 14
            if let l = limit, let r = l.reset?.timeIntervalSince1970, let win = l.window {
                let start = r - win, now = min(r, Date().timeIntervalSince1970), pts = points(start, now, l)
                let X = { (t: Double) in CGFloat((t - start) / win) * w }, Y = { (v: Double) in h - CGFloat(min(v, 100) / 100) * (h - 4) }
                let line = pts.map { CGPoint(x: X($0.0), y: Y($0.1)) }, here = line.last ?? .zero
                ZStack(alignment: .topLeading) {
                    ForEach([0.0, 50, 100], id: \.self) { v in Path { p in p.move(to: CGPoint(x: 0, y: Y(v))); p.addLine(to: CGPoint(x: w, y: Y(v))) }.stroke(v == 100 ? Color.hot.opacity(0.55) : .primary.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: v == 100 ? [4, 4] : [])) }
                    if let p = l.projected, !l.lapsed {
                        Path { q in q.move(to: here); q.addLine(to: CGPoint(x: min(w, p > 100 ? X(start + (now - start) * 100 / l.pct) : w), y: Y(min(100, p)))) }.trim(from: 0, to: grow).stroke(p > 100 ? Color.hot : account.light.opacity(0.75), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 5]))
                    }
                    ZStack(alignment: .topLeading) {
                        Path { p in smooth(&p, line); p.addLine(to: CGPoint(x: here.x, y: h)); p.addLine(to: CGPoint(x: line[0].x, y: h)); p.closeSubpath() }.fill(LinearGradient(colors: [account.color.opacity(0.5), account.color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        Path { p in smooth(&p, line) }.stroke(LinearGradient(colors: [account.color, account.light], startPoint: .leading, endPoint: .trailing), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                    }.mask(alignment: .leading) { Rectangle().frame(width: (here.x + 6) * grow).padding(.vertical, -10) }
                    Circle().fill(.white).frame(width: 8, height: 8).shadow(color: account.color, radius: 6).position(here).opacity(grow)
                    HStack { Text(label(start)); Spacer(); Text(label(r)) }.quiet(10.5).offset(y: h + 2)
                    if let at, let p = pts.min(by: { abs(X($0.0) - at) < abs(X($1.0) - at) }), at <= here.x + 6 {
                        Path { q in q.move(to: CGPoint(x: X(p.0), y: 0)); q.addLine(to: CGPoint(x: X(p.0), y: h)) }.stroke(.primary.opacity(0.35), lineWidth: 1)
                        Text("\(Int(p.1))% at \(label(p.0))").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8).padding(.vertical, 3).background(Color(hex: 0x26262C), in: Capsule()).foregroundStyle(.white).fixedSize().position(x: max(50, min(w - 50, X(p.0))), y: 8)
                    }
                }.contentShape(Rectangle()).onContinuousHover { e in if case .active(let p) = e { at = p.x } else { at = nil } }
            } else { Text("The chart starts with your next message").quiet().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }.onAppear { withAnimation(Move.calm ? nil : .easeInOut(duration: 0.8).delay(0.12)) { grow = 1 } }
    }
    private func label(_ t: Double) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = five ? "h:mm a" : "EEE h a"; return f.string(from: Date(timeIntervalSince1970: t))
    }
    private func points(_ start: Double, _ now: Double, _ l: Limit) -> [(Double, Double)] {
        var out: [(Double, Double)] = [(start, 0)], step = (now - start) / 40, last = start
        if step <= 0 { step = 60 }
        for h in store.history[account.name] ?? [] where h.t > start && h.t <= now { let v = five ? h.five : h.week; if v >= 0, h.t - last >= step { out.append((h.t, max(v, out.last?.1 ?? 0))); last = h.t } }
        if l.lapsed { return out.count > 1 ? out : out + [(now, l.pct)] }
        out.append((now, l.pct)); return out
    }
    private func smooth(_ p: inout Path, _ a: [CGPoint]) {
        guard let f = a.first else { return }; p.move(to: f)
        for i in 1..<max(1, a.count) { let u = a[i - 1], v = a[i], m = (u.x + v.x) / 2; p.addCurve(to: v, control1: CGPoint(x: m, y: u.y), control2: CGPoint(x: m, y: v.y)) }
    }
}
struct HeatMap: View {
    let account: Account, days: [Int: Int]
    @Local private var over: Int? = nil
    @Local private var here = false
    var body: some View {
        let now = TokenStore.day(Date().timeIntervalSince1970), wd = (Calendar.current.component(.weekday, from: Date()) + 5) % 7, first = now - wd - 28, top = Double(max(1, days.values.max() ?? 1))
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                VStack(spacing: 4) { ForEach(["M", "T", "W", "T", "F", "S", "S"].indices, id: \.self) { i in Text(["M", "T", "W", "T", "F", "S", "S"][i]).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.primary.opacity(0.45)).frame(width: 11, height: 15) } }
                ForEach(0..<5, id: \.self) { w in VStack(spacing: 4) { ForEach(0..<7, id: \.self) { d in
                    let k = first + w * 7 + d, v = Double(days[k] ?? 0), s = v > 0 ? 0.2 + 0.8 * pow(v / top, 0.55) : 0
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(k > now ? Color.clear : v > 0 ? account.color.opacity(s) : .primary.opacity(0.08)).overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).stroke(k == now ? Color.primary.opacity(0.75) : .clear, lineWidth: 1.4))
                        .frame(height: 15).scaleEffect(here ? (over == k ? 1.2 : 1) : 0.2).opacity(here ? 1 : 0).animation(Move.calm ? nil : Move.pop.delay(Double(w * 7 + d) * 0.008), value: here).onHover { over = $0 ? k : over == k ? nil : over }
                } } }
            }
            let k = over ?? now
            Text(k == now ? "Today: \(shortCount(days[now] ?? 0)) new tokens" : "\(name(k)): \(shortCount(days[k] ?? 0))").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.primary.opacity(0.75)).lineLimit(1)
        }.onAppear { here = true }
    }
    private func name(_ d: Int) -> String { let f = DateFormatter(); f.timeZone = TimeZone(secondsFromGMT: 0); f.dateFormat = "EEE d MMM"; return f.string(from: Date(timeIntervalSince1970: Double(d) * 86400 + 43200)) }
}
struct ModelBar: View {
    let account: Account, models: [String: Int]
    @Local private var full = false
    var body: some View {
        let all = max(1, models.values.reduce(0, +)), list = models.sorted { $0.value > $1.value }.prefix(4)
        VStack(alignment: .leading, spacing: 8) {
            if list.isEmpty { Text("Models used in the last 7 days will show here").quiet().frame(maxWidth: .infinity, alignment: .leading) }
            else {
                GeometryReader { g in HStack(spacing: 3) { ForEach(Array(list.enumerated()), id: \.element.key) { i, m in Capsule().fill(shade(i)).frame(width: full ? max(6, (g.size.width - 9) * CGFloat(m.value) / CGFloat(all)) : 6) } } }.frame(height: 7)
                HStack(spacing: 14) { ForEach(Array(list.enumerated()), id: \.element.key) { i, m in HStack(spacing: 5) { Circle().fill(shade(i)).frame(width: 7, height: 7); Text(m.key).font(.system(size: 12, weight: .semibold)); Text("\(Int((Double(m.value) / Double(all) * 100).rounded()))%").quiet(12) } }; Spacer(); Text("Last 7 days").quiet(11.5) }
            }
        }.padding(.horizontal, 14).padding(.vertical, 12).card(18).onAppear { withAnimation(Move.calm ? nil : .spring(response: 0.7, dampingFraction: 0.8).delay(0.2)) { full = true } }
    }
    private func shade(_ i: Int) -> Color { [account.color, account.light, .primary.opacity(0.5), .primary.opacity(0.28)][min(i, 3)] }
}

// MARK: Music

struct MusicPage: View {
    @ObservedObject private var m = MediaStore.shared
    @Local private var drag: Double? = nil
    var body: some View {
        if m.has {
            HStack(spacing: 22) {
                Button { m.openSource(); NotchModel.shared.close() } label: { Art(size: 156, corner: 24).tilt(24, 16).shadow(color: Color(nsColor: m.tint).opacity(0.65), radius: m.now.playing ? 26 : 8, y: 6).scaleEffect(m.now.playing ? 1 : 0.9).animation(Move.pop, value: m.now.playing) }.buttonStyle(Press(scale: 0.95)).arrive(0)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) { Text(m.now.title).font(.system(size: 18, weight: .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true); if !m.now.artist.isEmpty { Text(m.now.artist).font(.system(size: 13.5)).foregroundStyle(.primary.opacity(0.68)).lineLimit(1) } }
                        Spacer(minLength: 10); Wave(color: m.tint.lifted(0.2), playing: m.now.playing, bars: 7).frame(width: 44, height: 26)
                    }.id(m.now.title).transition(.modifier(active: Haze(amount: 1, x: 24, y: 0), identity: Haze(amount: 0, y: 0)))
                    Spacer(minLength: 8)
                    scrub
                    HStack(spacing: 14) {
                        big("backward.fill", 17, "prev"); big(m.now.playing ? "pause.fill" : "play.fill", 25, "toggle"); big("forward.fill", 17, "next"); Spacer()
                        Chip("Open \(m.appName.isEmpty ? "app" : m.appName)", icon: "arrow.up.forward") { m.openSource(); NotchModel.shared.close() }
                    }.padding(.top, 6)
                }.frame(height: 156).arrive(1)
            }.padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 6)
        } else {
            VStack(spacing: 12) {
                Buddy(mood: .sleepy, size: 2, color: .primary).frame(height: 50); Text("Nothing is playing").font(.system(size: 15, weight: .semibold)); Text("Start a song or a video in any app and it shows up here.").quiet()
                HStack { ForEach(["Spotify", "Music", "Brave Browser", "Safari"].filter { Paths.exists("/Applications/\($0).app") || Paths.exists("/System/Applications/\($0).app") }.prefix(3), id: \.self) { n in Chip("Open \(n)") { run("/usr/bin/open", ["-a", n]); NotchModel.shared.close() } } }
            }.frame(maxWidth: .infinity).frame(height: 190).arrive(0)
        }
    }
    private func big(_ i: String, _ s: CGFloat, _ c: String) -> some View { Button { haptic(); m.send(c) } label: { Image(systemName: i).font(.system(size: s, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: 40, height: 38) }.buttonStyle(Press(scale: 0.78)) }
    private var scrub: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let d = m.now.duration, p = drag ?? m.now.position, share = d > 0 ? min(1, p / d) : 0
            VStack(spacing: 4) {
                GeometryReader { g in
                    ZStack(alignment: .leading) { Capsule().fill(.primary.opacity(0.16)); Capsule().fill(LinearGradient(colors: [Color(nsColor: m.tint), Color(nsColor: m.tint.lifted(0.35))], startPoint: .leading, endPoint: .trailing)).frame(width: max(7, g.size.width * share)) }
                        .frame(height: drag == nil ? 7 : 11).frame(maxHeight: .infinity).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { e in guard d > 0 else { return }; NotchModel.shared.menuOpen = true; withAnimation(Move.pop) { drag = max(0, min(1, e.location.x / g.size.width)) * d } }.onEnded { _ in NotchModel.shared.menuOpen = false; if let x = drag { m.seek(x) }; withAnimation(Move.pop) { drag = nil } })
                }.frame(height: 16)
                HStack { Text(clock(Int(p))); Spacer(); Text(d > 0 ? "-" + clock(Int(max(0, d - p))) : "Live") }.font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(.primary.opacity(0.6))
            }
        }
    }
}
