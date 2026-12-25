// Break: while you rest, black pours out of the notch and covers every screen: true black, so OLED pixels switch off.
// A ring of light breathes with you and slowly empties as the time runs out. When it ends, the black flows back up.
// It is a nudge, not a lock: Skip and Esc always end it, it lifts by itself, and it stays away during calls.
import AppKit
import SwiftUI
import CoreAudio

/// Shared by the covers on all screens.
final class BreakStage: ObservableObject {
    @Published var closed = false        // the black has covered the screen
    @Published var lit = false           // the light and the words are in
}

final class BreakCover {
    static let shared = BreakCover()
    private var panels: [NSPanel] = [], keys: Any?, stage = BreakStage()
    var showing: Bool { !panels.isEmpty }
    static let pour = 1.05, lift = 0.8

    /// Follows the timer: up when a break runs, down when it ends, pauses or is skipped.
    func update() {
        let f = FocusStore.shared
        f.resting && f.running && Prefs.shared.breakCover && !f.uncovered ? show() : hide()
    }
    private final class Panel: NSPanel { override var canBecomeKey: Bool { true } }
    private func show() {
        guard panels.isEmpty else { return }
        NotchModel.shared.close(); let st = BreakStage(); stage = st
        for (i, s) in NSScreen.screens.enumerated() {
            let p = Panel(contentRect: s.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false; p.level = .screenSaver; p.animationBehavior = .none
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]; p.appearance = NSAppearance(named: .darkAqua)
            p.contentView = NSHostingView(rootView: BreakView(main: i == 0, stage: st)); p.setFrame(s.frame, display: true); p.orderFrontRegardless(); if i == 0 { p.makeKey() }; panels.append(p)
        }
        DispatchQueue.main.async { withAnimation(Move.calm ? .easeOut(duration: 0.3) : .timingCurve(0.72, 0, 0.18, 1, duration: BreakCover.pour)) { st.closed = true } }
        after(Move.calm ? 0.3 : BreakCover.pour * 0.72) { withAnimation(.easeOut(duration: 1)) { st.lit = true }; NSCursor.setHiddenUntilMouseMoves(true) }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in guard self?.showing == true else { return e }; if e.keyCode == 53 { FocusStore.shared.skip() }; return nil }
    }
    private func hide() {
        guard !panels.isEmpty else { return }
        let old = panels, st = stage; panels = []; if let k = keys { NSEvent.removeMonitor(k); keys = nil }
        old.forEach { $0.ignoresMouseEvents = true }
        withAnimation(.easeIn(duration: 0.28)) { st.lit = false }
        after(0.2) { withAnimation(Move.calm ? .easeOut(duration: 0.3) : .timingCurve(0.6, 0, 0.25, 1, duration: BreakCover.lift)) { st.closed = false } }
        after(0.25 + BreakCover.lift) { old.forEach { $0.orderOut(nil); $0.contentView = nil } }
    }

    /// True while any app is using the microphone, which almost always means a call or a recording.
    static var onCall: Bool {
        var id = AudioDeviceID(0), n = UInt32(4), a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &id) == noErr, id != 0 else { return false }
        var on = UInt32(0); n = 4; a.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        return AudioObjectGetPropertyData(id, &a, 0, nil, &n, &on) == noErr && on != 0
    }
}

struct BreakView: View {
    let main: Bool
    @ObservedObject var stage: BreakStage
    @ObservedObject private var f = FocusStore.shared
    @Local private var hover = false
    private static let tips = ["Look at something far away", "Roll your shoulders", "Stand up and stretch", "Drink some water", "Unclench your jaw", "Close your eyes for a moment"]
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, r = hypot(w / 2, h) * 1.04
            ZStack {
                if Move.calm { Color.black.opacity(stage.closed ? 1 : 0) }
                else {
                    // the black grows out of the notch as one round drop, with a soft light on its edge
                    Circle().fill(.black).overlay(Circle().strokeBorder(LinearGradient(colors: [Color(hex: 0x4ADE94), Color(hex: 0x7B85FF)], startPoint: .leading, endPoint: .trailing), lineWidth: 5).blur(radius: 7).opacity(stage.lit ? 0 : 0.9))
                        .frame(width: r * 2, height: r * 2).scaleEffect(stage.closed ? 1 : 0.0008).position(x: w / 2, y: 0)
                }
                if stage.closed { Stars().opacity(stage.lit ? 1 : 0) }
                if main, stage.closed { center.opacity(stage.lit ? 1 : 0).scaleEffect(stage.lit ? 1 : 0.86).blur(radius: stage.lit ? 0 : 14).position(x: w / 2, y: h / 2) }
            }
        }.ignoresSafeArea()
    }
    private var center: some View {
        VStack(spacing: 0) {
            ZStack {
                Halo(share: f.share, left: f.left).frame(width: 440, height: 440)
                TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 5)) { t in
                    let inhale = Int(t.date.timeIntervalSinceReferenceDate / 5) % 2 == 0
                    VStack(spacing: 14) {
                        Buddy(mood: inhale ? .happy : .sleepy, size: 2).frame(height: 40)
                        Countdown(size: 58, color: .white)
                        ZStack { Text(inhale ? "Breathe in" : "Breathe out").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white.opacity(0.75)).id(inhale).transition(.modifier(active: Haze(amount: 1, y: inhale ? 10 : -10), identity: Haze(amount: 0, y: 0))) }
                            .animation(.easeInOut(duration: 1.1), value: inhale).frame(height: 24)
                    }
                }
            }
            TimelineView(.periodic(from: .now, by: 15)) { t in
                let n = Int(t.date.timeIntervalSinceReferenceDate / 15) % BreakView.tips.count
                ZStack { Text(BreakView.tips[n]).font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.6)).id(n).transition(.modifier(active: Haze(amount: 1, y: 8), identity: Haze(amount: 0, y: 0))) }.animation(.easeInOut(duration: 1.2), value: n)
            }.frame(height: 26).padding(.top, 10)
            Button { f.skip() } label: { Text("Skip").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(hover ? 1 : 0.7)).padding(.horizontal, 26).frame(height: 40).background(.white.opacity(hover ? 0.18 : 0.08), in: Capsule()) }
                .buttonStyle(Press()).onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }.padding(.top, 34)
            Text("or press Esc").font(.system(size: 12)).foregroundStyle(.white.opacity(0.45)).padding(.top, 10)
        }.foregroundStyle(.white)
    }
}

/// The light in the middle: a glow that swells with each breath, a ring of dots that a wave runs through,
/// and an arc that empties with the time left. All of it is moved by the graphics system.
struct Halo: NSViewRepresentable {
    var share: Double, left: TimeInterval
    final class V: NSView {
        var share = 1.0, left = 60.0
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout(); guard let root = layer, root.sublayers == nil, bounds.width > 0 else { return }; root.masksToBounds = false
            let c = CGPoint(x: bounds.midX, y: bounds.midY), R = bounds.width * 0.4, slow = CAMediaTimingFunction(name: .easeInEaseOut), phase = Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10)
            /// Five seconds one way, five back, in step with the words.
            func breathe(_ l: CALayer, _ key: String, _ a: Double, _ b: Double) { guard !Move.calm else { return }; let m = CABasicAnimation(keyPath: key); m.fromValue = a; m.toValue = b; m.duration = 5; m.autoreverses = true; m.repeatCount = .infinity; m.timingFunction = slow; m.timeOffset = phase; l.add(m, forKey: key) }
            let hues = [hexNS(0x2FD08A), hexNS(0x2AB7C9), hexNS(0x6C7BFF), hexNS(0x2AB7C9), hexNS(0x2FD08A)]
            for (i, k) in [1.5, 1.02].enumerated() {
                let g = CAGradientLayer(), d = R * 2 * k; g.type = .radial; g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1); g.bounds = CGRect(x: 0, y: 0, width: d, height: d); g.position = c
                func shades(_ n: NSColor) -> [CGColor] { [n.withAlphaComponent(i == 0 ? 0.34 : 0.5).cgColor, n.withAlphaComponent(i == 0 ? 0.13 : 0.2).cgColor, n.withAlphaComponent(0).cgColor] }
                g.colors = shades(hues[0]); g.locations = [0, 0.5, 1]; root.addSublayer(g); breathe(g, "transform.scale", 0.66, i == 0 ? 1.16 : 1.02)
                if !Move.calm { let a = CAKeyframeAnimation(keyPath: "colors"); a.values = hues.map(shades); a.duration = 60; a.repeatCount = .infinity; g.add(a, forKey: "hue") }
            }
            let n = 72, dots = CAReplicatorLayer(); dots.frame = bounds; dots.instanceCount = n; dots.instanceTransform = CATransform3DMakeRotation(2 * .pi / CGFloat(n), 0, 0, 1); dots.instanceDelay = 10.0 / Double(n) * 3
            let dot = CALayer(); dot.bounds = CGRect(x: 0, y: 0, width: 4.5, height: 4.5); dot.cornerRadius = 2.25; dot.position = CGPoint(x: c.x, y: c.y + R * 0.9); dot.backgroundColor = NSColor(white: 1, alpha: 0.85).cgColor; dots.addSublayer(dot); root.addSublayer(dots)
            breathe(dots, "transform.scale", 0.9, 1.1); breathe(dot, "transform.translation.y", -5, 11); breathe(dot, "opacity", 0.22, 1)
            let ring = CGPath(ellipseIn: CGRect(x: c.x - R * 1.24, y: c.y - R * 1.24, width: R * 2.48, height: R * 2.48), transform: nil)
            for (i, col) in [NSColor(white: 1, alpha: 0.09), NSColor(white: 1, alpha: 0.9)].enumerated() {
                let l = CAShapeLayer(); l.frame = bounds; l.path = ring; l.fillColor = nil; l.strokeColor = col.cgColor; l.lineWidth = 2.5; l.lineCap = .round; l.transform = CATransform3DMakeRotation(.pi / 2, 0, 0, 1); root.addSublayer(l)
                if i == 1 { l.strokeEnd = 0; let a = CABasicAnimation(keyPath: "strokeEnd"); a.fromValue = share; a.toValue = 0; a.duration = max(1, left); l.add(a, forKey: "time") }
            }
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.wantsLayer = true; v.share = share; v.left = left; return v }
    func updateNSView(_ v: V, context: Context) {}
}
/// A few faint stars that drift by and fade. Moving light is also kinder to an OLED screen than a still picture.
struct Stars: NSViewRepresentable {
    final class V: NSView {
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout(); guard let layer, layer.sublayers == nil, bounds.width > 0, !Move.calm else { return }
            let e = CAEmitterLayer(); e.frame = bounds; e.emitterPosition = CGPoint(x: bounds.midX, y: bounds.midY); e.emitterSize = bounds.size; e.emitterShape = .rectangle; e.emitterMode = .surface; e.beginTime = CACurrentMediaTime() - 12
            let img = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in NSGradient(colors: [.white, NSColor(white: 1, alpha: 0)])!.draw(in: NSBezierPath(ovalIn: r), relativeCenterPosition: .zero); return true }.cgImage(forProposedRect: nil, context: nil, hints: nil)
            e.emitterCells = [(NSColor(white: 1, alpha: 0.0), 0.28), (hexNS(0x9AA4FF, 0), 0.42)].map { col, size in
                let c = CAEmitterCell(); c.contents = img; c.color = col.cgColor; c.birthRate = 5; c.lifetime = 13; c.lifetimeRange = 5; c.velocity = 7; c.velocityRange = 6; c.emissionRange = .pi * 2; c.scale = size; c.scaleRange = size * 0.7; c.alphaSpeed = 0.09; c.alphaRange = 0.1; return c
            }
            layer.addSublayer(e)
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.wantsLayer = true; return v }
    func updateNSView(_ v: V, context: Context) {}
}
