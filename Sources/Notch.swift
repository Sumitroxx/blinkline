// Notch: the window, how it senses the pointer, and the shape that everything grows out of.
import AppKit
import SwiftUI

enum Phase { case tucked, peek, open }
enum Tab: String, CaseIterable, Identifiable {
    case home, claude, helper, usage, music, focus, controls, shelf, notes, mac, settings
    var id: String { rawValue }
    var title: String { self == .helper ? "Blinky" : rawValue.capitalized }
    var symbol: String {
        switch self {
        case .home: return "house.fill"; case .claude: return "bubble.left.and.text.bubble.right.fill"; case .helper: return "hand.point.up.left.fill"; case .usage: return "chart.line.uptrend.xyaxis"; case .music: return "music.note"
        case .focus: return "timer"; case .controls: return "switch.2"; case .shelf: return "tray.full.fill"; case .notes: return "text.quote"; case .mac: return "waveform.path.ecg"; case .settings: return "gearshape.fill"
        }
    }
    /// The pages this person uses. Settings always stays, so nothing can be lost.
    static var shown: [Tab] { allCases.filter { $0 == .settings || (!Prefs.shared.hiddenPages.contains($0.rawValue) && $0.possible) } }
    static var left: [Tab] { let s = shown; return Array(s.prefix((s.count + 1) / 2)) }
    static var right: [Tab] { let s = shown; return Array(s.dropFirst((s.count + 1) / 2)) }
    /// Claude's pages only exist for people who use Claude.
    var possible: Bool { self == .usage ? UsageStore.shared.known : ![.claude, .helper].contains(self) || AccountStore.shared.on }
    var about: String {
        switch self {
        case .home: return "Everything at a glance"; case .claude: return "Your chats, and a box to ask"; case .helper: return "Talk, and it uses your Mac"; case .usage: return "How much of your plan is left"; case .music: return "What's playing"
        case .focus: return "Timer with breaks"; case .controls: return "Switches for your Mac"; case .shelf: return "Drop files, use them anywhere"; case .notes: return "Notes and teleprompter"
        case .mac: return "How your Mac is doing"; case .settings: return ""
        }
    }
    var index: Int { Tab.allCases.firstIndex(of: self)! }
}

final class NotchModel: ObservableObject {
    static let shared = NotchModel()
    static let width: CGFloat = 660, header: CGFloat = 46
    @Published private(set) var phase = Phase.tucked
    @Published private(set) var tab = Tab(rawValue: Prefs.str("lastTab", "home")) ?? .home
    @Published var pageHeight: CGFloat = 300
    @Published private(set) var mounted = false
    @Published private(set) var dropping = false
    @Published private(set) var dropRight = false
    @Published private(set) var bulge: CGFloat = 0          // the lower edge swells and settles, like liquid
    @Published private(set) var barHeight: CGFloat = 30
    @Published private(set) var notchWidth: CGFloat = 0
    private(set) var direction: CGFloat = 1, pinned = false
    var hovering = false, menuOpen = false
    weak var host: NotchController?

    var hasNotch: Bool { notchWidth > 0 }
    var open: Bool { phase == .open }
    @Published var mirror = false
    /// The first-time setup, or one step of it opened from Settings.
    @Published var setup: SetupStep?
    var prompting: Bool { NoteStore.shared.prompting }
    /// Size of the black shape for what is showing now.
    var size: CGSize {
        switch phase {
        case .tucked: return hasNotch ? CGSize(width: notchWidth, height: barHeight) : CGSize(width: 90, height: 0)
        case .peek:
            if Live.shared.peek?.id == "helper", Helper.shared.small { return CGSize(width: hasNotch ? notchWidth + HelperPeek.side * 2 : 230, height: max(30, barHeight)) }
            if Live.shared.peek?.id == "helper" { return CGSize(width: HelperPeek.width, height: HelperPeek.height() + (hasNotch ? barHeight - 4 : 0)) }
            let p = Live.shared.peek, tall = p?.tall ?? false
            return CGSize(width: tall ? max(PeekView.width(p!), notchWidth + 150) : (hasNotch ? notchWidth + 116 : 190), height: tall ? max(62, barHeight + 40) : max(30, barHeight))
        case .open: return CGSize(width: NotchModel.width, height: NotchModel.header + (dropping ? 176 : pageHeight))
        }
    }
    func setScreen(_ s: NSScreen) {
        let h = s.frame.maxY - s.visibleFrame.maxY; barHeight = h > 20 ? h : 30
        if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea { notchWidth = max(0, r.minX - l.maxX) } else { notchWidth = 0 }
    }
    private func splash(_ b: CGFloat) {
        guard !Move.calm else { return }
        withAnimation(.easeOut(duration: 0.09)) { bulge = b }
        after(0.09) { withAnimation(.spring(response: 0.42, dampingFraction: 0.36)) { self.bulge = 0 } }
    }
    func open(_ t: Tab? = nil, pinned p: Bool = false) {
        guard phase != .open else { if let t { go(t) }; if p { pinned = true; host?.key() }; return }
        if let t { tab = Tab.shown.contains(t) ? t : Tab.shown[0] } else if !Prefs.shared.rememberTab || !Tab.shown.contains(tab) { tab = suggested }
        guard mounted else { mounted = true; DispatchQueue.main.async { self.open(t ?? self.tab, pinned: p) }; return }
        pinned = p; host?.grow(); haptic(.levelChange)
        withAnimation(Move.open) { phase = .open }
        splash(9); if p { host?.key() }; Live.shared.feel(.curious, 0.9)
        warm()
    }
    /// Opens on the page that matters now: a waiting chat first, otherwise Home.
    func mount() { if !mounted { if !Prefs.shared.rememberTab { tab = suggested }; mounted = true } }
    func unmount() { if phase != .open { mounted = false } }
    private var suggested: Tab { !ChatStore.shared.needing.isEmpty && Tab.shown.contains(.claude) ? .claude : Tab.shown[0] }
    private func warm() {
        ControlStore.shared.refresh(); UsageStore.shared.fetch(force: true); TokenStore.shared.update(); ChatStore.shared.refresh(); Live.shared.remood()
    }
    func close() {
        guard phase == .open, !prompting else { return }
        pinned = false; dropping = false; mirror = false
        withAnimation(Move.close) { phase = resting }
        host?.settleSoon(); after(0.3) { if !self.open { self.host?.release() } }
    }
    private var resting: Phase { Live.shared.peek != nil ? .peek : .tucked }
    /// Moves between the dot and the small live view when something starts or ends.
    func settle() {
        guard phase != .open, phase != resting else { host?.fit(); return }
        host?.grow(); let up = resting == .peek
        withAnimation(up ? Move.open : Move.close) { phase = resting }
        if up { splash(6) }
        host?.settleSoon()
    }
    /// The helper's view changes size as it talks and works.
    func resize() { guard phase == .peek else { return }; withAnimation(Move.tab) { objectWillChange.send() }; host?.fit() }
    func go(_ x: Tab) {
        let t = Tab.shown.contains(x) ? x : Tab.shown[0]
        guard t != tab || mirror else { return }
        direction = t.index > tab.index ? 1 : -1; haptic(); mirror = false
        withAnimation(Move.tab) { tab = t }
        Prefs.d.set(t.rawValue, forKey: "lastTab"); splash(4)
    }
    func step(_ n: Int) { let a = Tab.shown, i = (a.firstIndex(of: tab) ?? 0) + n; if a.indices.contains(i) { go(a[i]) } else { splash(-5) } }
    func drag(_ on: Bool, right: Bool = false) {
        if on, phase != .open { open(.shelf) }
        if on != dropping { withAnimation(Move.open) { dropping = on }; Live.shared.feel(on ? .hungry : .happy, on ? 60 : 0.6) }
        if right != dropRight { withAnimation(Move.pop) { dropRight = right }; haptic() }
    }
}

// MARK: window

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }      // allowed to sit over the menu bar
}

/// False while a page is being prepared out of sight, true once it is really on screen.
private struct ShownKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues { var shown: Bool { get { self[ShownKey.self] } set { self[ShownKey.self] = newValue } } }

/// Hosts the SwiftUI views, works on the first click, and accepts things dropped on it.
final class NotchHost: NSHostingView<RootView> {
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func cursorUpdate(with e: NSEvent) {}          // otherwise the arrow is redrawn on every animated frame
    required init(rootView: RootView) {
        super.init(rootView: rootView); sizingOptions = []; registerForDraggedTypes([.fileURL, .URL, .png, .tiff, .string])
    }
    required init?(coder: NSCoder) { fatalError() }
    private func right(_ s: NSDraggingInfo) -> Bool { convert(s.draggingLocation, from: nil).x > bounds.midX + 90 }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { draggingUpdated(s) }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation {
        if s.draggingSource != nil { return [] }                        // something of ours being dragged out
        NotchModel.shared.drag(true, right: right(s)); return .copy
    }
    override func draggingExited(_ s: NSDraggingInfo?) { NotchModel.shared.drag(false) }
    override func prepareForDragOperation(_ s: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let air = right(s), ok = ShelfStore.shared.take(s.draggingPasteboard); NotchModel.shared.drag(false)
        if ok { Live.shared.feel(.happy, 1.6); if air, let f = ShelfStore.shared.items.first { ShelfStore.shared.airdrop([f]) } }
        return ok
    }
}

final class NotchController: NSObject {
    let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let model = NotchModel.shared
    private var monitors: [Any] = [], poll: Timer?, inSince: Date?, outSince: Date?, dragCount = NSPasteboard(name: .drag).changeCount, wasIn = false
    private var swipe: CGFloat = 0, swiped = false, shrink: DispatchWorkItem?
    /// The clear window around the black shape. The tallest page has to fit in it, with room for its glow.
    static var canvas: NSSize { NSSize(width: 760, height: max(620, min(740, (NSScreen.screens.first?.frame.height ?? 900) - 120))) }
    private var screen: NSScreen? { NSScreen.screens.first }

    func start() {
        model.host = self
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.hidesOnDeactivate = false; panel.isMovable = false
        panel.level = .popUpMenu; panel.becomesKeyOnlyIfNeeded = true; panel.ignoresMouseEvents = true; panel.animationBehavior = .none; panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.contentView = NotchHost(rootView: RootView())
        apply(); if ProcessInfo.processInfo.environment["BLINKLINE_NOHOVER"] == nil { watch() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.apply() }
    }
    func apply() {
        if let s = screen { model.setScreen(s) }
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, Prefs.shared.fullScreen ? .fullScreenAuxiliary : .fullScreenNone]
        panel.appearance = Prefs.shared.tone == .auto ? nil : NSAppearance(named: Prefs.shared.tone == .dark ? .darkAqua : .aqua)
        if Prefs.shared.island { fit(now: true); panel.orderFrontRegardless() } else { panel.orderOut(nil) }
    }

    // MARK: size: full size only while something is moving or open, otherwise just a sliver at the top

    private func setHeight(_ h: CGFloat) {
        guard let s = screen else { return }
        let w = NotchController.canvas.width, f = NSRect(x: (s.frame.midX - w / 2).rounded(), y: s.frame.maxY - h, width: w, height: h)
        if panel.frame != f { panel.setFrame(f, display: true) }
    }
    func grow() { shrink?.cancel(); setHeight(NotchController.canvas.height) }
    /// Grows at once. Gets smaller only after the shape has settled, or the window's edge would cut the shape off flat.
    func fit(now: Bool = false) {
        guard model.phase != .open else { grow(); return }
        let h = model.phase == .peek ? model.size.height + 34 : max(model.size.height, 12)
        if now || h >= panel.frame.height { setHeight(h) } else { settleSoon() }
    }
    func settleSoon() {
        shrink?.cancel(); let w = DispatchWorkItem { [weak self] in self?.fit(now: true); if self?.model.open == false, self?.inSince == nil { self?.model.unmount() }; self?.track() }
        shrink = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: w)
    }
    func key() { if !panel.isKeyWindow { panel.makeKeyAndOrderFront(nil) } }
    /// Hands the keyboard back to the app you were in.
    func release() {
        guard panel.isKeyWindow else { return }
        panel.makeFirstResponder(nil); panel.orderOut(nil); if Prefs.shared.island { panel.orderFrontRegardless() }
    }

    // MARK: pointer

    private func watch() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in self?.track() } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] e in self?.track(); return e } as Any)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self else { return }
            self.dragCount = NSPasteboard(name: .drag).changeCount
            if self.model.open, self.model.setup == nil, !self.inside(NSEvent.mouseLocation, 0) { self.model.close() }       // a click anywhere else always closes it
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] e in self?.scroll(e) ?? e } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] e in self?.press(e) ?? e } as Any)
        poll = every(0.25, tolerance: 0.05) { [weak self] in self?.track() }        // safety net for a missed event
    }
    /// True when the point is on the black shape. The very top edge of the screen counts too.
    private func inside(_ p: NSPoint, _ m: CGFloat) -> Bool {
        guard let s = screen else { return false }
        let z = model.size; return abs(p.x - s.frame.midX) <= z.width / 2 + m && p.y >= s.frame.maxY - z.height - m && p.y <= s.frame.maxY + 1
    }
    /// The invisible strip that opens the notch. Wide and forgiving, so a fast flick to the top works.
    private func hot(_ p: NSPoint, _ files: Bool) -> Bool {
        guard let s = screen else { return false }
        if files { return abs(p.x - s.frame.midX) < 240 && p.y >= s.frame.maxY - 60 }
        if model.phase == .peek { return inside(p, 5) }
        return abs(p.x - s.frame.midX) < (model.hasNotch ? model.notchWidth / 2 + 60 : 110) && p.y >= s.frame.maxY - (model.hasNotch ? model.barHeight : 12)
    }
    func track() {
        guard Prefs.shared.island || model.open, let s = screen else { return }
        let p = NSEvent.mouseLocation, down = NSEvent.pressedMouseButtons & 1 == 1
        if model.phase != .tucked { Gaze.shared.aim(p, from: CGPoint(x: s.frame.midX, y: s.frame.maxY - 22)) }
        let files = down && NSPasteboard(name: .drag).changeCount != dragCount && !model.open && NSPasteboard(name: .drag).types?.contains(where: { [.fileURL, .URL, .png, .tiff, .string].contains($0) }) == true
        let on = inside(p, 2); if panel.ignoresMouseEvents == (on || files) { panel.ignoresMouseEvents = !(on || files) }
        if model.open {
            let here = inside(p, 12); model.hovering = here
            if here { outSince = nil; if wasIn == false { wasIn = true }; if model.pinned, on { model.unpin() }; return }
            guard !down, !held else { outSince = nil; return }
            if outSince == nil { outSince = Date(); after(0.2) { [weak self] in self?.track() }; return }
            if Date().timeIntervalSince(outSince!) >= 0.18 { outSince = nil; model.close() }
            return
        }
        let ear = Live.shared.peek?.id == "helper" && (!Helper.shared.small || p.x > s.frame.midX + (model.hasNotch ? model.notchWidth / 2 : 40))          // its answer stays put, and so does the stop button
        if model.phase == .peek, !files, Live.shared.peek?.tall == true || ear {       // a banner stays put and waits for the click
            model.hovering = inside(p, 5); inSince = nil; return
        }
        let h = hot(p, files); model.hovering = h && model.phase == .peek
        guard h, !down || files else { if inSince != nil { inSince = nil; settleSoon() }; return }
        if inSince == nil { model.mount() }
        let wait = files ? 0.02 : model.phase == .peek ? max(0.16, Prefs.shared.hoverDelay) : Prefs.shared.hoverDelay
        if inSince == nil { inSince = Date(); after(wait + 0.01) { [weak self] in self?.track() }; return }
        if Date().timeIntervalSince(inSince!) >= wait {
            inSince = nil; outSince = nil; files ? model.drag(true) : model.open()
        }
    }
    /// Reasons to stay open although the pointer has left.
    private var held: Bool {
        if model.setup != nil || model.pinned || model.prompting || model.dropping || model.menuOpen { return true }
        if model.tab == .claude, AskStore.shared.hot { return true }
        if model.tab == .helper, case .reading = VoiceCheck.shared.step { return true }          // you are reading aloud, and the microphone is on
        return panel.isKeyWindow && !AskStore.shared.text.isEmpty      // halfway through typing a question
    }

    // MARK: swipes and keys

    private func scroll(_ e: NSEvent) -> NSEvent? {
        if e.window === panel, model.phase == .peek, Live.shared.banner {          // swipe a banner up, or sideways, to send it away
            if e.phase == .began { swipe = 0; swiped = false }; if e.momentumPhase != [] { return nil }
            let up = e.isDirectionInvertedFromDevice ? -e.scrollingDeltaY : e.scrollingDeltaY; swipe += max(up, abs(e.scrollingDeltaX) * 0.7)
            if !swiped, swipe > 16 { swiped = true; Live.shared.away() }
            return nil
        }
        if e.window === panel, model.open, model.tab == .claude, abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) || ChatStore.shared.slide != nil {        // swipe a chat off the list
            if e.momentumPhase != [] { return nil }
            if ChatStore.shared.pull(e.scrollingDeltaX, ended: e.phase == .ended || e.phase == .cancelled) { return nil }
        }
        guard e.window === panel, model.open, !model.prompting, model.setup == nil else { return e }
        if e.phase == .began { swipe = 0; swiped = false }
        guard abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) * 1.3 || (swipe != 0 && e.phase != []) else { return e }
        if e.momentumPhase != [] { return nil }
        swipe += e.scrollingDeltaX
        if !swiped, abs(swipe) > 46 { swiped = true; model.step(swipe < 0 ? 1 : -1) }
        if e.phase == .ended || e.phase == .cancelled { swipe = 0 }
        return nil
    }
    private func press(_ e: NSEvent) -> NSEvent? {
        guard e.window === panel, model.open else { return e }
        let typing = panel.firstResponder is NSText
        if e.keyCode == 53 {
            if model.setup != nil, SetupStore.shared.single { SetupStore.shared.cancel(); return nil }          // back to the page you came from
            if model.prompting { withAnimation(Move.open) { NoteStore.shared.prompting = false; NoteStore.shared.playing = false; NoteStore.shared.camera = false } } else { model.close() }; return nil
        }
        if model.prompting {
            let N = NoteStore.shared
            switch e.keyCode { case 49: N.playing.toggle(); case 126: N.speed = min(120, N.speed + 4); case 125: N.speed = max(8, N.speed - 4); case 123: N.rewind += 1; default: return e }
            return nil
        }
        if e.modifierFlags.contains(.command), let n = Int(e.charactersIgnoringModifiers ?? ""), n <= 9 { let a = Tab.shown, i = n == 0 ? 9 : n - 1; if a.indices.contains(i) { model.go(a[i]) }; return nil }
        if !typing, e.modifierFlags.intersection([.command, .control]).isEmpty, let c = e.characters, c.count == 1, c.first!.isLetter || c.first!.isNumber {      // just start typing to ask
            guard model.setup == nil else { return e }
            model.go(Tab.shown.contains(.claude) ? .claude : .home); AskStore.shared.text += c; AskStore.shared.focus += 1; return nil
        }
        if !typing { if e.keyCode == 124 { model.step(1); return nil }; if e.keyCode == 123 { model.step(-1); return nil } }
        return e
    }
}
extension NotchModel { func unpin() { pinned = false } }

// MARK: shape

/// Grows out of the screen's top edge: small inverse curves where it meets the edge, soft corners below,
/// and a lower edge that can swell (bulge) like a drop.
struct NotchShape: Shape {
    static let ear: CGFloat = 9
    var radius: CGFloat, bulge: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(radius, bulge) } set { radius = newValue.first; bulge = newValue.second } }
    func path(in b: CGRect) -> Path {
        let e = min(NotchShape.ear, b.height), x0 = b.minX + NotchShape.ear, x1 = b.maxX - NotchShape.ear, h = b.maxY, r = max(0, min(radius, b.height - e, (x1 - x0) / 2)), k = r * 0.38
        var p = Path()
        p.move(to: CGPoint(x: x0 - e, y: b.minY)); p.addQuadCurve(to: CGPoint(x: x0, y: b.minY + e), control: CGPoint(x: x0, y: b.minY))
        p.addLine(to: CGPoint(x: x0, y: h - r)); p.addCurve(to: CGPoint(x: x0 + r, y: h), control1: CGPoint(x: x0, y: h - k), control2: CGPoint(x: x0 + k, y: h))
        let mid = b.midX, w = (x1 - x0) / 2 - r
        p.addCurve(to: CGPoint(x: mid, y: h + bulge), control1: CGPoint(x: x0 + r + w * 0.45, y: h), control2: CGPoint(x: mid - w * 0.4, y: h + bulge))
        p.addCurve(to: CGPoint(x: x1 - r, y: h), control1: CGPoint(x: mid + w * 0.4, y: h + bulge), control2: CGPoint(x: x1 - r - w * 0.45, y: h))
        p.addCurve(to: CGPoint(x: x1, y: h - r), control1: CGPoint(x: x1 - k, y: h), control2: CGPoint(x: x1, y: h - k))
        p.addLine(to: CGPoint(x: x1, y: b.minY + e)); p.addQuadCurve(to: CGPoint(x: x1 + e, y: b.minY), control: CGPoint(x: x1, y: b.minY)); p.closeSubpath()
        return p
    }
}

// MARK: root

struct RootView: View {
    @ObservedObject private var model = NotchModel.shared
    @ObservedObject private var live = Live.shared
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var notes = NoteStore.shared
    @Environment(\.colorScheme) private var scheme

    private var shape: NotchShape { NotchShape(radius: model.phase == .open ? 34 : model.phase == .peek ? (model.size.height > 40 ? 24 : 14) : 8, bulge: model.bulge) }
    private var dark: Bool { model.phase != .open || scheme == .dark }
    var body: some View {
        let z = model.size
        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                if model.mounted {      // built while the pointer is still arriving, so the opening itself never stutters
                    let up = model.phase == .open
                    Glow(colors: glow, on: prefs.glow).frame(width: z.width, height: z.height).opacity(up ? (scheme == .dark ? 0.62 : 0.24) : 0)
                    OpenView().environment(\.shown, up).modifier(Haze(amount: up ? 0 : 1, y: -12)).animation(up ? Move.open.delay(0.03) : .easeOut(duration: 0.11), value: up).allowsHitTesting(up)
                }
                if model.phase == .peek, let p = live.peek {
                    PeekView(peek: p).frame(width: z.width, height: z.height).id(p.id)
                        .transition(.modifier(active: Haze(amount: 1, y: -6), identity: Haze(amount: 0, y: 0)))
                }
            }
            .frame(width: z.width + NotchShape.ear * 2, height: z.height, alignment: .top)
            .clipShape(shape)
            .background { Backdrop(shape: shape, dark: dark, glass: prefs.look.glassy && model.phase == .open, lifted: model.phase == .open) }
            .overlay { if model.phase == .open { Rim(shape: shape) } }
            .overlay(alignment: .bottom) { Sparks(burst: live.burst).frame(width: z.width, height: 10).allowsHitTesting(false) }
            .environment(\.colorScheme, dark ? .dark : .light)
            Handle().opacity(model.phase == .tucked ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
    }
    /// Light at the bottom of the panel, picked from what the page is about.
    private var glow: [Color] {
        switch model.tab {
        case .music where MediaStore.shared.has: return [Color(nsColor: MediaStore.shared.tint), Color(nsColor: MediaStore.shared.tint2)]
        case .focus: return FocusStore.shared.resting ? [.good, Color(hex: 0x2AA7A0)] : [Color(hex: 0xFF9F0A), Color(hex: 0xFF5E3A)]
        case .mac: return [Health.shared.verdict.1, Color(hex: 0x3D9BFF)]
        case .shelf: return [Color(hex: 0x3D9BFF), Color(hex: 0x34C7A5)]
        case .notes: return [Color(hex: 0xFFD27A), Color(hex: 0xF25CA2)]
        case .controls, .settings: return [Color(hex: 0x8C7BFF), Color(hex: 0x3D9BFF)]
        default: let a = Account.all; return [a.first?.color ?? Color(hex: 0x3D9BFF), a.count > 1 ? a[1].color : Color(hex: 0x8C7BFF)]
        }
    }
}

/// Content that comes into focus: blurred, faded and a little higher at first.
struct Haze: ViewModifier {
    var amount: CGFloat, x: CGFloat = 0, y: CGFloat
    func body(content: Content) -> some View { let a = Move.calm ? 0 : amount; return content.blur(radius: a * 10).opacity(1 - amount).offset(x: x * a, y: y * a) }          // with Reduce Motion on it only fades
}

/// Both materials stay in place and cross-fade, so the shape always grows out of the edge instead of appearing.
struct Backdrop: View {
    let shape: NotchShape, dark: Bool, glass: Bool, lifted: Bool
    @ObservedObject private var prefs = Prefs.shared
    var body: some View {
        ZStack {
            if prefs.look.glassy, #available(macOS 26.0, *) {
                Color.clear.glassEffect(prefs.look == .clear ? .clear.tint(dark ? .black.opacity(0.35) : .white.opacity(0.25)) : .regular, in: shape).opacity(lifted ? 1 : 0)
            }
            shape.fill(dark ? Color.black : Color(hex: 0xF4F4F7)).shadow(color: .black.opacity(lifted ? 0.42 : 0), radius: lifted ? 22 : 0, y: lifted ? 10 : 0).opacity(glass ? 0 : 1)
        }
    }
}

/// A hairline of light around the lower edge. While Claude works, a spark in the account's colour travels along it.
struct Rim: View {
    let shape: NotchShape
    @ObservedObject private var chats = ChatStore.shared
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let who = Account.all.filter { a in chats.working.contains { $0.account == a.name } }
        ZStack {
            shape.stroke(LinearGradient(colors: [.clear, .primary.opacity(scheme == .dark ? 0.16 : 0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            Runners(radius: shape.radius, colors: who.map { $0.ns.lifted(0.3) })
        }.allowsHitTesting(false)
    }
}
/// The travelling sparks. The path is ours, the movement is done by the graphics system, so it costs almost nothing.
struct Runners: NSViewRepresentable {
    var radius: CGFloat, colors: [NSColor]
    final class V: NSView {
        var radius: CGFloat = 34, colors: [NSColor] = [], made: [NSColor] = []
        override var isFlipped: Bool { true }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); draw2() }
        func draw2() {
            guard let layer, bounds.height > 60 else { layer?.sublayers?.forEach { $0.removeFromSuperlayer() }; made = []; return }
            let path = NotchShape(radius: radius, bulge: 0).path(in: bounds).cgPath
            if made != colors {
                made = colors; layer.sublayers?.forEach { $0.removeFromSuperlayer() }
                for (n, c) in colors.enumerated() { for i in 0..<4 {
                    let l = CAShapeLayer(); l.fillColor = nil; l.strokeColor = c.withAlphaComponent(0.95 - 0.22 * CGFloat(i)).cgColor; l.lineWidth = 2.4 - 0.4 * CGFloat(i); l.lineCap = .round
                    l.shadowColor = c.cgColor; l.shadowRadius = 5; l.shadowOpacity = i == 0 ? 1 : 0; l.shadowOffset = .zero; l.strokeStart = 0; l.strokeEnd = 0; layer.addSublayer(l)
                    guard !Move.calm else { continue }
                    let tail = 0.018 + 0.03 * Double(i), g = CAAnimationGroup(), a = CABasicAnimation(keyPath: "strokeStart"), b = CABasicAnimation(keyPath: "strokeEnd")
                    a.fromValue = 0.02 - tail; a.toValue = 0.68 - tail; b.fromValue = 0.02; b.toValue = 0.68
                    let o = CAKeyframeAnimation(keyPath: "opacity"); o.values = [0, 1, 1, 0]; o.keyTimes = [0, 0.12, 0.88, 1]
                    g.animations = [a, b, o]; g.duration = 4.6; g.repeatCount = .infinity; g.timingFunction = CAMediaTimingFunction(controlPoints: 0.45, 0.1, 0.55, 0.9); g.timeOffset = 4.6 * Double(n) / Double(max(1, colors.count)); l.add(g, forKey: "run")
                } }
            }
            CATransaction.begin(); CATransaction.setDisableActions(true); layer.sublayers?.forEach { ($0 as? CAShapeLayer)?.path = path; $0.frame = bounds }; CATransaction.commit()
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.wantsLayer = true; v.layer?.masksToBounds = false; return v }
    func updateNSView(_ v: V, context: Context) { v.radius = radius; v.colors = colors; v.draw2() }
}
/// Rocks its content gently from side to side, again without the app doing any work per frame.
struct Sway<C: View>: NSViewRepresentable {
    var on: Bool, content: C
    init(_ on: Bool, @ViewBuilder _ c: () -> C) { self.on = on; content = c() }
    final class V: NSView {
        var host: NSHostingView<C>?, on = false
        override func layout() { super.layout(); host?.frame = bounds; move() }
        override var intrinsicContentSize: NSSize { host?.fittingSize ?? .zero }
        func move() {
            layer?.removeAnimation(forKey: "sway"); guard on, !Move.calm, bounds.width > 0 else { return }
            func m(_ d: CGFloat, _ y: CGFloat) -> CATransform3D { let c = CGPoint(x: bounds.midX, y: bounds.midY); return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-c.x, -c.y, 0), CATransform3DMakeRotation(d * .pi / 180, 0, 0, 1)), CATransform3DMakeTranslation(c.x, c.y + y, 0)) }
            let a = CAKeyframeAnimation(keyPath: "sublayerTransform"); a.values = [m(-8, 0), m(0, 1.6), m(8, 0), m(0, 1.6), m(-8, 0)]; a.duration = 1.16; a.repeatCount = .infinity; a.calculationMode = .cubic; layer?.add(a, forKey: "sway")
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.wantsLayer = true; v.layer?.masksToBounds = false; let h = NSHostingView(rootView: content); h.wantsLayer = true; v.host = h; v.addSubview(h); return v }
    func updateNSView(_ v: V, context: Context) { v.host?.rootView = content; if v.on != on { v.on = on; v.move() } }
}

/// Soft drifting light. Drawn and moved by the graphics system itself, so it costs the app nothing.
struct Glow: NSViewRepresentable {
    var colors: [Color], on: Bool
    final class V: NSView {
        let a = CAGradientLayer(), b = CAGradientLayer()
        override init(frame f: NSRect) {
            super.init(frame: f); wantsLayer = true
            for (i, l) in [a, b].enumerated() {
                l.type = .radial; l.startPoint = CGPoint(x: 0.5, y: 0.5); l.endPoint = CGPoint(x: 1, y: 1); layer?.addSublayer(l)
                guard !Move.calm else { continue }
                let m = CABasicAnimation(keyPath: "transform.translation.x"); m.fromValue = i == 0 ? -60 : 80; m.toValue = i == 0 ? 120 : -110
                m.duration = i == 0 ? 7 : 9.5; m.autoreverses = true; m.repeatCount = .infinity; m.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); l.add(m, forKey: "drift")
            }
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layout() {
            super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true)
            let w = bounds.width, h = max(200, bounds.height)
            a.frame = CGRect(x: -w * 0.15, y: -h * 0.72, width: w * 0.8, height: h * 1.15); b.frame = CGRect(x: w * 0.38, y: -h * 0.78, width: w * 0.8, height: h * 1.15); CATransaction.commit()
        }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> V { V(frame: .zero) }
    func updateNSView(_ v: V, context: Context) {
        for (l, c) in zip([v.a, v.b], [colors.first ?? .gray, colors.last ?? .gray]) {
            let n = NSColor(c); l.colors = [n.withAlphaComponent(on ? 0.85 : 0).cgColor, n.withAlphaComponent(on ? 0.3 : 0).cgColor, n.withAlphaComponent(0).cgColor]; l.locations = [0, 0.45, 1]
        }
    }
}

/// A short burst of confetti from the lower edge.
struct Sparks: NSViewRepresentable {
    var burst: Int
    final class V: NSView {
        var last = 0
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        func fire() {
            guard let layer else { return }
            let e = CAEmitterLayer(); e.emitterPosition = CGPoint(x: bounds.midX, y: 2); e.emitterSize = CGSize(width: bounds.width * 0.7, height: 1); e.emitterShape = .line; e.beginTime = CACurrentMediaTime()
            let dot = NSImage(size: NSSize(width: 8, height: 5), flipped: false) { r in NSColor.white.setFill(); NSBezierPath(roundedRect: r, xRadius: 1.6, yRadius: 1.6).fill(); return true }
            let cg = dot.cgImage(forProposedRect: nil, context: nil, hints: nil)
            e.emitterCells = (Account.all.map(\.ns) + [hexNS(0x4ADE94), hexNS(0xFFD35A), hexNS(0x3D9BFF)]).map { c in
                let q = CAEmitterCell(); q.contents = cg; q.color = c.cgColor; q.birthRate = 34; q.lifetime = 1.3; q.lifetimeRange = 0.4; q.velocity = 130; q.velocityRange = 90
                q.emissionLongitude = -.pi / 2; q.emissionRange = .pi * 0.85; q.yAcceleration = -240; q.spin = 5; q.spinRange = 8; q.scale = 0.6; q.scaleRange = 0.4; q.alphaSpeed = -0.8; return q
            }
            layer.masksToBounds = false; layer.addSublayer(e)
            after(0.16) { e.birthRate = 0 }; after(2) { e.removeFromSuperlayer() }
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.wantsLayer = true; v.last = burst; return v }
    func updateNSView(_ v: V, context: Context) { if v.last != burst { v.last = burst; DispatchQueue.main.async { v.fire() } } }
}

/// The closed notch: one small line of light. Grey at rest; it glides in the account's colour while Claude works,
/// pulses amber when a chat needs you, turns green when one is done, and red when a limit is nearly used.
struct Handle: View {
    @ObservedObject private var chats = ChatStore.shared
    @ObservedObject private var usage = UsageStore.shared
    @ObservedObject private var model = NotchModel.shared
    var body: some View {
        let who = Account.all.filter { a in chats.working.contains { $0.account == a.name } }.map(\.ns)
        let base = !chats.needing.isEmpty ? hexNS(0xFFB340) : !chats.finished.isEmpty ? hexNS(0x4ADE94) : usage.worst >= 85 ? hexNS(0xFF5A52) : usage.worst >= 60 ? hexNS(0xFF9F0A) : NSColor(white: 0.62, alpha: 0.9)
        HandleLine(base: base, runners: who.map { $0.lifted(0.25) }, pulse: !chats.needing.isEmpty)
            .frame(width: 60, height: 12)
            .offset(x: model.hasNotch ? model.notchWidth / 2 + 22 : 0, y: model.hasNotch ? model.barHeight / 2 - 4 : 0)
            .allowsHitTesting(false)
    }
}
struct HandleLine: NSViewRepresentable {
    var base: NSColor, runners: [NSColor], pulse: Bool
    final class V: NSView {
        let line = CALayer(), clip = CALayer(); var key = ""
        override init(frame f: NSRect) { super.init(frame: f); wantsLayer = true; line.cornerRadius = 2; clip.cornerRadius = 2; clip.masksToBounds = true; layer?.addSublayer(line); layer?.addSublayer(clip)
            line.shadowColor = .black; line.shadowOpacity = 0.35; line.shadowRadius = 1.5; line.shadowOffset = .zero }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        func set(_ base: NSColor, _ run: [NSColor], _ pulse: Bool) {
            let k = "\(base)\(run)\(pulse)\(bounds.width)"; guard k != key, bounds.width > 0 else { return }; key = k
            let w: CGFloat = run.isEmpty ? 28 : 46, f = CGRect(x: bounds.midX - w / 2, y: bounds.maxY - 6, width: w, height: 4)
            CATransaction.begin(); CATransaction.setAnimationDuration(0.35); line.frame = f; clip.frame = f
            line.backgroundColor = (run.isEmpty ? base : base.withAlphaComponent(0.35)).cgColor; CATransaction.commit()
            clip.sublayers?.forEach { $0.removeFromSuperlayer() }; line.removeAnimation(forKey: "pulse")
            if pulse, !Move.calm { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 1; a.toValue = 0.25; a.duration = 0.7; a.autoreverses = true; a.repeatCount = .infinity; line.add(a, forKey: "pulse") }
            for (i, c) in run.enumerated() {
                let g = CAGradientLayer(); g.startPoint = CGPoint(x: 0, y: 0.5); g.endPoint = CGPoint(x: 1, y: 0.5); g.colors = [c.withAlphaComponent(0).cgColor, c.cgColor, c.withAlphaComponent(0).cgColor]
                g.frame = CGRect(x: 0, y: 0, width: 24, height: 4); clip.addSublayer(g)
                if Move.calm { g.frame.origin.x = 11 } else {
                    let a = CABasicAnimation(keyPath: "position.x"); a.fromValue = 2; a.toValue = w - 2; a.duration = 1.25; a.autoreverses = true; a.repeatCount = .infinity
                    a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); a.timeOffset = Double(i) * 1.25; g.add(a, forKey: "run")
                }
            }
        }
        var pending: (NSColor, [NSColor], Bool)?
        override func layout() { super.layout(); if let p = pending { set(p.0, p.1, p.2) } }
    }
    func makeNSView(context: Context) -> V { V(frame: .zero) }
    func updateNSView(_ v: V, context: Context) { v.pending = (base, runners, pulse); v.set(base, runners, pulse) }
}

// MARK: the small live view

/// Five bars that move with the music. Animated by the graphics system, not by the app.
struct Wave: NSViewRepresentable {
    var color: NSColor, playing = true, bars = 5, height: CGFloat = 16
    final class V: NSView {
        var set: (NSColor, Bool, Int) = (.white, false, 0)
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        func build(_ c: NSColor, _ on: Bool, _ n: Int) {
            guard c != set.0 || on != set.1 || n != set.2 || layer?.sublayers?.count != n else { return }; set = (c, on, n)
            layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
            let gap = bounds.width / CGFloat(max(1, n)), w = min(3.2, gap * 0.62)
            for i in 0..<n {
                let l = CALayer(); l.backgroundColor = c.cgColor; l.cornerRadius = w / 2; l.bounds = CGRect(x: 0, y: 0, width: w, height: bounds.height); l.position = CGPoint(x: gap * (CGFloat(i) + 0.5), y: bounds.midY)
                l.transform = CATransform3DMakeScale(1, 0.2, 1); layer?.addSublayer(l)
                guard on, !Move.calm else { continue }
                let a = CAKeyframeAnimation(keyPath: "transform.scale.y"); a.values = (0..<7).map { k in k == 6 ? 0.3 : 0.25 + 0.75 * abs(sin(Double(i * 7 + k * 5) * 1.3)) }; a.values![0] = 0.3
                a.duration = 1.15 + Double((i * 3) % 5) * 0.13; a.repeatCount = .infinity; a.calculationMode = .cubic; l.add(a, forKey: "w")
            }
        }
        var pending: (NSColor, Bool, Int)?
        override func layout() { super.layout(); set.2 = 0; if let p = pending { build(p.0, p.1, p.2) } }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.wantsLayer = true; return v }
    func updateNSView(_ v: V, context: Context) { v.pending = (color, playing, bars); if v.bounds.width > 0 { v.build(color, playing, bars) } }
}

struct PeekView: View {
    let peek: Peek
    @ObservedObject private var model = NotchModel.shared
    @ObservedObject private var media = MediaStore.shared
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var live = Live.shared
    @Local private var hover = false

    static func width(_ p: Peek) -> CGFloat {
        func w(_ s: String, _ f: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }
        let who = Account.all.count > 1 ? p.chat.map { w($0.account, .systemFont(ofSize: 12, weight: .semibold)) + 8 } ?? 0 : 0
        let t = max(w(p.title, .systemFont(ofSize: 13.5, weight: .semibold)) + who, w(p.sub, .systemFont(ofSize: 12)))
        return min(520, max(260, t + 94 + (p.value.isEmpty ? 0 : w(p.value, .systemFont(ofSize: 13, weight: .semibold)) + 14) + (p.wave ? 40 : 0) + (Prefs.shared.buddy ? 60 : 0)))
    }
    var body: some View {
        Group {
            if peek.id == "helper" { HelperPeek() } else if peek.tall { banner } else { slim }
        }
        .contentShape(Rectangle())
        .onTapGesture { if peek.id != "helper" { tap() } }
        .onHover { h in withAnimation(Move.tab) { hover = h } }
    }
    private func tap() { Live.shared.openPeek(peek) }
    private var slim: some View {
        HStack(spacing: 0) {
            icon(18).frame(width: 34, height: 22)
            Spacer(minLength: 0)
            if !model.hasNotch, prefs.buddy {
                Sway(live.mood == .groove) { Buddy(mood: live.mood, size: 0.74) }.frame(width: 40, height: 22)
            }
            Spacer(minLength: 0)
            trailing.frame(minWidth: 34, alignment: .center)
        }
        .padding(.horizontal, 12)
    }
    private var banner: some View {
        HStack(spacing: 12) {
            icon(34).frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(peek.title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    if let c = peek.chat, Account.all.count > 1 { Text(c.account).font(.system(size: 12, weight: .semibold)).foregroundStyle(Account.named(c.account).light).fixedSize() }     // whose chat it is
                }
                if !peek.sub.isEmpty { Text(peek.sub).font(.system(size: 12)).foregroundStyle(.white.opacity(0.68)).lineLimit(1) }
            }
            Spacer(minLength: 4)
            if hover { Button { Live.shared.away() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white.opacity(0.9)).frame(width: 24, height: 24).background(.white.opacity(0.18), in: Circle()) }.buttonStyle(Press()).transition(.scale.combined(with: .opacity)).accessibilityLabel("Dismiss") } else { trailing }
            if prefs.buddy { Sway(live.mood == .groove) { Buddy(mood: live.mood, size: 0.86) }.frame(width: 44, height: 26) }
        }
        .padding(.horizontal, 16).padding(.top, model.hasNotch ? model.barHeight - 6 : 0)
    }
    @ViewBuilder private var trailing: some View {
        if peek.clock { Countdown(size: 13, color: peek.tint) }
        else if peek.wave { Wave(color: media.tint.lifted(0.3), playing: media.now.playing).frame(width: 22, height: 15) }
        else if !peek.value.isEmpty { Text(peek.value).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(peek.tint).contentTransition(.numericText()) }
    }
    @ViewBuilder private func icon(_ s: CGFloat) -> some View {
        switch peek.icon {
        case .none: Color.clear
        case .symbol(let n):
            if peek.tall { Image(systemName: n).font(.system(size: 17, weight: .semibold)).foregroundStyle(peek.tint).frame(width: s + 2, height: s + 2).background(peek.tint.opacity(0.18), in: Circle()).symbolEffect(.bounce, value: peek.id) }
            else { Image(systemName: n).font(.system(size: 13, weight: .semibold)).foregroundStyle(peek.tint).contentTransition(.symbolEffect(.replace)) }
        case .app(let id): if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: s, height: s) }
        case .file(let p): if p.isEmpty { Image(systemName: "bell.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: s, height: s).background(.white.opacity(0.16), in: Circle()) } else { Image(nsImage: Icons.of(p)).resizable().frame(width: s, height: s) }
        case .art: Art(size: s, corner: s * 0.26)
        case .swatch(let h): Circle().fill(Color(hex: Int(h.dropFirst(), radix: 16) ?? 0)).overlay(Circle().stroke(.white.opacity(0.4), lineWidth: 1)).frame(width: s, height: s)
        case .battery(let l): BatteryDrop(level: Double(l) / 100, color: l <= 20 && !Battery.shared.charging ? .hot : .good).frame(width: s, height: s)
        case .ring: TimerRing(size: s, value: peek.progress, color: peek.tint)
        }
    }
}

/// Ring that empties with the focus timer, or fills with a job's progress.
struct TimerRing: View {
    let size: CGFloat, value: Double?, color: Color
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let v = value ?? FocusStore.shared.share
            ZStack { Circle().stroke(color.opacity(0.25), lineWidth: 3); Circle().trim(from: 0, to: max(0.001, v)).stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.linear(duration: 1), value: v) }
        }.frame(width: size - 3, height: size - 3)
    }
}
struct Countdown: View {
    var size: CGFloat, color: Color = .primary
    @ObservedObject private var focus = FocusStore.shared
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let s = Int(focus.left.rounded(.up))
            Text(clock(s)).font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(color).contentTransition(.numericText(countsDown: true)).animation(Move.soft, value: s)
        }
    }
}
/// Battery level as liquid in a round glass, sloshing as it settles.
struct BatteryDrop: View {
    let level: Double, color: Color
    @Local private var wave = 0.0
    @Local private var shown = 0.0
    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.16))
            Liquid(level: shown, phase: wave).fill(color.gradient).clipShape(Circle())
            Image(systemName: Battery.shared.charging ? "bolt.fill" : "battery.50percent").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
        }
        .onAppear { withAnimation(.spring(response: 0.9, dampingFraction: 0.6)) { shown = level }; if !Move.calm { withAnimation(.linear(duration: 3)) { wave = 12 } } }
    }
}
struct Liquid: Shape {
    var level: Double, phase: Double
    var animatableData: AnimatablePair<Double, Double> { get { .init(level, phase) } set { level = newValue.first; phase = newValue.second } }
    func path(in r: CGRect) -> Path {
        var p = Path(); let y = r.maxY - r.height * level, a = r.height * 0.05
        p.move(to: CGPoint(x: r.minX, y: y))
        for i in 0...16 { let x = Double(i) / 16; p.addLine(to: CGPoint(x: r.minX + r.width * x, y: y + a * sin(x * 7 + phase))) }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath(); return p
    }
}

/// Album art, or a music note when there is none. In a corner it shows which app is playing.
struct Art: View {
    let size: CGFloat, corner: CGFloat
    @ObservedObject private var media = MediaStore.shared
    var body: some View {
        ZStack {
            if let a = media.art { Image(nsImage: a).resizable().aspectRatio(contentMode: .fill).frame(width: size, height: size).transition(.opacity) }
            else if let i = media.icon, media.has { Image(nsImage: i).resizable().frame(width: size, height: size) }
            else { Color.primary.opacity(0.1); Image(systemName: "music.note").font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(.primary.opacity(0.45)) }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}
