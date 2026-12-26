// Kit: the building blocks every page uses.
import AppKit
import SwiftUI

/// For anything you type in: a click gives the notch the keyboard, without taking you out of the app you are in.
struct TakesKeys: ViewModifier {
    func body(content: Content) -> some View { content.simultaneousGesture(TapGesture().onEnded { NotchModel.shared.host?.key() }) }
}
extension View { func takesKeys() -> some View { modifier(TakesKeys()) } }

/// Springy press on every button.
struct Press: ButtonStyle {
    var scale: CGFloat = 0.93
    func makeBody(configuration c: Configuration) -> some View {
        c.label.contentShape(Rectangle()).scaleEffect(c.isPressed ? scale : 1).brightness(c.isPressed ? 0.05 : 0).animation(c.isPressed ? .easeOut(duration: 0.08) : Move.pop, value: c.isPressed)
    }
}
struct CardStyle: ViewModifier {
    var radius: CGFloat = 20, hover = false, tint: Color? = nil
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var prefs = Prefs.shared
    func body(content: Content) -> some View {
        let s = RoundedRectangle(cornerRadius: radius, style: .continuous), glass = prefs.look.glassy
        content.background {
            if glass { s.fill(scheme == .dark ? .white.opacity(hover ? 0.16 : 0.1) : .white.opacity(hover ? 0.7 : 0.45)) } else { s.fill(scheme == .dark ? Color.white.opacity(hover ? 0.115 : 0.075) : Color.white.opacity(hover ? 1 : 0.82)) }
            if let tint { s.fill(tint.opacity(glass ? 0.2 : 0.14)) }
        }
        .overlay {
            if glass { s.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(scheme == .dark ? 0.34 : 0.95), location: 0), .init(color: .white.opacity(scheme == .dark ? 0.05 : 0.2), location: 0.45), .init(color: .white.opacity(scheme == .dark ? 0.16 : 0.6), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8); if scheme == .light { s.strokeBorder(.black.opacity(0.08), lineWidth: 0.7) } }
            else { s.strokeBorder(LinearGradient(colors: [.primary.opacity(scheme == .dark ? 0.13 : 0.05), .primary.opacity(scheme == .dark ? 0.04 : 0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8) }
        }
        .clipShape(s)
    }
}
extension View {
    func card(_ r: CGFloat = 20, hover: Bool = false, tint: Color? = nil) -> some View { modifier(CardStyle(radius: r, hover: hover, tint: tint)) }
    /// Slides and fades a piece in a moment after the page appears.
    func arrive(_ i: Int) -> some View { modifier(Arrive(i: i)) }
    func quiet(_ size: CGFloat = 12, _ w: Font.Weight = .medium) -> some View { font(.system(size: size, weight: w)).modifier(Quiet()) }
}
/// Second-line text. A little stronger on glass, where anything can be behind it.
struct Quiet: ViewModifier {
    @ObservedObject private var prefs = Prefs.shared
    func body(content: Content) -> some View { content.foregroundStyle(.primary.opacity(prefs.look.glassy ? 0.78 : 0.62)) }
}
struct Arrive: ViewModifier {
    let i: Int
    @Local private var here = false
    @Environment(\.shown) private var shown
    func body(content: Content) -> some View {
        let still = here || Move.calm
        return content.opacity(here ? 1 : 0).offset(y: still ? 0 : 12).scaleEffect(still ? 1 : 0.97, anchor: .top)
            .onChange(of: shown, initial: true) { _, up in guard up else { return }; withAnimation(Move.calm ? .easeOut(duration: 0.1) : .spring(response: 0.42, dampingFraction: 0.78).delay(0.03 + Double(i) * 0.035)) { here = true } }
    }
}
/// A number that counts up to its value.
struct Counting: View, Animatable {
    var value: Double, suffix = "%"
    var animatableData: Double { get { value } set { value = newValue } }
    var body: some View { Text("\(Int(value.rounded()))\(suffix)").monospacedDigit() }
}
struct Tag: View {
    let text: String, color: Color, icon: String?
    init(_ t: String, _ c: Color, icon: String? = nil) { text = t; color = c; self.icon = icon }
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 4) { if let icon { Image(systemName: icon).font(.system(size: 9, weight: .bold)) }; Text(text).font(.system(size: 11, weight: .semibold)) }
            .foregroundStyle(scheme == .dark ? color : color.mix(with: .black, by: 0.35)).padding(.horizontal, 8).padding(.vertical, 3).background(color.opacity(0.18), in: Capsule())
    }
}
struct Chip: View {
    let title: String, icon: String?, on: Bool, tint: Color, label: String?, act: () -> Void
    init(_ t: String, icon: String? = nil, on: Bool = false, tint: Color = Color(hex: 0x3D7BFF), label: String? = nil, act: @escaping () -> Void) { title = t; self.icon = icon; self.on = on; self.tint = tint; self.label = label; self.act = act }
    @Local private var hover = false
    var body: some View {
        Button(action: act) {
            HStack(spacing: 5) { if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }; if !title.isEmpty { Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize() } }
                .foregroundStyle(on ? .white : .primary.opacity(0.88)).padding(.horizontal, 11).frame(height: 28)
                .background(on ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.primary.opacity(hover ? 0.17 : 0.1)), in: Capsule())
        }.buttonStyle(Press()).accessibilityLabel(label ?? (title.isEmpty ? "Close" : title)).onHover { hover = $0 }.animation(.easeOut(duration: 0.15), value: hover)
    }
}
/// Segments with a highlight that slides between them.
struct Segments<T: Hashable>: View {
    let items: [(T, String)]; @Binding var pick: T; var tint: (T) -> Color = { _ in Color(hex: 0x3D7BFF) }
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.0) { v, t in
                Button { haptic(); withAnimation(Move.tab) { pick = v } } label: {
                    Text(t).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize().foregroundStyle(pick == v ? .white : .primary.opacity(0.7)).padding(.horizontal, 12).frame(height: 26)
                        .background { if pick == v { Capsule().fill(tint(v).gradient).matchedGeometryEffect(id: "seg", in: ns) } }
                }.buttonStyle(Press(scale: 0.96)).accessibilityAddTraits(pick == v ? .isSelected : [])
            }
        }.padding(3).background(.primary.opacity(0.08), in: Capsule())
    }
}
/// Limit bar: fills with a glow, and a small mark shows where even use would be by now.
struct FuelBar: View {
    let value: Double, pace: Double?, color: Color, light: Color, height: CGFloat
    @Environment(\.shown) private var up
    @Local private var shown = 0.0
    @Local private var shine = false
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, v = min(1, max(0, shown / 100))
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.13))
                Capsule().fill(LinearGradient(colors: [color, light], startPoint: .leading, endPoint: .trailing)).frame(width: value <= 0 ? 0 : max(height, w * v)).shadow(color: color.opacity(0.7), radius: 5)
                    .overlay(alignment: .leading) {
                        LinearGradient(colors: [.white.opacity(0), .white.opacity(0.55), .white.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(width: 46).offset(x: shine ? w * v + 10 : -56)
                    }.clipShape(Capsule())
                if let pace { Capsule().fill(.primary.opacity(0.55)).frame(width: 2, height: height + 5).offset(x: w * min(0.995, pace) - 1) }
            }.frame(height: height).frame(maxHeight: .infinity)
        }
        .frame(height: height + 5)
        .onChange(of: up, initial: true) { _, u in guard u else { return }; withAnimation(Move.calm ? nil : .spring(response: 0.9, dampingFraction: 0.86).delay(0.1)) { shown = value }; if !Move.calm { withAnimation(.easeInOut(duration: 1).delay(0.85)) { shine = true } } }
        .onChange(of: value) { _, v in if up { withAnimation(Move.soft) { shown = v } } }
    }
}
/// Thick slider with its icon inside. Drag anywhere on it, or scroll over it. It stretches a little when pulled past the end.
struct FatSlider: View {
    let icon: String, value: Double, tint: Color, label: String, set: (Double) -> Void, tap: () -> Void
    @Local private var hover = false
    @Local private var drag = false
    @Local private var over: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Rectangle().fill(.primary.opacity((hover ? 0.15 : 0.11) + (scheme == .dark ? 0 : 0.07)))
                Rectangle().fill(scheme == .dark ? tint.gradient : tint.mix(with: .white, by: 0.45).gradient).frame(width: max(36, w * value)).shadow(color: .black.opacity(scheme == .dark ? 0 : 0.18), radius: 3)
                // The label is drawn twice, light and dark, so it stays readable where the fill passes under it.
                words(.primary.opacity(0.62)); words(.black.opacity(scheme == .dark ? 0.62 : 0)).mask(alignment: .leading) { Rectangle().frame(width: max(36, w * value)) }
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(.black.opacity(0.75)).frame(width: 36, height: 36).contentTransition(.symbolEffect(.replace)).contentShape(Rectangle()).onTapGesture(perform: tap)
            }
            .clipShape(Capsule()).contentShape(Capsule())
            .scaleEffect(x: 1 + abs(over) / w * 0.5, y: 1 - abs(over) / w * 0.9, anchor: over > 0 ? .leading : .trailing)
            .gesture(DragGesture(minimumDistance: 0).onChanged { e in
                if !drag { drag = true; NotchModel.shared.menuOpen = true }
                let x = e.location.x / w; withAnimation(.interactiveSpring(response: 0.18)) { set(max(0, min(1, x))); over = x > 1 ? min(26, (x - 1) * 60) : x < 0 ? max(-26, x * 60) : 0 }
            }.onEnded { _ in drag = false; NotchModel.shared.menuOpen = false; withAnimation(Move.pop) { over = 0 } })
        }.frame(height: 36).onHover { hover = $0 }.accessibilityElement().accessibilityLabel(label).accessibilityValue("\(Int(value * 100))%").accessibilityAdjustableAction { d in set(max(0, min(1, value + (d == .increment ? 0.05 : -0.05)))) }
    }
    private func words(_ c: Color) -> some View {
        Text(drag ? "\(Int((value * 100).rounded()))%" : label).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().lineLimit(1).foregroundStyle(c).padding(.trailing, 13).padding(.leading, 40).frame(maxWidth: .infinity, alignment: .trailing)
    }
}
struct RoundButton: View {
    let icon: String, on: Bool, tint: Color, size: CGFloat, label: String?; var says: String? = nil; let act: () -> Void
    @Local private var hover = false
    var body: some View {
        VStack(spacing: 5) {
            Button(action: act) {
                Image(systemName: icon).font(.system(size: size * 0.36, weight: .semibold)).foregroundStyle(on ? .white : .primary.opacity(0.88)).contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: on)
                    .frame(width: size, height: size).background { Circle().fill(on ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.primary.opacity(hover ? 0.18 : 0.1))) }.shadow(color: on ? tint.opacity(0.45) : .clear, radius: 8)
            }.buttonStyle(Press(scale: 0.88)).scaleEffect(hover ? 1.06 : 1)
            if let label { Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(.primary.opacity(hover ? 0.95 : 0.62)).lineLimit(1).fixedSize() }
        }.onHover { hover = $0 }.animation(Move.pop, value: hover).accessibilityLabel(says ?? label ?? icon)
    }
}
/// Controls with choices, side by side. Rest the pointer on one and it stretches to show its choices inside itself,
/// while its neighbours tuck in to make room. Leave and it closes. There is never a separate menu to dismiss.
struct PillRow: View {
    let items: [Ctl]; var width: CGFloat, height: CGFloat = 46
    @Local private var open: Ctl? = nil
    @Local private var over: Ctl? = nil
    private let gap: CGFloat = 8
    var body: some View {
        let n = CGFloat(items.count), free = width - gap * (n - 1), big = min(free - height * (n - 1), 322)
        HStack(spacing: gap) {
            ForEach(items) { c in
                let w = open == nil ? free / n : open == c ? big : (free - big) / (n - 1)
                ControlPill(c: c, height: height, open: open == c, slim: w < 100).frame(width: w)
                    .onHover { h in
                        if h {
                            over = c; let has = !ControlStore.shared.choices(c).isEmpty
                            after(open == nil ? 0.16 : 0.05) { if over == c, open != c { withAnimation(Move.tab) { open = has ? c : nil } } }
                        } else if over == c { over = nil; after(0.06) { if over == nil { withAnimation(Move.close) { open = nil } } } }
                    }
            }
        }.frame(width: width, height: height)
    }
}
struct ControlPill: View {
    let c: Ctl, height: CGFloat, open: Bool, slim: Bool
    @ObservedObject private var store = ControlStore.shared
    @Local private var hover = false
    var body: some View {
        let on = store.on[c] ?? false, d = height - 12
        HStack(spacing: 9) {
            Button { store.tap(c) } label: {
                Image(systemName: c.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(on ? .white : .primary.opacity(0.85)).symbolEffect(.bounce, value: on)
                    .frame(width: d, height: d).background(on ? AnyShapeStyle(c.tint.gradient) : AnyShapeStyle(Color.primary.opacity(0.13)), in: Circle()).shadow(color: on ? c.tint.opacity(0.5) : .clear, radius: 7)
            }.buttonStyle(Press(scale: 0.86)).fixedSize()
            if !slim {
                ZStack(alignment: .leading) {
                    if open {
                        HStack(spacing: 4) {
                            ForEach(Array(store.choices(c).enumerated()), id: \.offset) { i, o in
                                Mini(text: o.0, on: store.current(c) == o.0, tint: c.tint, act: o.1).transition(.modifier(active: Haze(amount: 1, x: -10 - CGFloat(i) * 9, y: 0), identity: Haze(amount: 0, y: 0)).animation(Move.pop.delay(Double(i) * 0.025)))
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(c.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text(store.sub[c] ?? (on ? "On" : "Off")).font(.system(size: 11.5)).foregroundStyle(.primary.opacity(0.62)).lineLimit(1).contentTransition(.numericText())
                        }.transition(.opacity.animation(.easeOut(duration: 0.12)))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).transition(.opacity)
            }
        }
        .padding(.horizontal, 6).frame(maxWidth: .infinity, alignment: .leading).frame(height: height).contentShape(Capsule())
        .card(height / 2, hover: hover, tint: on ? c.tint : nil).onTapGesture { if !open { store.tap(c) } }.onHover { hover = $0 }
        .accessibilityElement(children: .contain).accessibilityLabel(c.title)
    }
    private struct Mini: View {
        let text: String, on: Bool, tint: Color, act: () -> Void
        @Local private var hover = false
        var body: some View {
            Button(action: act) {
                Text(text).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize().foregroundStyle(on ? .white : .primary.opacity(hover ? 1 : 0.85)).padding(.horizontal, 9).frame(height: 28)
                    .background(on ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.primary.opacity(hover ? 0.22 : 0.1)), in: Capsule())
            }.buttonStyle(Press()).onHover { hover = $0 }
        }
    }
}
/// What a chat is doing, as one small moving mark.
struct StateMark: View {
    let state: ChatState, color: Color, size: CGFloat
    var body: some View {
        ZStack {
            switch state {
            case .working:
                Spinner(color: NSColor(color))
            case .needs: Image(systemName: "hand.raised.fill").font(.system(size: size * 0.72, weight: .bold)).foregroundStyle(Color.amber).symbolEffect(.pulse)
            case .done: Image(systemName: "checkmark.circle.fill").font(.system(size: size * 0.95, weight: .semibold)).foregroundStyle(Color.good)
            case .idle: Circle().fill(color.opacity(0.85)).frame(width: size * 0.42, height: size * 0.42)
            }
        }.frame(width: size, height: size).transition(.scale(scale: 0.4).combined(with: .opacity))
    }
}
struct Spark: View {
    let values: [Double], color: Color, top: Double?
    var body: some View {
        GeometryReader { g in
            let m = max(top ?? 0, (values.max() ?? 1) * 1.15, 0.0001), n = max(11, values.count - 1), w = g.size.width, h = g.size.height
            let pts = values.enumerated().map { CGPoint(x: w - CGFloat(values.count - 1 - $0) / CGFloat(n) * w, y: h - 1 - CGFloat($1 / m) * (h - 2)) }
            if pts.count > 2 {
                Path { p in p.addLines(pts); p.addLine(to: CGPoint(x: pts.last!.x, y: h)); p.addLine(to: CGPoint(x: pts[0].x, y: h)); p.closeSubpath() }.fill(LinearGradient(colors: [color.opacity(0.4), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { $0.addLines(pts) }.stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
struct Toggle2: View {
    let title: String, note: String, on: Bool, set: (Bool) -> Void
    init(_ t: String, _ n: String = "", _ on: Bool, _ set: @escaping (Bool) -> Void) { title = t; note = n; self.on = on; self.set = set }
    var body: some View {
        Button { haptic(); withAnimation(Move.pop) { set(!on) } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) { Text(title).font(.system(size: 12.5, weight: .medium)); if !note.isEmpty { Text(note).quiet(11) } }
                Spacer(minLength: 8)
                Capsule().fill(on ? AnyShapeStyle(Color(hex: 0x3D9BFF).gradient) : AnyShapeStyle(Color.primary.opacity(0.2))).frame(width: 34, height: 20).overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1.5, y: 1).padding(2) }
            }.frame(minHeight: 28)
        }.buttonStyle(Press(scale: 0.98)).accessibilityLabel(title).accessibilityValue(on ? "On" : "Off")
    }
}

struct Spinner: NSViewRepresentable {
    var color: NSColor
    final class V: NSView {
        let track = CAShapeLayer(), arc = CAShapeLayer()
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout(); let r = bounds.insetBy(dx: 1.6, dy: 1.6)
            for l in [track, arc] { if l.superlayer == nil { layer?.addSublayer(l) }; l.frame = bounds; l.fillColor = nil; l.lineWidth = 2.4; l.lineCap = .round; l.path = CGPath(ellipseIn: r, transform: nil) }
            arc.strokeEnd = 0.3
            if arc.animation(forKey: "spin") == nil, !Move.calm {
                let a = CABasicAnimation(keyPath: "transform.rotation.z"); a.fromValue = 0; a.toValue = -2 * Double.pi; a.duration = 1; a.repeatCount = .infinity; arc.add(a, forKey: "spin")
                let b = CABasicAnimation(keyPath: "strokeEnd"); b.fromValue = 0.14; b.toValue = 0.62; b.duration = 1.3; b.autoreverses = true; b.repeatCount = .infinity; b.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); arc.add(b, forKey: "breathe")
            }
        }
        func paint(_ c: NSColor) { track.strokeColor = c.withAlphaComponent(0.22).cgColor; arc.strokeColor = c.cgColor }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.wantsLayer = true; v.paint(color); return v }
    func updateNSView(_ v: V, context: Context) { v.paint(color) }
}
/// Cards lean towards the pointer and catch a soft light where it is, like a card held in the hand.
struct Tilt: ViewModifier {
    var radius: CGFloat = 20, power: Double = 5
    @Local private var at: UnitPoint? = nil
    func body(content: Content) -> some View {
        content
            .overlay { GeometryReader { g in
                if let at { RadialGradient(colors: [.white.opacity(0.15), .white.opacity(0)], center: at, startRadius: 0, endRadius: max(g.size.width, g.size.height) * 0.6).blendMode(.plusLighter).clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous)).transition(.opacity) }
            }.allowsHitTesting(false) }
            .background { GeometryReader { g in Color.clear.contentShape(Rectangle()).onContinuousHover { e in
                guard !Move.calm else { return }
                withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.7)) { if case .active(let p) = e { at = UnitPoint(x: p.x / g.size.width, y: p.y / g.size.height) } else { at = nil } }
            } } }
            .rotation3DEffect(.degrees(at.map { (0.5 - $0.y) * power } ?? 0), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(at.map { ($0.x - 0.5) * power } ?? 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
    }
}
extension View { func tilt(_ r: CGFloat = 20, _ p: Double = 5) -> some View { modifier(Tilt(radius: r, power: p)) } }
