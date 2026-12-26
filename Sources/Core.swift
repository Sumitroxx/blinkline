// Core: paths, saved settings, colours, small helpers shared by everything.
import AppKit
import SwiftUI
import Carbon.HIToolbox

enum Paths {
    static let home = NSHomeDirectory()
    /// The first version kept its files here. Installs that started there stay there.
    private static let old = home + "/.local/share/usagecard"
    static let legacy = ProcessInfo.processInfo.environment["BLINKLINE_SHARE"] == nil && (Bundle.main.bundleIdentifier ?? "local.usagecard") == "local.usagecard" && FileManager.default.fileExists(atPath: old)
    static let share = ProcessInfo.processInfo.environment["BLINKLINE_SHARE"] ?? (legacy ? old : home + "/Library/Application Support/Blinkline")
    static let state = home + "/.local/state"
    static let shelf = share + "/shelf"
    static let snapshot = legacy ? state + "/usagecard.json" : share + "/usage.json"
    static let bin = home + "/.local/bin"
    /// Claude's command line tool: installed on its own, or the one inside the Claude app.
    private static let claudeLock = NSLock(); private static var claudeFound: String?, claudeLooked = Date.distantPast
    /// Looked up again every few seconds at most, so an install or an update while this runs is noticed.
    static var claude: String? {
        claudeLock.lock(); defer { claudeLock.unlock() }
        if Date().timeIntervalSince(claudeLooked) < 3 { return claudeFound }; claudeLooked = Date()
        if let f = claudeFound, FileManager.default.isExecutableFile(atPath: f) { return f }
        claudeFound = findClaude(); return claudeFound
    }
    private static func findClaude() -> String? {
        if Helper.testing, let t = ProcessInfo.processInfo.environment["BLINKLINE_CLAUDE"] { return t }          // a pretend Claude, to see what happens when it doesn't answer
        let fm = FileManager.default, own = [home + "/.local/node/current/bin/claude", bin + "/claude", home + "/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        if let p = own.first(where: { fm.isExecutableFile(atPath: $0) }) { return p }
        for d in ["claude-code-fixed", "claude-code"] {
            let base = home + "/Library/Application Support/Claude/" + d
            for v in ((try? fm.contentsOfDirectory(atPath: base)) ?? []).sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
                for t in ["/claude.app/Contents/MacOS/claude", "/claude"] where fm.isExecutableFile(atPath: base + "/" + v + t) { return base + "/" + v + t }
            }
        }
        return nil
    }
    /// The name macOS shows for this app, for example in Privacy & Security.
    static let appName = Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String ?? ProcessInfo.processInfo.processName
    static func exists(_ p: String) -> Bool { FileManager.default.fileExists(atPath: p) }
}

/// Same job as SwiftUI's @State. Newer SDKs turned @State into a macro that needs Xcode;
/// this plain wrapper also builds with only the Command Line Tools.
@propertyWrapper struct Local<V>: DynamicProperty {
    private var s: State<V>
    init(wrappedValue: V) { s = State(initialValue: wrappedValue) }
    var wrappedValue: V { get { s.wrappedValue } nonmutating set { s.wrappedValue = newValue } }
    var projectedValue: Binding<V> { s.projectedValue }
}

// MARK: settings

enum Look: String, CaseIterable { case ink = "Ink", glass = "Glass", clear = "Clear"
    static var canGlass: Bool { if #available(macOS 26.0, *) { return true }; return false }
    static var offered: [Look] { canGlass ? allCases : [.ink] }
    /// One of the see-through materials, and this Mac can show it.
    var glassy: Bool { self != .ink && Look.canGlass }
}
enum Tone: String, CaseIterable { case auto = "Match Mac", dark = "Dark", light = "Light" }

final class Prefs: ObservableObject {
    static let shared = Prefs()
    static let d = UserDefaults.standard
    static func bool(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) == nil ? def : d.bool(forKey: k) }
    static func num(_ k: String, _ def: Double) -> Double { d.object(forKey: k) as? Double ?? def }
    static func str(_ k: String, _ def: String) -> String { d.string(forKey: k) ?? def }
    private func put(_ k: String, _ v: Any) { Prefs.d.set(v, forKey: k) }

    @Published var island = bool("island", true) { didSet { put("island", island) } }
    @Published var autoHide = bool("islandAutoHide", true) { didSet { put("islandAutoHide", autoHide) } }
    @Published var fullScreen = bool("islandFullScreen", true) { didSet { put("islandFullScreen", fullScreen) } }
    @Published var alerts = bool("alerts", true) { didSet { put("alerts", alerts) } }
    @Published var minutes = max(1, d.integer(forKey: "minutes") == 0 ? 2 : d.integer(forKey: "minutes")) { didSet { put("minutes", minutes) } }
    @Published var look = Look(rawValue: str("look", "")) ?? .ink { didSet { put("look", look.rawValue) } }
    @Published var tone = Tone(rawValue: str("tone", "")) ?? .auto { didSet { put("tone", tone.rawValue) } }
    @Published var glow = bool("glow", true) { didSet { put("glow", glow) } }
    @Published var buddy = bool("buddy", true) { didSet { put("buddy", buddy) } }
    @Published var sounds = bool("sounds", true) { didSet { put("sounds", sounds) } }
    @Published var haptics = bool("haptics", true) { didSet { put("haptics", haptics) } }
    @Published var peekMusic = bool("peekMusic", true) { didSet { put("peekMusic", peekMusic) } }
    @Published var peekChats = bool("peekChats", true) { didSet { put("peekChats", peekChats) } }
    @Published var peekMac = bool("peekMac", true) { didSet { put("peekMac", peekMac) } }
    @Published var hoverDelay = num("hoverDelay", 0.08) { didSet { put("hoverDelay", hoverDelay) } }
    @Published var rememberTab = bool("rememberTab", false) { didSet { put("rememberTab", rememberTab) } }
    @Published var clipboard = bool("clipboardHistory", false) { didSet { put("clipboardHistory", clipboard) } }
    /// Pages switched off by the user, and the cards on Home.
    @Published var hiddenPages = Set(d.stringArray(forKey: "hiddenPages") ?? []) { didSet { put("hiddenPages", Array(hiddenPages)) } }
    @Published var hiddenCards = Set(d.stringArray(forKey: "hiddenCards") ?? []) { didSet { put("hiddenCards", Array(hiddenCards)) } }
    @Published var breakCover = bool("breakCover", true) { didSet { put("breakCover", breakCover) } }
    @Published var ready = bool("setupDone", Paths.legacy) { didSet { put("setupDone", ready) } }
}

// MARK: colours

func hexNS(_ h: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
extension Color {
    init(hex h: Int, _ a: Double = 1) { self.init(nsColor: hexNS(h, a)) }
    static let amber = Color(hex: 0xFFB340), good = Color(hex: 0x4ADE94), hot = Color(hex: 0xFF5A52)
}
extension NSColor {
    /// Lighter and more vivid version for text and light on black.
    func lifted(_ f: CGFloat = 0.45) -> NSColor { usingColorSpace(.sRGB)?.blended(withFraction: f, of: .white) ?? self }
    var hexText: String {
        guard let c = usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
}

// MARK: motion

enum Move {
    static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var open: Animation { calm ? .easeOut(duration: 0.12) : .spring(response: 0.38, dampingFraction: 0.74) }
    static var close: Animation { calm ? .easeOut(duration: 0.12) : .spring(response: 0.34, dampingFraction: 0.92) }
    static var tab: Animation { calm ? .easeOut(duration: 0.12) : .spring(response: 0.36, dampingFraction: 0.8) }
    static var soft: Animation { calm ? .easeOut(duration: 0.12) : .spring(response: 0.5, dampingFraction: 0.82) }
    static var pop: Animation { calm ? .easeOut(duration: 0.1) : .spring(response: 0.26, dampingFraction: 0.55) }
}
func haptic(_ p: NSHapticFeedbackManager.FeedbackPattern = .alignment) {
    if Prefs.shared.haptics { NSHapticFeedbackManager.defaultPerformer.perform(p, performanceTime: .now) }
}
func chime(_ name: String, always: Bool = false) { if Prefs.shared.sounds, always || !NightDesk.shared.quiet { NSSound(named: name)?.play() } }

/// App icons, looked up once.
enum Icons {
    private static var got: [String: NSImage] = [:]
    static func of(_ path: String) -> NSImage { if let i = got[path] { return i }; let i = NSWorkspace.shared.icon(forFile: path); i.size = NSSize(width: 64, height: 64); got[path] = i; return i }
}

// MARK: text

/// "58h 42m", "12m"
func span(_ s: Int) -> String { s >= 3600 ? "\(s / 3600)h \(s % 3600 / 60)m" : "\(max(1, s / 60))m" }
/// "1:04:09", "4:09"
func clock(_ s: Int) -> String { s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", max(0, s) / 60, max(0, s) % 60) }
func ago(_ d: Date) -> String {
    let s = Int(-d.timeIntervalSinceNow)
    return s < 60 ? "now" : s < 3600 ? "\(s / 60)m" : s < 86400 ? "\(s / 3600)h" : "\(s / 86400)d"
}
/// "Sat 12:30 PM", "today 6 PM"
func dayTime(_ d: Date?) -> String {
    guard let d else { return "Not started" }
    let r = Date(timeIntervalSince1970: (d.timeIntervalSince1970 / 60).rounded() * 60), f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = Calendar.current.component(.minute, from: r) == 0 ? "h a" : "h:mm a"
    let time = f.string(from: r); f.dateFormat = "EEE"
    let c = Calendar.current
    return (c.isDateInToday(r) ? "today" : c.isDateInTomorrow(r) ? "tomorrow" : f.string(from: r)) + " " + time
}
/// 1_790_000_000 -> "1.79B", 23_100_000 -> "23.1M", 4_200 -> "4.2K"
func shortCount(_ n: Int) -> String {
    let v = Double(n)
    func f(_ x: Double, _ s: String) -> String { (x >= 100 ? String(format: "%.0f", x) : x >= 10 ? String(format: "%.1f", x) : String(format: "%.2f", x)) + s }
    return v >= 1e9 ? f(v / 1e9, "B") : v >= 1e6 ? f(v / 1e6, "M") : v >= 1e3 ? f(v / 1e3, "K") : "\(n)"
}
func bytes(_ b: UInt64) -> String {
    let g = Double(b) / 1_073_741_824
    return g >= 1 ? String(format: "%.1f GB", g) : String(format: "%.0f MB", Double(b) / 1_048_576)
}

// MARK: running programs

/// Runs a program off the main thread, then hands its output back on the main thread.
func run(_ exe: String, _ args: [String], env extra: [String: String] = [:], input: String? = nil, timeout: Double = 30, dir: String? = nil, done: ((String, Int32) -> Void)? = nil) {
    DispatchQueue.global(qos: .userInitiated).async {
        let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        var e = ProcessInfo.processInfo.environment
        let h = Paths.home
        e["PATH"] = "\(h)/.local/node/current/bin:\(h)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        e["BLINKLINE_SHARE"] = Paths.share; extra.forEach { e[$0] = $1 }; p.environment = e
        p.currentDirectoryURL = URL(fileURLWithPath: dir ?? (Paths.exists(Paths.share) ? Paths.share : h))
        let out = Pipe(), inp = Pipe(); p.standardOutput = out; p.standardError = out; p.standardInput = inp
        do { try p.run() } catch { DispatchQueue.main.async { done?("Couldn't start \(exe).", -1) }; return }
        if let s = input, let d = s.data(using: .utf8) { try? inp.fileHandleForWriting.write(contentsOf: d) }
        try? inp.fileHandleForWriting.close()
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
        let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); stop.cancel()
        let s = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        DispatchQueue.main.async { done?(s, p.terminationStatus) }
    }
}
func sh(_ cmd: String, done: ((String, Int32) -> Void)? = nil) { run("/bin/zsh", ["-c", cmd], done: done) }

func notify(_ title: String, _ body: String) {
    let esc = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
    run("/usr/bin/osascript", ["-"], input: "display notification \"\(esc(body))\" with title \"\(esc(title))\" sound name \"Glass\"")
}
func copyText(_ s: String) {
    let pb = NSPasteboard.general; pb.clearContents(); pb.setString(s, forType: .string); ClipStore.shared.ignore = pb.changeCount
}
func every(_ s: Double, tolerance: Double? = nil, _ f: @escaping () -> Void) -> Timer {
    let t = Timer(timeInterval: s, repeats: true) { _ in f() }
    t.tolerance = tolerance ?? s * 0.2
    RunLoop.main.add(t, forMode: .common); return t
}
func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }

/// Calls back when a file grows or is replaced. No polling.
final class FileWatch {
    private var src: DispatchSourceFileSystemObject?
    private let path: String, hit: () -> Void
    init(_ p: String, _ f: @escaping () -> Void) { path = p; hit = f; arm() }
    private func arm() {
        src?.cancel(); src = nil
        let fd = Darwin.open(path, O_EVTONLY); guard fd >= 0 else { after(5) { [weak self] in self?.arm() }; return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename], queue: .main)
        s.setEventHandler { [weak self] in
            let gone = !s.data.intersection([.delete, .rename]).isEmpty
            self?.hit(); if gone { self?.arm() }
        }
        s.setCancelHandler { close(fd) }; s.resume(); src = s
    }
}

// MARK: global keys (no permission needed)

final class HotKeys {
    static let shared = HotKeys()
    private var acts: [UInt32: () -> Void] = [:], refs: [EventHotKeyRef?] = [], ready = false
    @discardableResult func add(_ key: Int, _ mods: Int, _ f: @escaping () -> Void) -> Bool {
        if !ready {
            ready = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, e, _ in
                var id = EventHotKeyID()
                GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                DispatchQueue.main.async { HotKeys.shared.acts[id.id]?() }
                return noErr
            }, 1, &spec, nil, nil)
        }
        var ref: EventHotKeyRef?; let id = UInt32(acts.count + 1)
        let ok = RegisterEventHotKey(UInt32(key), UInt32(mods), EventHotKeyID(signature: 0x4E544348, id: id), GetApplicationEventTarget(), 0, &ref) == noErr
        if ok { acts[id] = f; refs.append(ref) }
        return ok
    }
    private var spare: UInt32 = 1000
    /// A key taken only for a while, such as Esc during a task.
    func grab(_ key: Int, _ f: @escaping () -> Void) -> EventHotKeyRef? {
        spare += 1; let id = spare; var ref: EventHotKeyRef?
        guard RegisterEventHotKey(UInt32(key), 0, EventHotKeyID(signature: 0x4E544348, id: id), GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
        acts[id] = f; return ref
    }
    func release(_ r: EventHotKeyRef) { UnregisterEventHotKey(r) }
}
