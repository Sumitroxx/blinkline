// Accounts: who uses Claude on this Mac. Found automatically, editable in the setup, and allowed to be nobody.
import AppKit
import SwiftUI
import ServiceManagement

/// One Claude account. The list lives in accounts.json, so nothing about a person is in the code.
struct Account: Identifiable, Equatable {
    var name: String, hex: Int, app: String, profiles: [String]
    var id: String { name }
    var ns: NSColor { hexNS(hex) }
    var color: Color { Color(nsColor: ns) }
    var light: Color { Color(nsColor: ns.lifted(0.35)) }
    /// Where its Claude app is. If it moved between the two Applications folders, it is still found.
    var appURL: URL? {
        guard !app.isEmpty else { return nil }
        let p = (app as NSString).expandingTildeInPath, n = (p as NSString).lastPathComponent
        return [p, Paths.home + "/Applications/" + n, "/Applications/" + n].first(where: Paths.exists).map { URL(fileURLWithPath: $0) }
    }
    /// Text in this account's colour that stays readable on both dark and light panels.
    func text(_ s: ColorScheme) -> Color { s == .dark ? light : Color(nsColor: ns.usingColorSpace(.sRGB)?.blended(withFraction: 0.28, of: .black) ?? ns) }

    static let palette = [0xFF7F4D, 0x7B85FF, 0x34C7A5, 0xF25CA2, 0xF2B53A, 0x4AA8FF]
    static let nobody = Account(name: "Claude", hex: 0x8C7BFF, app: "", profiles: [])
    static var all: [Account] { AccountStore.shared.list }
    /// Safe even when there are no accounts.
    static var first: Account { all.first ?? nobody }
    static func named(_ n: String?) -> Account { all.first { $0.name == n } ?? first }
}

final class AccountStore: ObservableObject {
    static let shared = AccountStore()
    @Published private(set) var list: [Account] = []
    private let file = Paths.share + "/accounts.json"
    /// False for people without Claude: its pages, alerts and usage checks all stay away.
    var on: Bool { !list.isEmpty }

    init() { list = read() ?? AccountStore.find() }
    private func read() -> [Account]? {
        guard let d = FileManager.default.contents(atPath: file), let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return nil }
        return a.enumerated().map { i, o in
            let c = (o["color"] as? String).flatMap { Int($0.replacingOccurrences(of: "#", with: ""), radix: 16) } ?? Account.palette[i % Account.palette.count]
            return Account(name: o["name"] as? String ?? "Claude \(i + 1)", hex: c, app: o["app"] as? String ?? "", profiles: o["profiles"] as? [String] ?? [])
        }
    }
    func save(_ l: [Account]) {
        var used = Set<String>()
        let clean = l.enumerated().map { i, a -> Account in       // every account needs its own name
            var b = a; b.name = a.name.trimmingCharacters(in: .whitespacesAndNewlines); if b.name.isEmpty { b.name = "Claude \(i + 1)" }
            while used.contains(b.name) { b.name += " \(i + 1)" }; used.insert(b.name)
            return b
        }
        list = clean
        let j = clean.map { a in ["name": a.name, "color": "#" + String(format: "%06X", a.hex), "app": a.app, "profiles": a.profiles] as [String: Any] }
        if let d = try? JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]) { try? d.write(to: URL(fileURLWithPath: file), options: .atomic) }
    }

    // MARK: finding them

    /// Every Claude desktop profile that has Claude Code chats, or the command line tool on its own, or nothing.
    static func find() -> [Account] {
        let fm = FileManager.default, support = Paths.home + "/Library/Application Support"
        let places = ProcessInfo.processInfo.environment["BLINKLINE_APPS"].map { [$0] } ?? ["/Applications", Paths.home + "/Applications"]       // the variable is for testing
        let apps = places.flatMap { d in ((try? fm.contentsOfDirectory(atPath: d)) ?? []).filter { $0.hasPrefix("Claude") && $0.hasSuffix(".app") }.map { d + "/" + $0 } }
            .filter { (Bundle(path: $0)?.bundleIdentifier ?? "").hasPrefix("com.anthropic.claudefordesktop") }
        let main = apps.first { $0.hasSuffix("/Claude.app") } ?? apps.first
        let profiles = ((try? fm.contentsOfDirectory(atPath: support)) ?? []).filter { $0.hasPrefix("Claude") && chats(support + "/" + $0) }.sorted()
        if !profiles.isEmpty {
            return profiles.enumerated().map { i, p in
                let own = apps.first { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension.replacingOccurrences(of: " ", with: "-") == p }
                return Account(name: profiles.count == 1 ? "Claude" : p.replacingOccurrences(of: "-", with: " "), hex: Account.palette[i % Account.palette.count], app: own ?? main ?? "", profiles: [p])
            }
        }
        if main != nil || fm.fileExists(atPath: Paths.home + "/.claude/projects") { return [Account(name: "Claude", hex: Account.palette[0], app: main ?? "", profiles: main == nil ? [] : ["Claude"])] }
        return []
    }
    private static func chats(_ p: String) -> Bool {
        guard let e = FileManager.default.enumerator(atPath: p + "/claude-code-sessions") else { return false }
        for case let f as String in e where f.hasSuffix(".json") { return true }
        return false
    }
}

// MARK: chat alerts

/// Claude Code can tell other programs when a chat needs you or is done. This adds the notch to that list.
enum ClaudeHook {
    static let events = ["Notification", "Stop", "UserPromptSubmit"]
    static var settings: String { Paths.home + "/.claude/settings.json" }
    static var script: String { Paths.share + "/claude-hook" }
    private static func load() -> [String: Any]? {
        guard let d = FileManager.default.contents(atPath: settings) else { return [:] }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]          // nil when the file can't be read: then leave it alone
    }
    private static func has(_ x: Any?) -> Bool { (x as? [[String: Any]] ?? []).contains { ($0["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String ?? "").contains("claude-hook") } } }
    static var on: Bool { guard let h = load()?["hooks"] as? [String: Any] else { return false }; return events.allSatisfy { has(h[$0]) } }
    @discardableResult static func set(_ want: Bool) -> Bool {
        guard var s = load() else { return false }
        var h = s["hooks"] as? [String: Any] ?? [:]
        for e in events {
            var l = h[e] as? [[String: Any]] ?? []
            if want, !has(l) { l.append(["hooks": [["type": "command", "command": "'\(script)'", "timeout": 5] as [String: Any]]]) }
            if !want { l.removeAll { has([$0]) } }
            h[e] = l.isEmpty ? nil : l
        }
        s["hooks"] = h.isEmpty ? nil : h
        guard let d = try? JSONSerialization.data(withJSONObject: s, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]) else { return false }
        let fm = FileManager.default, keep = settings + ".before-blinkline"
        try? fm.createDirectory(atPath: Paths.home + "/.claude", withIntermediateDirectories: true)
        if fm.fileExists(atPath: settings), !fm.fileExists(atPath: keep) { try? fm.copyItem(atPath: settings, toPath: keep) }
        return (try? d.write(to: URL(fileURLWithPath: settings), options: .atomic)) != nil
    }
}

// MARK: files the app brings along

enum Parts {
    /// Puts the small helpers in the app's folder. Nothing else has to be installed.
    static func unpack() {
        let fm = FileManager.default; try? fm.createDirectory(atPath: Paths.share, withIntermediateDirectories: true); try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Paths.share)          // nobody else on this Mac gets in, whatever the files in it say
        guard !Paths.legacy, let r = Bundle.main.resourcePath else { return }
        for n in ["blinkline-media.dylib", "claude-hook", "blinkline"] {
            guard let d = fm.contents(atPath: r + "/" + n) else { continue }; let to = Paths.share + "/" + n
            // Written only when it differs, so a copy that already works is left alone.
            if fm.contents(atPath: to) != d { try? fm.removeItem(atPath: to); try? d.write(to: URL(fileURLWithPath: to)); try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: to) }
        }
    }
}

enum LoginItem {
    static var on: Bool { Paths.legacy ? Keeper.plan?["RunAtLoad"] as? Bool == true : SMAppService.mainApp.status == .enabled }
    static func set(_ v: Bool) {
        guard !Paths.legacy else { if var p = Keeper.plan { p["RunAtLoad"] = v; try? PropertyListSerialization.data(fromPropertyList: p, format: .xml, options: 0).write(to: URL(fileURLWithPath: Keeper.file), options: .atomic) }; return }
        if v { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
    }
}

/// macOS itself keeps the notch alive: its job starts the notch at login and again after a crash, but not after Quit.
/// That only works for the copy macOS started, so a copy you open by hand passes on to the job and leaves.
enum Keeper {
    static let file = Paths.home + "/Library/LaunchAgents/local.usagecard.plist"
    static var plan: [String: Any]? { FileManager.default.contents(atPath: file).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } }
    static let mine = ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == "local.usagecard"
    static func handOver() -> Bool {
        guard Paths.legacy, !mine, Bundle.main.bundleIdentifier == "local.usagecard", plan?["KeepAlive"] != nil, !ProcessInfo.processInfo.environment.keys.contains(where: { $0.hasPrefix("BLINKLINE_") }) else { return false }
        Prefs.d.set(Date().timeIntervalSince1970, forKey: "clicked"); let me = "gui/\(getuid())"
        if ctl("kickstart", me + "/local.usagecard") { return true }
        _ = ctl("bootstrap", me, file); return ctl("kickstart", me + "/local.usagecard")          // the job was missing
    }
    /// Someone just clicked the icon, so the notch should show itself.
    static var clicked: Bool {
        if !mine { return Paths.legacy && !Helper.testing }
        let t = Prefs.d.double(forKey: "clicked"); Prefs.d.removeObject(forKey: "clicked"); return Date().timeIntervalSince1970 - t < 20
    }
    private static func ctl(_ a: String...) -> Bool {
        let p = Process(), s = DispatchSemaphore(value: 0); p.executableURL = URL(fileURLWithPath: "/bin/launchctl"); p.arguments = a; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        p.terminationHandler = { _ in s.signal() }; guard (try? p.run()) != nil, s.wait(timeout: .now() + 4) == .success else { return false }; return p.terminationStatus == 0
    }
}
