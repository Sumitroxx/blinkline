// Cards: the desktop widgets from the first version (dashboard dials, minimal card, rings and more).
import AppKit

extension Usage { func get(_ k: String) -> Limit? { self[k] } }
/// Countdown to a reset, rounded up to the minute so it never shows 0m early.
func countdown(_ d: Date?) -> String {
    guard let d else { return "Not started" }
    let s = d.timeIntervalSinceNow
    return s <= 0 ? "Resetting…" : span(Int((s / 60).rounded(.up)) * 60) + " left"
}
func label(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular, _ c: NSColor = .labelColor) -> NSTextField {
    let l = NSTextField(labelWithString: s); l.font = .systemFont(ofSize: size, weight: weight); l.textColor = c
    l.lineBreakMode = .byTruncatingTail; return l
}
func runsOutIn(_ l: Limit) -> TimeInterval? { l.runsOut }

// MARK: views (the older desktop cards, still available from the menu)

func isDark(_ v: NSView) -> Bool { v.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
func rounded(_ size: CGFloat, _ w: NSFont.Weight) -> NSFont {
    let f = NSFont.monospacedDigitSystemFont(ofSize: size, weight: w)
    return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? f
}
/// Neutral until a limit is nearly used, then orange (80 %) and red (95 %), matching the alerts.
func levelColor(_ p: Double) -> NSColor { p >= 95 ? .systemRed : p >= 80 ? .systemOrange : .labelColor }

/// Fallback background for macOS before Liquid Glass.
final class CardBackground: NSVisualEffectView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .popover; state = .active; blendingMode = .behindWindow; wantsLayer = true
        layer?.cornerRadius = 24; layer?.cornerCurve = .continuous; layer?.masksToBounds = true
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Thin progress line.
final class Bar: NSView {
    var pct: Double = 0 { didSet { needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 4) }
    override func draw(_ r: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2).fill()
        guard pct > 0 else { return }
        levelColor(pct).withAlphaComponent(pct >= 80 ? 1 : 0.85).setFill()
        let w = max(4, bounds.width * CGFloat(min(pct, 100) / 100))
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: w, height: bounds.height), xRadius: 2, yRadius: 2).fill()
    }
}

/// One limit: name and % on top, thin bar, then the countdown to its reset.
final class LimitView: NSStackView {
    let name = label("", 11, .medium, .secondaryLabelColor), value = label("–", 22, .semibold)
    let bar = Bar(), left = label(" ", 12, .medium, .secondaryLabelColor)
    init(width: CGFloat) {
        super.init(frame: .zero)
        orientation = .vertical; alignment = .leading; spacing = 6
        value.font = rounded(22, .semibold); left.font = rounded(12, .medium)
        [name, value, bar, left].forEach(addArrangedSubview)
        setCustomSpacing(1, after: name)
        widthAnchor.constraint(equalToConstant: width).isActive = true
        bar.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ l: Limit?, title: String, compact: Bool) {
        name.stringValue = l?.title ?? title
        value.stringValue = l.map { String(format: "%.0f%%", $0.pct) } ?? "–"
        value.textColor = levelColor(l?.pct ?? 0)
        bar.pct = l?.pct ?? 0; bar.isHidden = compact
        left.stringValue = l == nil ? " " : countdown(l?.reset)
        left.toolTip = l?.reset.map { d in
            "Resets " + dayTime(d)
        }
    }
}

final class AccountView: NSStackView {
    let title: NSTextField, note = label("", 11, .medium, .secondaryLabelColor)
    let five = LimitView(width: 124), week = LimitView(width: 124)
    init(_ a: Account) {
        title = label(a.name, 13, .semibold)
        super.init(frame: .zero)
        orientation = .vertical; alignment = .leading; spacing = 8
        let cols = NSStackView(views: [five, week]); cols.orientation = .horizontal; cols.alignment = .top; cols.spacing = 24
        note.lineBreakMode = .byWordWrapping; note.maximumNumberOfLines = 2; note.preferredMaxLayoutWidth = 272
        [title, cols, note].forEach(addArrangedSubview)
    }
    required init?(coder: NSCoder) { fatalError() }
    /// The note stays hidden unless something needs attention.
    func show(_ u: Usage, compact: Bool) {
        five.set(u.get("five_hour"), title: "5-hour", compact: compact)
        week.set(u.get("seven_day"), title: "Weekly", compact: compact)
        let others = u.limits.filter { $0.key != "five_hour" && $0.key != "seven_day" }
        week.toolTip = others.isEmpty ? nil : others.map { "\($0.title): \(Int($0.pct))%" }.joined(separator: "\n")
        let n = noteFor(u); note.stringValue = n?.0 ?? ""; note.textColor = n?.1 ?? .secondaryLabelColor
        note.isHidden = note.stringValue.isEmpty || (compact && u.error == nil)
        five.alphaValue = u.limits.isEmpty ? 0.35 : 1; week.alphaValue = five.alphaValue
    }
}

/// Card designs, picked from the ⋯ menu. Minimal uses AccountView; the others are drawn by Canvas.
enum Design: String, CaseIterable { case dashboard = "Dashboard", minimal = "Minimal", timer = "Timer", rings = "Rings", table = "Table", ticks = "Ticks" }

/// What needs attention for one account, if anything.
func noteFor(_ u: Usage) -> (String, NSColor)? {
    // a short rate limit needs no note: the footer already shows how old the numbers are
    if let e = u.error, u.limits.isEmpty || !e.hasPrefix("Claude is busy") { return (e, .systemOrange) }
    guard let (l, t) = u.limits.compactMap({ l in runsOutIn(l).map { (l, $0) } }).min(by: { $0.1 < $1.1 }) else { return nil }
    return (t <= 0 ? "\(l.title) limit reached" : "\(l.title) may run out in \(span(Int(t)))", t < 3600 ? .systemRed : .secondaryLabelColor)
}

final class Canvas: NSView {
    static let width: CGFloat = 272
    let coral = NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1)
    var design = Design.timer, usages: [Usage] = []
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Canvas.width, height: height) }
    var notes: [(String, NSColor)] {
        zip(Account.all, usages).compactMap { a, u in noteFor(u).map { ("\(a.name): \($0.0)", $0.1) } }
    }
    var height: CGFloat {
        let body: CGFloat
        switch design { case .minimal, .dashboard: body = 0; case .timer: body = 158; case .rings: body = 168; case .table: body = 108; case .ticks: body = 142 }
        return body + (notes.isEmpty ? 0 : 8 + CGFloat(notes.count) * 16)
    }
    func show(_ u: [Usage], _ d: Design) {
        usages = u; design = d; invalidateIntrinsicContentSize(); needsDisplay = true
        setAccessibilityElement(true); setAccessibilityRole(.staticText)
        setAccessibilityLabel(zip(Account.all, u).map { a, u in
            a.name + ": " + [u.get("five_hour"), u.get("seven_day")].compactMap { $0 }.map { "\($0.title) \(Int($0.pct))%, \(countdown($0.reset))" }.joined(separator: "; ")
        }.joined(separator: ". "))
    }

    enum Side { case left, center, right }
    func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ f: NSFont, _ c: NSColor = .labelColor, _ side: Side = .left) {
        let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c]), w = a.size().width
        a.draw(at: NSPoint(x: side == .left ? x : side == .right ? x - w : x - w / 2, y: y))
    }
    func pct(_ l: Limit?) -> String { l.map { String(format: "%.0f%%", $0.pct) } ?? "–" }
    func time(_ l: Limit?) -> String {
        guard let d = l?.reset else { return "–" }
        let s = d.timeIntervalSinceNow
        return s <= 0 ? "now" : span(Int((s / 60).rounded(.up)) * 60)
    }
    func hairline(_ y: CGFloat) { NSColor.separatorColor.setFill(); NSRect(x: 0, y: y, width: bounds.width, height: 1).fill() }

    override func draw(_ r: NSRect) {
        guard usages.count == Account.all.count else { return }
        let small = NSFont.systemFont(ofSize: 11, weight: .medium), name = NSFont.systemFont(ofSize: 13, weight: .semibold), grey = NSColor.secondaryLabelColor
        for (i, u) in usages.enumerated() {
            let five = u.get("five_hour"), week = u.get("seven_day"), n = Account.all[i].name, k = CGFloat(i)
            switch design {
            case .minimal, .dashboard: break
            case .timer:     // the countdown is the hero
                let y = k * 88
                if i > 0 { hairline(y - 10) }
                text(n, 0, y, name)
                for (x, l, t) in [(CGFloat(0), five, "5-hour"), (148, week, "Weekly")] {
                    text(time(l), x, y + 20, rounded(25, .medium))
                    text("\(t) · \(pct(l))", x, y + 52, small, (l?.pct ?? 0) >= 80 ? levelColor(l!.pct) : grey)
                }
            case .rings:     // outer ring weekly, inner ring 5-hour
                let x = k * 148, c = NSPoint(x: x + 62, y: 70)
                text(n, x + 62, 0, name, .labelColor, .center)
                for (rad, l, col) in [(CGFloat(40), week, NSColor.labelColor), (30, five, coral)] {
                    let p = l?.pct ?? 0, track = NSBezierPath(); track.appendArc(withCenter: c, radius: rad, startAngle: 0, endAngle: 360)
                    track.lineWidth = 6; NSColor.labelColor.withAlphaComponent(0.1).setStroke(); track.stroke()
                    guard p > 0 else { continue }
                    let arc = NSBezierPath(); arc.appendArc(withCenter: c, radius: rad, startAngle: -90, endAngle: -90 + 3.6 * CGFloat(min(p, 100)))
                    arc.lineWidth = 6; arc.lineCapStyle = .round; (p >= 80 ? levelColor(p) : col).setStroke(); arc.stroke()
                }
                text(pct(five), c.x, c.y - 10, rounded(15, .semibold), .labelColor, .center)
                for (j, (l, t, col)) in [(five, "5h", coral), (week, "Wk", NSColor.labelColor)].enumerated() {
                    let y = 130 + CGFloat(j) * 18
                    col.setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: y + 4, width: 6, height: 6)).fill()
                    text(t, x + 11, y, small, grey); text(pct(l), x + 66, y, rounded(11, .semibold), .labelColor, .right)
                    text(time(l), x + 124, y, rounded(11, .medium), grey, .right)
                }
            case .table:
                if i == 0 { text("5-hour", 178, 0, small, grey, .right); text("Weekly", 272, 0, small, grey, .right) }
                let y = 22 + k * 46
                hairline(y)
                text(n, 0, y + 15, name)
                for (x, l) in [(CGFloat(178), five), (272, week)] {
                    text(pct(l), x, y + 7, rounded(14, .semibold), levelColor(l?.pct ?? 0), .right)
                    text(time(l), x, y + 25, rounded(11, .medium), grey, .right)
                }
            case .ticks:
                let y = k * 78
                if i > 0 { hairline(y - 10) }
                text(n, 0, y, name)
                for (j, (l, t)) in [(five, "5h"), (week, "Week")].enumerated() {
                    let ry = y + 24 + CGFloat(j) * 20, p = l?.pct ?? 0
                    text(t, 0, ry, small, grey)
                    for q in 0..<20 {
                        (p > Double(q) * 5 ? levelColor(p) : NSColor.labelColor.withAlphaComponent(0.14)).setFill()
                        NSBezierPath(roundedRect: NSRect(x: 40 + CGFloat(q) * 6, y: ry + 1, width: 3, height: 12), xRadius: 1.5, yRadius: 1.5).fill()
                    }
                    text(pct(l), 200, ry - 1, rounded(12, .semibold), levelColor(p), .right)
                    text(time(l), 272, ry - 1, rounded(12, .medium), grey, .right)
                }
            }
        }
        var ny = height - CGFloat(notes.count) * 16
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        for (s, c) in notes {
            (s as NSString).draw(in: NSRect(x: 0, y: ny, width: bounds.width, height: 15), withAttributes: [.font: small, .foregroundColor: c, .paragraphStyle: style]); ny += 16
        }
    }
}

// MARK: dashboard (one car-style instrument cluster per account)

struct Theme { let accent, light, top, bottom: NSColor }
func rgb(_ h: Int, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
func cardTheme(_ a: Account) -> Theme {
    let c = a.ns.usingColorSpace(.sRGB) ?? a.ns
    return Theme(accent: c, light: c.lifted(0.55), top: c.blended(withFraction: 0.68, of: .black) ?? c, bottom: c.blended(withFraction: 0.89, of: .black) ?? c)
}

final class ClusterView: NSView {
    static let base = NSSize(width: 430, height: 264)
    let account: Account, theme: Theme
    var usage = Usage(), stale: String?, menuProvider: (() -> NSMenu)?
    private var shown: [CGFloat] = [0, 0], from: [CGFloat] = [0, 0], goal: [CGFloat] = [0, 0]
    private var began = Date(), length = 0.0, sweep = false, started = false, anim: Timer?

    init(_ a: Account) {
        account = a; theme = cardTheme(a)
        super.init(frame: NSRect(origin: .zero, size: ClusterView.base))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    func show(_ u: Usage, stale: String?) {
        usage = u; self.stale = stale
        let g = [u.get("five_hour"), u.get("seven_day")].map { CGFloat(min(max($0?.pct ?? 0, 0), 100)) }
        if g != goal || !started {
            if !u.limits.isEmpty {
                sweep = !started; started = true; from = shown; goal = g; began = Date()
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { shown = g } else { animate(sweep ? 1.9 : 0.9) }
            }
        }
        let lines = [("5-hour", u.get("five_hour")), ("Week", u.get("seven_day"))].map { n, l in "\(n): \(Int(l?.pct ?? 0))% used" + (l?.reset.map { ", resets " + dayTime($0) } ?? "") }
        toolTip = lines.joined(separator: "\n")
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(account.name + ". " + lines.joined(separator: ". "))
        needsDisplay = true
    }
    /// Needles glide to a new value; the first time they sweep to full and back, like a car starting up.
    private func animate(_ seconds: Double) {
        length = seconds; anim?.invalidate()
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in
            guard let self else { return t.invalidate() }
            let p = min(1, Date().timeIntervalSince(self.began) / self.length)
            let ease = { (x: Double) in CGFloat(x * x * (3 - 2 * x)) }
            for i in 0..<2 {
                if self.sweep { self.shown[i] = p < 0.45 ? 100 * ease(p / 0.45) : 100 + (self.goal[i] - 100) * ease((p - 0.45) / 0.55) }
                else { self.shown[i] = self.from[i] + (self.goal[i] - self.from[i]) * ease(p) }
            }
            if p >= 1 { self.shown = self.goal; self.sweep = false; t.invalidate() }
            self.needsDisplay = true
        }
        anim = t; RunLoop.main.add(t, forMode: .common)
    }

    // MARK: drawing, in 430×264 design units

    private func at(_ c: CGPoint, _ r: CGFloat, _ deg: CGFloat) -> CGPoint {
        let a = (deg - 90) * .pi / 180; return CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
    }
    private func text(_ s: String, _ p: CGPoint, _ f: NSFont, _ c: NSColor, kern: CGFloat = 0) {
        let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c, .kern: kern]), z = a.size()
        a.draw(at: CGPoint(x: p.x - z.width / 2, y: p.y - z.height / 2))
    }
    private func gradient(_ c: [NSColor], _ l: [CGFloat]? = nil) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: c.map(\.cgColor) as CFArray, locations: l)!
    }
    private func inside(_ g: CGContext, _ p: CGPath, _ body: () -> Void) { g.saveGState(); g.addPath(p); g.clip(); body(); g.restoreGState() }

    override func draw(_ dirty: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let B = ClusterView.base, k = bounds.width / B.width
        g.saveGState(); g.scaleBy(x: k, y: k)
        let card = CGPath(roundedRect: CGRect(origin: .zero, size: B), cornerWidth: 44, cornerHeight: 44, transform: nil)
        inside(g, card) {
            g.drawLinearGradient(gradient([theme.top, theme.bottom]), start: .zero, end: CGPoint(x: 60, y: B.height), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            g.drawRadialGradient(gradient([theme.accent.withAlphaComponent(0.30), theme.accent.withAlphaComponent(0)]),
                                 startCenter: CGPoint(x: 122, y: 60), startRadius: 0, endCenter: CGPoint(x: 122, y: 60), endRadius: 230, options: [])
        }
        // rim: bright at the top, fading down
        g.saveGState(); g.addPath(CGPath(roundedRect: CGRect(x: 0.75, y: 0.75, width: B.width - 1.5, height: B.height - 1.5), cornerWidth: 43.2, cornerHeight: 43.2, transform: nil))
        g.setLineWidth(1.5); g.replacePathWithStrokedPath(); g.clip()
        g.drawLinearGradient(gradient([NSColor(white: 1, alpha: 0.38), NSColor(white: 1, alpha: 0.05)]), start: .zero, end: CGPoint(x: 0, y: B.height), options: []); g.restoreGState()

        let five = usage.get("five_hour"), week = usage.get("seven_day")
        dial(g, CGPoint(x: 122, y: 112), 93, shown[0], five, "5-hour used", big: true)
        dial(g, CGPoint(x: 323, y: 132), 70, shown[1], week, "week used", big: false)
        readout(g, CGRect(x: 36, y: 214, width: 172, height: 34), five, days: false)
        readout(g, CGRect(x: 226, y: 214, width: 178, height: 34), week, days: true)

        text(account.name, CGPoint(x: 323, y: 29), rounded(19, .semibold), theme.light)
        let alert = noteFor(usage).flatMap { $0.1 == .secondaryLabelColor ? nil : $0.0 }
        if let n = alert ?? stale { text(n, CGPoint(x: 316, y: 49), .systemFont(ofSize: 11, weight: .medium), rgb(0xFFC46B)) }
        g.restoreGState()
    }

    private func dial(_ g: CGContext, _ c: CGPoint, _ r: CGFloat, _ v: CGFloat, _ l: Limit?, _ caption: String, big: Bool) {
        let u = r / 93, a0: CGFloat = -122, span: CGFloat = 244, ang = a0 + span * v / 100
        let hot = v >= 85, tint = hot ? rgb(0xFF4B45) : theme.accent
        let box = { (q: CGFloat) in CGRect(x: c.x - q, y: c.y - q, width: q * 2, height: q * 2) }
        // metal bezel, then a recessed face
        g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -5), blur: 12, color: NSColor(white: 0, alpha: 0.55).cgColor)
        g.setFillColor(theme.bottom.cgColor); g.fillEllipse(in: box(r)); g.restoreGState()
        inside(g, CGPath(ellipseIn: box(r), transform: nil)) {
            g.drawLinearGradient(gradient([NSColor(white: 0.93, alpha: 1), NSColor(white: 0.42, alpha: 1), NSColor(white: 0.20, alpha: 1), NSColor(white: 0.58, alpha: 1)], [0, 0.35, 0.7, 1]),
                                 start: CGPoint(x: c.x - r * 0.5, y: c.y - r), end: CGPoint(x: c.x + r * 0.5, y: c.y + r), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        inside(g, CGPath(ellipseIn: box(r - 3 * u), transform: nil)) {
            g.drawRadialGradient(gradient([rgb(0x23252E), rgb(0x101117), rgb(0x050608)], [0, 0.7, 1]), startCenter: CGPoint(x: c.x, y: c.y - r * 0.25), startRadius: 0, endCenter: c, endRadius: r, options: .drawsAfterEndLocation)
            g.drawRadialGradient(gradient([tint.withAlphaComponent(0.20), tint.withAlphaComponent(0)]), startCenter: CGPoint(x: c.x, y: c.y + r), startRadius: 0, endCenter: CGPoint(x: c.x, y: c.y + r), endRadius: r * 1.1, options: [])
        }
        // arc track, red zone, glowing value
        let ra = r - 11 * u
        func arc(_ x: CGFloat, _ y: CGFloat, _ col: NSColor, glow: CGFloat = 0) {
            g.saveGState(); if glow > 0 { g.setShadow(offset: .zero, blur: glow, color: col.cgColor) }
            g.setStrokeColor(col.cgColor); g.setLineWidth(5.5 * u); g.setLineCap(.round)
            g.addArc(center: c, radius: ra, startAngle: (x - 90) * .pi / 180, endAngle: (y - 90) * .pi / 180, clockwise: false); g.strokePath(); g.restoreGState()
        }
        arc(a0, a0 + span, NSColor(white: 1, alpha: 0.10)); arc(a0 + span * 0.87, a0 + span, rgb(0xFF4B45, 0.6))
        if v > 0.3 { arc(a0, ang, tint, glow: 9) }
        // ticks and numbers
        let n = big ? 40 : 20, major = big ? 10 : 10
        for i in 0...n {
            let f = CGFloat(i) / CGFloat(n), z = a0 + span * f, m = i % major == 0, half = i % (major / 2) == 0
            let o = at(c, r - 19 * u, z), q = at(c, r - (m ? 28 : half ? 25 : 23) * u, z)
            g.setStrokeColor((f >= 0.85 ? rgb(0xFF6B64) : NSColor(white: 1, alpha: m ? 0.95 : half ? 0.6 : 0.32)).cgColor)
            g.setLineWidth((m ? 2.6 : 1.5) * (big ? 1 : 0.85)); g.setLineCap(.round); g.move(to: o); g.addLine(to: q); g.strokePath()
            if m { text("\(Int(f * 100))", at(c, r - (big ? 39 : 40) * u, z), rounded(big ? 11 : 9.5, .medium), NSColor(white: 1, alpha: 0.72)) }
        }
        // number
        let y = c.y + r * (big ? 0.53 : 0.52)
        text(l.map { _ in "\(Int(v.rounded()))%" } ?? "–", CGPoint(x: c.x, y: y), rounded(big ? 33 : 25, .bold), hot ? rgb(0xFF8A84) : .white, kern: -0.8)
        text(caption, CGPoint(x: c.x, y: y + (big ? 23 : 18)), .systemFont(ofSize: big ? 12.5 : 11.5, weight: .medium), NSColor(white: 1, alpha: 0.78))
        // needle with shadow and glow
        let tip = at(c, r - 21 * u, ang), w = 4.6 * u, tail = at(c, 15 * u, ang + 180)
        let needle = CGMutablePath(); needle.move(to: tip); needle.addLine(to: at(c, w, ang + 90)); needle.addLine(to: tail); needle.addLine(to: at(c, w, ang - 90)); needle.closeSubpath()
        g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -3), blur: 5, color: NSColor(white: 0, alpha: 0.8).cgColor); g.setFillColor(tint.cgColor); g.addPath(needle); g.fillPath(); g.restoreGState()
        let edge = CGMutablePath(); edge.move(to: tip); edge.addLine(to: at(c, w, ang - 90)); edge.addLine(to: tail); edge.closeSubpath()
        g.setFillColor(theme.light.withAlphaComponent(0.75).cgColor); g.addPath(edge); g.fillPath()
        // metal hub
        let h = 11 * u
        g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -2), blur: 5, color: NSColor(white: 0, alpha: 0.7).cgColor); g.setFillColor(NSColor.black.cgColor); g.fillEllipse(in: box(h)); g.restoreGState()
        inside(g, CGPath(ellipseIn: box(h), transform: nil)) {
            g.drawLinearGradient(gradient([NSColor(white: 0.95, alpha: 1), NSColor(white: 0.35, alpha: 1)]), start: CGPoint(x: c.x, y: c.y - h), end: CGPoint(x: c.x, y: c.y + h), options: [])
        }
        inside(g, CGPath(ellipseIn: box(h * 0.66), transform: nil)) {
            g.drawLinearGradient(gradient([NSColor(white: 0.30, alpha: 1), NSColor(white: 0.10, alpha: 1)]), start: CGPoint(x: c.x, y: c.y - h), end: CGPoint(x: c.x, y: c.y + h), options: [])
        }
        // glass reflection
        inside(g, CGPath(ellipseIn: box(r - 4 * u), transform: nil)) {
            let s = CGPath(ellipseIn: CGRect(x: c.x - r * 1.15, y: c.y - r * 1.75, width: r * 2.1, height: r * 1.75), transform: nil)
            inside(g, s) { g.drawLinearGradient(gradient([NSColor(white: 1, alpha: 0.13), NSColor(white: 1, alpha: 0.015)]), start: CGPoint(x: c.x, y: c.y - r), end: CGPoint(x: c.x, y: c.y), options: []) }
        }
    }

    /// Recessed display under a dial with that limit's countdown.
    private func readout(_ g: CGContext, _ r: CGRect, _ l: Limit?, days: Bool) {
        let p = CGPath(roundedRect: r, cornerWidth: 17, cornerHeight: 17, transform: nil)
        g.setFillColor(NSColor(white: 0, alpha: 0.42).cgColor); g.addPath(p); g.fillPath()
        g.saveGState(); g.addPath(p); g.setLineWidth(1); g.replacePathWithStrokedPath(); g.clip()
        g.drawLinearGradient(gradient([NSColor(white: 0, alpha: 0.5), NSColor(white: 1, alpha: 0.2)]), start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: r.maxY), options: []); g.restoreGState()
        let s = l?.reset.map { $0.timeIntervalSinceNow }, secs = Int(((s ?? 0) / 60).rounded(.up)) * 60
        let value = l == nil ? "–" : s == nil ? "Not started" : s! <= 0 ? "Resetting…" : days ? dayTime(l?.reset) : span(secs)
        let a = NSMutableAttributedString()
        if let s, s > 0 { a.append(NSAttributedString(string: days ? "resets  " : "resets in  ", attributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: .medium), .foregroundColor: NSColor(white: 1, alpha: 0.75)])) }
        a.append(NSAttributedString(string: value, attributes: [.font: rounded(18, .semibold), .foregroundColor: theme.light]))
        let z = a.size(); a.draw(at: CGPoint(x: r.midX - z.width / 2, y: r.midY - z.height / 2))
    }
}

// MARK: the windows that hold them

final class CardsControl: NSObject, ObservableObject {
    static let shared = CardsControl()
    private let d = UserDefaults.standard
    private var panel: NSPanel!, gauges: [NSPanel] = [], built = false
    private lazy var views = Account.all.map(AccountView.init)
    private lazy var clusters = Account.all.map(ClusterView.init)
    private let canvas = Canvas(), rule = NSBox()
    private let stamp = label("Updating…", 11, .regular, .tertiaryLabelColor)
    private var holder: NSView?
    var menu: (() -> NSMenu)?
    @Published var hidden = Prefs.bool("hidden", true)
    var width: Int { get { let w = d.integer(forKey: "dashWidth"); return w > 0 ? w : 370 } set { d.set(newValue, forKey: "dashWidth"); size() } }
    var onTop: Bool { get { d.bool(forKey: "onTop") } set { d.set(newValue, forKey: "onTop"); level() } }
    var design: Design { get { Design(rawValue: d.string(forKey: "design") ?? "") ?? .dashboard } set { d.set(newValue.rawValue, forKey: "design"); render(); show() } }

    func toggle() { hidden.toggle(); d.set(hidden, forKey: "hidden"); show(); render() }
    private func build() {
        guard !built else { return }; built = true
        func make(_ r: NSRect) -> NSPanel {
            let p = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.isMovableByWindowBackground = true; p.hidesOnDeactivate = false; p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]; return p
        }
        panel = make(NSRect(x: 0, y: 0, width: 312, height: 300)); rule.boxType = .separator
        let stack = NSStackView(views: views.flatMap { [$0] as [NSView] } + [canvas, stamp]); if views.count > 1 { stack.insertArrangedSubview(rule, at: 1) }
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 14; stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 12, right: 20); stack.translatesAutoresizingMaskIntoConstraints = false
        let fx = CardBackground(frame: .zero); fx.addSubview(stack); holder = stack
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: fx.leadingAnchor), stack.trailingAnchor.constraint(equalTo: fx.trailingAnchor), stack.topAnchor.constraint(equalTo: fx.topAnchor), stack.bottomAnchor.constraint(equalTo: fx.bottomAnchor), rule.widthAnchor.constraint(equalToConstant: 272)])
        panel.contentView = fx
        if !panel.setFrameUsingName("UsageCard"), let s = NSScreen.main?.visibleFrame { panel.setFrameTopLeftPoint(NSPoint(x: s.maxX - 332, y: s.maxY - 20)) }
        panel.setFrameAutosaveName("UsageCard")
        for (i, v) in clusters.enumerated() {
            let p = make(NSRect(origin: .zero, size: ClusterView.base)); v.menuProvider = { [weak self] in self?.menu?() ?? NSMenu() }; p.contentView = v; gauges.append(p)
            let name = "UsageCard " + Account.all[i].name
            if !p.setFrameUsingName(name), let s = NSScreen.main?.visibleFrame { p.setFrameOrigin(NSPoint(x: s.maxX - 460, y: s.maxY - 290 * CGFloat(i + 1))) }
            p.setFrameAutosaveName(name)
        }
        size(); level()
    }
    private func size() {
        for p in gauges { let w = CGFloat(width), h = (w * ClusterView.base.height / ClusterView.base.width).rounded(); p.setFrame(NSRect(x: p.frame.minX, y: p.frame.maxY - h, width: w, height: h), display: true); p.invalidateShadow() }
    }
    private func level() { let l = onTop ? NSWindow.Level.floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1); panel?.level = l; gauges.forEach { $0.level = l } }
    /// Nothing is built until the cards are switched on, so hidden cards cost no memory.
    func show() {
        if hidden || !AccountStore.shared.on { panel?.orderOut(nil); gauges.forEach { $0.orderOut(nil) }; return }
        build(); let dash = design == .dashboard
        dash ? panel.orderOut(nil) : panel.orderFront(nil); gauges.forEach { dash ? $0.orderFront(nil) : $0.orderOut(nil) }
    }
    func render() {
        guard !hidden, built else { return }
        let all = Account.all.map { UsageStore.shared[$0] }, minimal = design == .minimal
        for i in views.indices where i < all.count { views[i].show(all[i], compact: false); views[i].isHidden = !minimal }
        rule.isHidden = !minimal; canvas.isHidden = minimal || design == .dashboard
        for (i, v) in clusters.enumerated() where i < all.count { let age = all[i].updated.map { Int(-$0.timeIntervalSinceNow) } ?? 0; v.show(all[i], stale: age > 600 ? "Updated \(span(age)) ago" : nil) }
        if design == .dashboard { return }
        if !minimal { canvas.show(all, design) }
        if let t = all.compactMap(\.updated).max() { stamp.stringValue = "Updated " + t.formatted(date: .omitted, time: .shortened) }
        if let z = holder?.fittingSize, z != panel.frame.size { panel.setFrame(NSRect(x: panel.frame.minX, y: panel.frame.maxY - z.height, width: z.width, height: z.height), display: true) }
    }
}
