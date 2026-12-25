// Notices: other apps' notifications, shown in the notch instead of the corner. Off unless you turn it on.
// Needs the Accessibility permission. The text is only shown, never saved or sent anywhere.
import AppKit
import SwiftUI
import ApplicationServices

final class NoticeStore: ObservableObject {
    static let shared = NoticeStore()
    @Published private(set) var on = Prefs.bool("mirrorNotices", false)
    @Published private(set) var allowed = AXIsProcessTrusted()
    private var observer: AXObserver?, center: AXUIElement?, pid: pid_t = 0, seen: [String] = [], timer: Timer?, tries = 0
    static let host = "com.apple.notificationcenterui"
    var active: Bool { on && allowed }

    func start() { if on { attach() } }
    func set(_ v: Bool) {
        on = v; Prefs.d.set(v, forKey: "mirrorNotices")
        guard v else { detach(); return }
        if !AXIsProcessTrusted() { AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }      // macOS shows its own question once
        attach()
    }
    /// Connects to Notification Center, and again if it restarts or once the permission arrives.
    private func attach() {
        timer?.invalidate(); tries = 0; hook()
        timer = every(3) { [weak self] in
            guard let self else { return }
            let ok = AXIsProcessTrusted(); if ok != self.allowed { self.allowed = ok }
            let now = NSRunningApplication.runningApplications(withBundleIdentifier: NoticeStore.host).first?.processIdentifier ?? 0
            if ok, now != self.pid || self.observer == nil { self.hook() }
            self.tries += 1; if self.tries == 40, let t = self.timer { t.fireDate = Date().addingTimeInterval(30) }
        }
    }
    private func detach() {
        timer?.invalidate(); timer = nil
        if let o = observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes) }; observer = nil; pid = 0
    }
    private func hook() {
        if let o = observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes); observer = nil }
        allowed = AXIsProcessTrusted()
        guard allowed, let nc = NSRunningApplication.runningApplications(withBundleIdentifier: NoticeStore.host).first else { return }
        pid = nc.processIdentifier; let app = AXUIElementCreateApplication(pid); center = app; AXUIElementSetMessagingTimeout(app, 0.6)
        var o: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, _ in NoticeStore.shared.scan(); after(0.06) { NoticeStore.shared.scan() }; after(0.25) { NoticeStore.shared.scan() } }, &o) == .success, let o else { return }
        for n in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification] { AXObserverAddNotification(o, app, n as CFString, nil) }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes); observer = o
    }

    // MARK: reading

    private func get(_ e: AXUIElement, _ k: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
    private func kids(_ e: AXUIElement) -> [AXUIElement] { get(e, "AXChildren") as? [AXUIElement] ?? [] }
    private func place(_ w: AXUIElement, _ y: CGFloat) { var p = CGPoint(x: 0, y: y); if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(w, "AXPosition" as CFString, v) } }
    private func scan() {
        guard on, let center else { return }
        for w in get(center, "AXWindows") as? [AXUIElement] ?? [] where get(w, "AXSubrole") as? String == "AXSystemDialog" {
            var notes: [(AXUIElement, String)] = [], panel = false
            func walk(_ e: AXUIElement, _ d: Int) {
                if d > 7 || panel { return }
                let s = get(e, "AXSubrole") as? String ?? ""
                if s.hasPrefix("AXNotificationCenter") { notes.append((e, s)); return }
                if get(e, "AXIdentifier") as? String == "AXNotificationListItems" { panel = true; return }
                kids(e).forEach { walk($0, d + 1) }
            }
            walk(w, 0)
            if panel { place(w, 0); continue }               // you opened Notification Center itself: leave it alone
            guard !notes.isEmpty, notes.allSatisfy({ !$0.1.contains("Alert") }) else { continue }     // alerts wait for an answer, so they stay on the right
            place(w, -4000)                                  // out of sight, but still in your history
            for (e, _) in notes { show(e) }
        }
    }
    private func show(_ e: AXUIElement) {
        var t: [String: String] = [:]
        func read(_ x: AXUIElement, _ d: Int) { if d > 5 { return }; if let i = get(x, "AXIdentifier") as? String, let v = get(x, "AXValue") as? String, t[i] == nil { t[i] = v }; kids(x).forEach { read($0, d + 1) } }
        read(e, 0)
        let id = (get(e, "AXIdentifier") as? String ?? "") + (t["title"] ?? "") + (t["body"] ?? ""); guard !id.isEmpty, !seen.contains(id) else { return }
        seen.append(id); if seen.count > 60 { seen.removeFirst(20) }
        let app = (get(e, "AXDescription") as? String ?? "").components(separatedBy: ", ").first ?? "", title = t["title"] ?? app
        let sub = [t["subtitle"], t["body"]].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ").replacingOccurrences(of: "\n", with: " ")
        let post = { Live.shared.flash(Peek(id: "note-" + id, icon: .file(NoticeStore.path(app) ?? ""), title: title, sub: sub.isEmpty ? app : sub, tint: .white, mood: .curious, act: { [weak self] in self?.press(e, app) }), for: 5) }
        // Claude Code chats already get their own banner here, one that knows the exact chat.
        if app.hasPrefix("Claude"), Prefs.shared.peekChats { after(1.2) { if Date().timeIntervalSince(Live.shared.lastChat) > 6 { post() } } } else { post() }
    }
    private func press(_ e: AXUIElement, _ app: String) {
        if AXUIElementPerformAction(e, kAXPressAction as CFString) == .success { return }
        if let p = NoticeStore.path(app) { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: p), configuration: NSWorkspace.OpenConfiguration()) }
    }
    private static var paths: [String: String] = [:]
    static func path(_ name: String) -> String? {
        if let p = paths[name] { return p }; guard !name.isEmpty else { return nil }
        let run = NSWorkspace.shared.runningApplications.first { $0.localizedName == name }?.bundleURL?.path
        let p = run ?? ["/Applications/", "/System/Applications/", "/System/Applications/Utilities/", Paths.home + "/Applications/"].map { $0 + name + ".app" }.first(where: Paths.exists)
        paths[name] = p; return p
    }
}
