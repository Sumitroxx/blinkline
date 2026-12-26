// Windows: knows every window that is open, big or small, on any space. Shows, closes, resizes and places exactly the one that is meant,
// and looks at the windows themselves to be sure it really happened.
import AppKit

enum Windows {
    private static func get(_ e: AXUIElement, _ k: String) -> AnyObject? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
    private static func on(_ w: AXUIElement, _ k: String) -> Bool { (get(w, k) as? Bool) ?? false }
    private static func until(_ s: Double, _ ok: () -> Bool) -> Bool { let end = Date().addingTimeInterval(s); while Date() < end { if ok() { return true }; usleep(50_000) }; return ok() }

    // MARK: what is open

    enum Place: String { case here, away, minimized }
    struct Win: Equatable {
        let id: CGWindowID, n: Int, pid: pid_t, app: String, title: String, frame: CGRect, place: Place, full: Bool, fresh: Bool; var hush = false
        /// The title as Claude may see it: nothing of password apps and private windows, and no codes.
        var told: String { hush ? "" : Secret.hide(title) }
        static func == (a: Win, b: Win) -> Bool { a.id == b.id }
    }
    private static let lock = NSLock(); private static var numbers: [CGWindowID: Int] = [:], born: [CGWindowID: Date] = [:], last = 0, began = false
    /// The app's name as you know it. Two apps can call themselves the same, so the name of its file counts.
    static func name(_ r: NSRunningApplication) -> String { Apps.tidy(r.bundleURL.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? r.localizedName ?? "App") }
    /// Every real window: first the ones you see, front to back, then those on other spaces, then the minimized ones.
    static func all() -> [Win] {
        let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []; var by: [CGWindowID: [String: Any]] = [:]
        for w in info { if let i = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value { by[i] = w } }
        var apps: [pid_t: NSRunningApplication] = [:]; for r in NSWorkspace.shared.runningApplications where r.activationPolicy != .prohibited && r.processIdentifier != getpid() { apps[r.processIdentifier] = r }
        let screen = NSScreen.screens.first?.frame.size ?? CGSize(width: 1440, height: 900); var out: [Win] = [], seen = Set<CGWindowID>(); lock.lock(); defer { lock.unlock() }; let start = !began; began = true
        func add(_ i: CGWindowID, _ p: Place, title: String? = nil) {
            guard !seen.contains(i), let w = by[i], let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, let r = apps[pid], let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b) else { return }
            let level = (w[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0, t = title ?? (w[kCGWindowName as String] as? String ?? "")
            guard (0..<24).contains(level), (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0.05, f.width >= 90, f.height >= 60, r.activationPolicy == .regular || !t.isEmpty else { return }
            seen.insert(i); if numbers[i] == nil { last += 1; numbers[i] = last; born[i] = start ? .distantPast : Date() }
            out.append(Win(id: i, n: numbers[i]!, pid: pid, app: name(r), title: Apps.tidy(t), frame: f, place: p, full: f.width >= screen.width && f.height >= screen.height - 1, fresh: Date().timeIntervalSince(born[i]!) < 90, hush: Guard.enter(r.bundleIdentifier ?? "") != .fine || Secret.closed(Apps.tidy(t))))
        }
        let d = Spaces.displays(), now = Set(d.map(\.now)), real = Set(now.flatMap { Spaces.content($0, hidden: false) })
        for w in info { if let i = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value, w[kCGWindowIsOnscreen as String] as? Bool == true, real.isEmpty || real.contains(i) { add(i, .here) } }          // macOS lists these front to back
        for s in d.flatMap(\.all) where !now.contains(s) { for i in Spaces.content(s, hidden: false) { add(i, .away) } }
        // Minimized ones are among the invisible windows. Only the app itself can say which.
        let rest = Set(d.flatMap(\.all).flatMap { Spaces.content($0, hidden: true) }).subtracting(seen), pids = Set(rest.compactMap { i -> pid_t? in guard let w = by[i], (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0, let p = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, apps[p]?.activationPolicy == .regular else { return nil }; return p })
        for p in pids { for e in elements(p, 0.25) where on(e, "AXMinimized") { if let i = id(e) { add(i, .minimized, title: get(e, "AXTitle") as? String) } } }
        return out
    }
    static func of(_ pid: pid_t) -> [Win] { all().filter { $0.pid == pid && ($0.frame.width > 160 && $0.frame.height > 100) } }
    static func now(_ w: Win) -> Win? { all().first { $0.id == w.id } }

    // MARK: how it is told to Claude

    /// Where it is and how big, the way a person would say it.
    static func looks(_ w: Win, _ s: CGSize) -> String {
        if w.full { return "full screen" }; let k = w.frame.width * w.frame.height / max(1, s.width * s.height), size = k < 0.3 ? "small" : k < 0.65 ? "medium" : "large"
        let x = w.frame.midX / s.width, y = w.frame.midY / s.height, v = y < 0.4 ? "top" : y > 0.6 ? "bottom" : "", h = x < 0.4 ? "left" : x > 0.6 ? "right" : "", at = v + (v.isEmpty || h.isEmpty ? "" : " ") + h
        return "\(size), \(Int(w.frame.width))×\(Int(w.frame.height))" + (k > 0.65 ? "" : at.isEmpty ? ", in the middle" : ", \(at)")
    }
    private static func line(_ w: Win, _ s: CGSize, where p: Bool = true) -> String { "w\(w.n) \(w.app)" + (w.told.isEmpty || w.told == w.app ? "" : " “\(w.told.prefix(48))”") + (p ? ": \(looks(w, s))" : "") + (w.fresh ? ", just opened" : "") }
    static func text(_ l: [Win], screen s: CGSize, idle: [String] = []) -> String {
        let here = l.filter { $0.place == .here }, away = l.filter { $0.place == .away }, small = l.filter { $0.place == .minimized }; if l.isEmpty { return "" }; var o = "\nOpen windows, front to back:"
        for (i, w) in here.prefix(12).enumerated() { o += "\n" + line(w, s) + (i == 0 ? " (in front)" : "") }
        if !away.isEmpty { o += "\nOn other spaces: " + away.prefix(10).map { line($0, s, where: false) + ($0.full ? ", full screen" : "") }.joined(separator: "; ") }
        if !small.isEmpty { o += "\nMinimized: " + small.prefix(8).map { line($0, s, where: false) }.joined(separator: "; ") }
        if !idle.isEmpty { o += "\nRunning without a window: " + idle.prefix(10).joined(separator: ", ") }; return o
    }
    private static var before: [Win]?
    /// A new request: what changed before it was your own doing.
    static func forget() { lock.lock(); before = nil; lock.unlock() }
    /// All windows as text, and which ones came or went since the last look.
    static func report() -> String {
        let l = all(), s = NSScreen.screens.first?.frame.size ?? CGSize(width: 1440, height: 900), with = Set(l.map(\.pid)); lock.lock(); let old = before; before = l; lock.unlock()
        let idle = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !with.contains($0.processIdentifier) && $0.processIdentifier != getpid() }.map(name)
        return changes(old, l, s) + text(l, screen: s, idle: idle)
    }
    static func changes(_ old: [Win]?, _ new: [Win], _ s: CGSize) -> String {
        guard let old else { return "" }; let gone = old.filter { !new.contains($0) }, came = new.filter { !old.contains($0) }; if gone.isEmpty, came.isEmpty { return "" }
        return "\nChanged by the last step: " + [gone.isEmpty ? "" : "closed " + gone.map { line($0, s) }.joined(separator: "; "), came.isEmpty ? "" : "opened " + came.map { line($0, s) }.joined(separator: "; ")].filter { !$0.isEmpty }.joined(separator: ". ") + "."
    }

    // MARK: finding the one that is meant

    private static let number: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self) }
    private static func id(_ e: AXUIElement) -> CGWindowID? { var i: CGWindowID = 0; return number?(e, &i) == .success && i != 0 ? i : nil }
    private static func elements(_ pid: pid_t, _ t: Float = 1) -> [AXUIElement] {
        let a = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(a, t); var l = get(a, "AXWindows") as? [AXUIElement] ?? []
        for k in ["AXFocusedWindow", "AXMainWindow"] { if let w = get(a, k), CFGetTypeID(w) == AXUIElementGetTypeID(), !l.contains(where: { CFEqual($0, w) }) { l.append(w as! AXUIElement) } }; return l
    }
    /// The live window behind an entry in the list. macOS only hands it out while its space is in front.
    static func element(_ w: Win) -> AXUIElement? { let l = elements(w.pid); return l.first { id($0) == w.id } ?? (number == nil ? l.first { frame($0) == w.frame } : nil) }
    static func n(of e: AXUIElement) -> Int? { id(e).flatMap { i in lock.lock(); defer { lock.unlock() }; return numbers[i] } }
    /// The app that is meant: the one in front when its name fits or none was said.
    static func app(_ n: String) -> NSRunningApplication? {
        let q = Apps.clean(n), f = Hands.shared.front; if q.isEmpty || ["this", "it", "window", "thewindow", "thiswindow", "current"].contains(q) { return f }
        func fits(_ r: NSRunningApplication) -> Bool { [name(r), r.localizedName ?? ""].contains { Apps.clean($0) == q || Apps.clean($0).hasPrefix(q) } }
        if let f, fits(f) { return f }; let l = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        return l.first { Apps.clean(name($0)) == q } ?? l.first(where: fits) ?? Apps.find(n).flatMap { a in l.first { $0.bundleURL?.standardizedFileURL == a.url.standardizedFileURL } }
    }
    private enum Which { case one(Win), none(String) }
    private static func which(_ w: Int?, _ name: String, _ what: String) -> Which {
        let l = all(); if let w { return l.first { $0.n == w }.map { .one($0) } ?? .none("There is no window w\(w) any more." + text(l, screen: NSScreen.screens.first?.frame.size ?? .zero)) }
        guard let r = app(name) else { return .none("No open app fits “\(name)”.") }; let mine = l.filter { $0.pid == r.processIdentifier }
        guard let f = mine.first else { return .none("\(Windows.name(r)) has no window.") }
        // Closing is only done when it's certain which one.
        if what == "close", mine.count > 1 { return .none("\(Windows.name(r)) has \(mine.count) windows, so say which with w. Nothing was closed." + text(mine, screen: NSScreen.screens.first?.frame.size ?? .zero)) }
        return .one(f)
    }
    /// The number of windows a blind "close" in the front app could hit, and the one it would hit. Nil when that is clear or it only closes a tab.
    static func blind() -> String? {
        guard let r = Hands.shared.front else { return nil }; let web = NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.org")!).contains { $0.standardizedFileURL == r.bundleURL?.standardizedFileURL }
        let l = all().filter { $0.pid == r.processIdentifier && $0.place == .here }; guard !web, l.count > 1 else { return nil }; let s = NSScreen.screens.first?.frame.size ?? .zero
        let hit = elements(r.processIdentifier, 0.4).first { on($0, "AXFocused") || on($0, "AXMain") }.flatMap(id).flatMap { i in l.first { $0.id == i } } ?? l[0]
        return "Nothing was closed. That would close " + line(hit, s) + ". \(name(r)) has \(l.count) windows here, so use window with action close and the w that is meant." + text(l, screen: s)
    }
    private static func frame(_ w: AXUIElement) -> CGRect {
        var p = CGPoint.zero, s = CGSize.zero; if let v = get(w, "AXPosition"), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgPoint, &p) }; if let v = get(w, "AXSize"), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgSize, &s) }; return CGRect(origin: p, size: s)
    }
    private static func put(_ w: AXUIElement, _ r: CGRect) {
        var p = r.origin, s = r.size; for _ in 0..<2 { if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(w, "AXPosition" as CFString, v) }; if let v = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(w, "AXSize" as CFString, v) } }
    }
    /// In full screen a window can't be made small or moved, so that is left first.
    private static func leaveFull(_ w: AXUIElement, _ r: NSRunningApplication) -> Bool {
        guard on(w, "AXFullScreen") else { return true }
        AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanFalse); if until(1.4, { !on(w, "AXFullScreen") }) { usleep(450_000); return true }
        if Spaces.inFront(r) { _ = Hands.shared.key("escape"); if until(1.6, { !on(w, "AXFullScreen") }) { usleep(450_000); return true } }              // a video that fills the screen only lets go with Escape
        if Spaces.inFront(r) { _ = Hands.shared.key("ctrl+cmd+f"); if until(2.5, { !on(w, "AXFullScreen") }) { usleep(450_000); return true } }; return false
    }
    /// The free part of the screen the window is on, counted from the top.
    private static func room(_ w: AXUIElement) -> CGRect {
        let f = frame(w), high = NSScreen.screens.first?.frame.height ?? 0, mid = CGPoint(x: f.midX, y: high - f.midY), s = NSScreen.screens.first { $0.frame.contains(mid) } ?? NSScreen.main ?? NSScreen.screens[0], v = s.visibleFrame
        return CGRect(x: v.minX, y: high - v.maxY, width: v.width, height: v.height)
    }
    static let actions = ["show", "close", "minimize", "maximize", "fullscreen", "exit fullscreen", "left half", "right half"]
    /// Not on the main thread. Returns what is true now, and whether it worked.
    static func act(_ what: String, _ name: String, _ w: Int? = nil) -> (ok: Bool, say: String) {
        let win: Win; switch which(w, name, what) { case .one(let x): win = x; case .none(let why):
            if ["show", "restore"].contains(what), w == nil, let r = app(name), let u = r.bundleURL { let bad = Spaces.show(u, Windows.name(r)); return (bad == nil, bad ?? "\(Windows.name(r)) is in front.") }; return (false, why) }
        guard let r = NSRunningApplication(processIdentifier: win.pid) else { return (false, "\(win.app) isn't running any more.") }; let s = NSScreen.screens.first?.frame.size ?? .zero, n = win.told.isEmpty || win.told == win.app ? win.app : "\(win.app) “\(win.told.prefix(40))”"
        if what == "show" || what == "restore" { let bad = Spaces.show(win); return (bad == nil, bad ?? "\(n) is in front.") }
        if what == "close" { return close(win, r, n, s) }
        if win.place == .away || element(win) == nil { if let bad = Spaces.show(win) { return (false, bad) } }
        guard let w = element(win) else { return (false, "I can't reach that window of \(win.app).") }
        switch what {
        case "minimize":
            if on(w, "AXMinimized") { return (true, "\(n) was already minimized.") }; guard leaveFull(w, r) else { return (false, "\(n) is in full screen and didn't leave it.") }
            AXUIElementSetAttributeValue(w, "AXMinimized" as CFString, kCFBooleanTrue)
            if !until(1.4, { on(w, "AXMinimized") }), let b = get(w, "AXMinimizeButton"), CFGetTypeID(b) == AXUIElementGetTypeID() { AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString) }
            return until(1.4, { on(w, "AXMinimized") }) ? (true, "\(n) is minimized now.") : (false, "\(n) didn't minimize. Its window is still there.")
        case "maximize", "left half", "right half":
            guard leaveFull(w, r) else { return (false, "\(n) is in full screen and didn't leave it.") }; if on(w, "AXMinimized") { AXUIElementSetAttributeValue(w, "AXMinimized" as CFString, kCFBooleanFalse); usleep(400_000) }
            var g = room(w); if what != "maximize" { g.size.width /= 2; if what == "right half" { g.origin.x += g.width } }
            put(w, g); let ok = until(0.8) { let f = frame(w); return abs(f.minX - g.minX) < 24 && f.width > g.width * 0.9 && f.height > g.height * 0.9 }
            return ok ? (true, what == "maximize" ? "\(n) fills the screen now." : "\(n) is on the \(what) now.") : (false, "\(n) moved, but it doesn't allow that size.")
        case "fullscreen", "exit fullscreen":
            let want = what == "fullscreen"; if on(w, "AXFullScreen") == want { return (true, want ? "\(n) is in full screen." : "\(n) isn't in full screen.") }
            if !want { return leaveFull(w, r) ? (true, "\(n) left full screen.") : (false, "\(n) didn't leave full screen.") }
            AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanTrue); return until(2.5, { on(w, "AXFullScreen") }) ? (true, "\(n) is in full screen now.") : (false, "\(n) has no full screen.")
        default: return (false, "I don't know the window action \(what).")
        }
    }
    /// Closes this one window and nothing else, then looks what is left.
    private static func close(_ win: Win, _ r: NSRunningApplication, _ n: String, _ s: CGSize) -> (ok: Bool, say: String) {
        let was = all(); func gone() -> Bool { now(win) == nil }
        if win.place == .away || element(win) == nil { if let bad = Spaces.show(win) { return (false, bad) } }
        guard let e = element(win) else { return (false, "I can't reach that window of \(win.app).") }
        if let b = get(e, "AXCloseButton"), CFGetTypeID(b) == AXUIElementGetTypeID() {
            let f = frame(b as! AXUIElement); if win.place != .minimized, f.width > 2, !win.full { Hands.shared.glide(to: CGPoint(x: f.midX, y: f.midY)); Hands.shared.onPress?() }
            AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString)
        }
        if !until(1.3, gone), !asks(e, was, win) {        // no close button, or it does nothing: only with this window surely in front
            if Spaces.show(win) == nil, until(0.5, { elements(win.pid, 0.4).first { on($0, "AXFocused") }.flatMap(id) == win.id || all().first?.id == win.id }) {
                if get(e, "AXCloseButton") == nil { _ = Hands.shared.key("escape"); if until(0.7, gone) { return (true, "Closed \(n)." + left(win, was, s)) } }
                _ = Hands.shared.key("cmd+w"); _ = until(1.2, gone)
            }
        }
        if gone() { return (true, "Closed \(n)." + left(win, was, s)) }
        return (false, asks(e, was, win) ? "\(n) asks something before it closes, probably about saving. Look at it, and ask the user unless they already said what they want." : "\(n) is still open.")
    }
    /// Did a question appear instead, such as whether to save?
    private static func asks(_ e: AXUIElement, _ was: [Win], _ win: Win) -> Bool { (get(e, "AXChildren") as? [AXUIElement] ?? []).contains { get($0, "AXRole") as? String == "AXSheet" } || all().contains { x in x.pid == win.pid && !was.contains(x) } }
    private static func left(_ win: Win, _ was: [Win], _ s: CGSize) -> String {
        let l = all(), mine = l.filter { $0.pid == win.pid }, more = was.filter { $0 != win && !l.contains($0) }
        return (more.isEmpty ? "" : " This also closed: \(more.map { line($0, s) }.joined(separator: "; ")).") + (mine.isEmpty ? " That was the last window of \(win.app). The app still runs, and open brings its window back." : " Still open in \(win.app): \(mine.prefix(6).map { line($0, s) }.joined(separator: "; ")).")
    }
}
