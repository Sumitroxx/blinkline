// Spaces: knows which windows are really open and on which space, and brings an app or a window to the front from anywhere.
// macOS only jumps to another space by itself when that is switched on in Desktop & Dock settings, so this goes there step by step.
import AppKit

enum Spaces {
    private static let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func call<T>(_ n: String, _ t: T.Type) -> T? { dlsym(lib, n).map { unsafeBitCast($0, to: t) } }
    private static let me: Int32 = call("CGSMainConnectionID", (@convention(c) () -> Int32).self)?() ?? 0
    private static func wait(_ s: Double, _ ok: () -> Bool) -> Bool { let end = Date().addingTimeInterval(s); while Date() < end { if ok() { return true }; usleep(40_000) }; return ok() }
    static func inFront(_ r: NSRunningApplication) -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == r.processIdentifier }

    /// The spaces of each display from left to right, and the one it shows.
    static func displays() -> [(all: [UInt64], now: UInt64)] {
        guard let f = call("CGSCopyManagedDisplaySpaces", (@convention(c) (Int32) -> Unmanaged<CFArray>?).self), let d = f(me)?.takeRetainedValue() as? [[String: Any]] else { return [] }
        func num(_ s: Any?) -> UInt64? { ((s as? [String: Any])?["id64"] as? NSNumber)?.uint64Value }
        return d.map { (($0["Spaces"] as? [[String: Any]] ?? []).compactMap { num($0) }, num($0["Current Space"]) ?? 0) }
    }
    /// What is on a space. Apps keep invisible leftovers of closed windows, and those only show up with hidden: true.
    static func content(_ space: UInt64, hidden: Bool) -> [CGWindowID] {
        typealias F = @convention(c) (Int32, UInt32, CFArray, UInt32, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>) -> Unmanaged<CFArray>?
        guard let f = call("CGSCopyWindowsWithOptionsAndTags", F.self) ?? call("SLSCopyWindowsWithOptionsAndTags", F.self) else { return [] }
        var a: UInt64 = 0, b: UInt64 = 0; return (f(me, 0, [NSNumber(value: space)] as CFArray, hidden ? 7 : 2, &a, &b)?.takeRetainedValue() as? [NSNumber] ?? []).map(\.uint32Value)
    }
    private static func space(of w: CGWindowID) -> UInt64? {
        guard let f = call("CGSCopySpacesForWindows", (@convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?).self) else { return nil }
        return (f(me, 7, [NSNumber(value: w)] as CFArray)?.takeRetainedValue() as? [NSNumber])?.first?.uint64Value
    }
    /// How many spaces to the right a window is. Less than zero means to the left.
    static func distance(_ w: CGWindowID) -> Int? {
        guard let s = space(of: w), let o = displays().first(where: { $0.all.contains(s) }), let a = o.all.firstIndex(of: o.now), let b = o.all.firstIndex(of: s) else { return nil }; return b - a
    }
    /// Goes to the space this window is on.
    static func go(to w: CGWindowID) -> Bool {
        for _ in 0..<3 {
            guard let d = distance(w) else { return false }; if d == 0 { return true }
            for _ in 0..<min(12, abs(d)) { _ = Hands.shared.key(d > 0 ? "ctrl+right" : "ctrl+left"); usleep(330_000) }
            if wait(1.2, { distance(w) == 0 }) { usleep(250_000); return true }
        }
        return false
    }

    /// Opens a web page and makes sure the browser is really in front.
    static func page(_ u: URL) -> String? {
        let b = DispatchQueue.main.sync { () -> URL? in NSWorkspace.shared.open(u); return NSWorkspace.shared.urlForApplication(toOpen: u) }
        guard let b else { return "No browser opened." }; usleep(200_000); return show(b, b.deletingPathExtension().lastPathComponent)
    }
    /// Opens an app or brings it back, wherever it is. Not on the main thread. Returns what went wrong, or nil when a window of it is really there.
    static func show(_ url: URL, _ name: String) -> String? {
        func running() -> NSRunningApplication? { NSWorkspace.shared.runningApplications.first { $0.activationPolicy == .regular && !$0.isTerminated && $0.bundleURL?.standardizedFileURL == url.standardizedFileURL } }
        func open() { DispatchQueue.main.sync { let c = NSWorkspace.OpenConfiguration(); c.activates = true; NSWorkspace.shared.openApplication(at: url, configuration: c) } }
        if running() == nil { open(); guard wait(12, { running() != nil }) else { return "\(name) didn't start." }; _ = wait(8) { running().map { !Windows.of($0.processIdentifier).isEmpty } ?? false } }
        guard let r = running() else { return "\(name) closed again right after it started." }; let pid = r.processIdentifier
        if r.isHidden { r.unhide(); _ = wait(0.8) { !Windows.of(pid).isEmpty } }
        var l = Windows.of(pid)
        if l.isEmpty {                                   // it runs without a window: ask for one the way a click in the Dock does, then in other ways
            open(); if !wait(2.2, { !Windows.of(pid).isEmpty }), dock(url) { _ = wait(2.2) { !Windows.of(pid).isEmpty } }
            if Windows.of(pid).isEmpty { front(r); if Hands.shared.pressAny(of: pid, "^(show|open|new)( \\S+)? ?(main )?window$|^main window$|^new (document|note|finder window)$") { _ = wait(2.2) { !Windows.of(pid).isEmpty } } }
            l = Windows.of(pid); if l.isEmpty { front(r); return "\(name) is running and its menus are in front, but it shows no window." }
        }
        return show(l.first { $0.place == .here } ?? l.first { $0.place == .away } ?? l[0])
    }
    /// Brings this one window to the front. Not on the main thread.
    static func show(_ w: Windows.Win) -> String? {
        guard let r = NSRunningApplication(processIdentifier: w.pid) else { return "\(w.app) isn't running any more." }
        if r.isHidden { r.unhide(); usleep(200_000) }
        if w.place == .minimized, let e = Windows.element(w) { AXUIElementSetAttributeValue(e, "AXMinimized" as CFString, kCFBooleanFalse); _ = wait(1.5) { Windows.now(w)?.place != .minimized } }
        if Windows.now(w)?.place == .away {
            front(r); usleep(150_000)                    // some apps bring you there themselves
            if distance(w.id) != 0, !go(to: w.id) { return "\(w.app) is on another space and I couldn't get there." }
        }
        guard Windows.now(w) != nil else { return "That window of \(w.app) is gone." }
        for i in 0..<3 {
            if let e = Windows.element(w) { AXUIElementPerformAction(e, kAXRaiseAction as CFString); AXUIElementSetAttributeValue(e, "AXMain" as CFString, kCFBooleanTrue) }
            if !inFront(r) { front(r) }; if wait(i == 0 ? 0.7 : 1.1, { inFront(r) }) { return nil }
        }
        return "\(w.app) is open, but another app stays in front."
    }
    private static func front(_ r: NSRunningApplication) { DispatchQueue.main.sync { ChatStore.front(r) } }
    /// Presses the app's own icon in the Dock. Two apps can share a name, so it goes by where the app is.
    private static func dock(_ url: URL) -> Bool {
        guard let d = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return false }
        func get(_ e: AXUIElement, _ k: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
        guard let l = (get(AXUIElementCreateApplication(d.processIdentifier), "AXChildren") as? [AXUIElement])?.first, let items = get(l, "AXChildren") as? [AXUIElement] else { return false }
        guard let i = items.first(where: { (get($0, "AXURL") as? URL)?.standardizedFileURL.path == url.standardizedFileURL.path }) else { return false }; return AXUIElementPerformAction(i, kAXPressAction as CFString) == .success
    }
}
