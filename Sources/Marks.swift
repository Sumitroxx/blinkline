// Marks: a thin arrow with a short label that shows you where something is. For "where is …" and "how do I …".
import AppKit

final class Marks {
    static let shared = Marks()
    private var panel: NSPanel?, sets: [CALayer] = [], bye: DispatchWorkItem?, watch: Any?
    private static let ink = NSColor(srgbRed: 0.29, green: 0.79, blue: 0.86, alpha: 1)
    private func make() -> NSPanel? {
        guard let s = NSScreen.screens.first else { return nil }; if let p = panel { p.setFrame(s.frame, display: false); return p }
        let p = NSPanel(contentRect: s.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = .screenSaver; p.ignoresMouseEvents = true; p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]; let v = NSView(); v.wantsLayer = true; p.contentView = v; panel = p; return p
    }
    /// Points at a place, given from the top of the screen. The arrow comes from the side with more room.
    func show(_ r: CGRect, _ note: String) {
        guard let p = make(), let s = NSScreen.screens.first, let root = p.contentView?.layer else { return }; bye?.cancel(); if sets.count > 3 { sets.removeFirst().removeFromSuperlayer() }
        let y = s.frame.height - r.midY, left = r.minX > 250, tip = CGPoint(x: left ? r.minX - 9 : min(s.frame.width - 260, r.maxX + 9), y: y), tail = CGPoint(x: tip.x + (left ? -96 : 96), y: y), way: CGFloat = left ? -1 : 1
        let set = CALayer(); set.frame = CGRect(origin: .zero, size: s.frame.size); let a = CAShapeLayer(), path = CGMutablePath()
        path.move(to: tail); path.addLine(to: tip); path.move(to: CGPoint(x: tip.x + way * 11, y: tip.y + 7)); path.addLine(to: tip); path.addLine(to: CGPoint(x: tip.x + way * 11, y: tip.y - 7))
        a.path = path; a.strokeColor = Marks.ink.cgColor; a.fillColor = nil; a.lineWidth = 2.6; a.lineCap = .round; a.lineJoin = .round; a.shadowColor = NSColor.black.cgColor; a.shadowOpacity = 0.45; a.shadowRadius = 3; a.shadowOffset = .zero; set.addSublayer(a)
        if !note.isEmpty {
            let f = NSFont.systemFont(ofSize: 14, weight: .semibold), w = min(230, ceil((note as NSString).size(withAttributes: [.font: f]).width) + 4), box = CALayer(), t = CATextLayer()
            box.frame = CGRect(x: left ? max(8, tail.x - w - 34) : tail.x + 8, y: y - 16, width: w + 24, height: 32); box.backgroundColor = NSColor.black.cgColor; box.cornerRadius = 11; box.borderColor = NSColor(white: 1, alpha: 0.14).cgColor; box.borderWidth = 0.7
            t.string = note; t.font = f; t.fontSize = 14; t.foregroundColor = NSColor.white.cgColor; t.contentsScale = s.backingScaleFactor; t.truncationMode = .end; t.frame = CGRect(x: 12, y: 6.5, width: w, height: 19); box.addSublayer(t); set.addSublayer(box)
            if !Move.calm { let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = 0; o.toValue = 1; o.duration = 0.25; box.add(o, forKey: "in") }
        }
        if !Move.calm { let d = CABasicAnimation(keyPath: "strokeEnd"); d.fromValue = 0; d.toValue = 1; d.duration = 0.38; d.timingFunction = CAMediaTimingFunction(name: .easeOut); a.add(d, forKey: "draw") }
        root.addSublayer(set); sets.append(set); p.orderFrontRegardless()
        if watch == nil { watch = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in after(0.4) { self?.clear() } } }          // you found it
        let w = DispatchWorkItem { [weak self] in self?.clear() }; bye = w; DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: w)
    }
    func clear() {
        bye?.cancel(); if let w = watch { NSEvent.removeMonitor(w); watch = nil }; let old = sets; sets = []; CATransaction.begin(); CATransaction.setAnimationDuration(0.2); old.forEach { $0.opacity = 0 }; CATransaction.commit()
        after(0.25) { [weak self] in old.forEach { $0.removeFromSuperlayer() }; if self?.sets.isEmpty == true { self?.panel?.orderOut(nil) } }
    }
}
