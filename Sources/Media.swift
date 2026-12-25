// Media: Now Playing from any app, its artwork and the colours in it.
import AppKit
import SwiftUI

struct NowPlaying: Equatable {
    var title = "", artist = "", app = "", rate = 0.0, elapsed = 0.0, duration = 0.0, ts = 0.0, art = "", artId = ""
    var playing: Bool { rate > 0 && !title.isEmpty }
    var position: Double { max(0, min(duration > 0 ? duration : .infinity, elapsed + (rate > 0 && ts > 0 ? (Date().timeIntervalSince1970 - ts) * rate : 0))) }
}

/// Reads Now Playing through a small helper that runs inside Apple's /usr/bin/perl,
/// because macOS only gives Now Playing to Apple-signed programs.
final class MediaStore: ObservableObject {
    static let shared = MediaStore()
    @Published private(set) var now = NowPlaying()
    @Published private(set) var art: NSImage? = nil
    @Published private(set) var tint = hexNS(0x8E8E9A)
    @Published private(set) var tint2 = hexNS(0x5A5A66)
    var onTrack: ((NowPlaying) -> Void)?
    private var proc: Process?, input: FileHandle?, buffer = Data(), artId = ""
    private let helper = Paths.share + "/blinkline-media.dylib"
    var has: Bool { !now.title.isEmpty }

    func start() {
        guard proc == nil, Paths.exists(helper), ProcessInfo.processInfo.environment["BLINKLINE_NOMEDIA"] == nil else { return }
        let p = Process(), out = Pipe(), inp = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = ["-e", "use DynaLoader; DynaLoader::dl_load_file($ARGV[0], 0); sleep 86400 while 1", helper]
        p.environment = ["USAGECARD_MEDIA": "1", "HOME": Paths.home, "BLINKLINE_SHARE": Paths.share]
        p.standardOutput = out; p.standardInput = inp; p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.feed(d) }
        }
        p.terminationHandler = { [weak self] _ in after(5) { self?.proc = nil; self?.start() } }
        do { try p.run(); proc = p; input = inp.fileHandleForWriting } catch {}
    }
    private func feed(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 10) {
            let line = buffer.subdata(in: buffer.startIndex..<nl); buffer.removeSubrange(buffer.startIndex...nl)
            guard let j = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            func n(_ k: String) -> Double { (j[k] as? NSNumber)?.doubleValue ?? 0 }
            func s(_ k: String) -> String { j[k] as? String ?? "" }
            take(NowPlaying(title: s("title"), artist: s("artist"), app: s("app"), rate: n("rate"), elapsed: n("elapsed"), duration: n("duration"), ts: n("ts"), art: s("art"), artId: s("artId")))
        }
    }
    private func take(_ n: NowPlaying) {
        guard n != now else { return }
        let fresh = n.title != now.title && n.playing
        withAnimation(Move.soft) { now = n }
        if n.artId != artId || (art == nil) != n.art.isEmpty { artId = n.artId; loadArt(n) }
        if fresh { onTrack?(n) }
    }
    private func loadArt(_ n: NowPlaying) {
        guard !n.art.isEmpty else { withAnimation(Move.soft) { art = nil; tint = hexNS(0x8E8E9A); tint2 = hexNS(0x5A5A66) }; return }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let d = FileManager.default.contents(atPath: n.art), let img = NSImage(data: d) else { return }
            let c = MediaStore.colors(img)
            DispatchQueue.main.async { withAnimation(Move.soft) { self.art = img; self.tint = c.0; self.tint2 = c.1 } }
        }
    }
    /// The two strongest colours in the artwork, kept bright enough to glow on black.
    static func colors(_ img: NSImage) -> (NSColor, NSColor) {
        let n = 20; var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let g = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (hexNS(0x8E8E9A), hexNS(0x5A5A66)) }
        g.interpolationQuality = .medium; g.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var bins = [Int: (w: CGFloat, h: CGFloat, s: CGFloat, b: CGFloat)]()
        for i in 0..<(n * n) {
            let c = NSColor(srgbRed: CGFloat(px[i * 4]) / 255, green: CGFloat(px[i * 4 + 1]) / 255, blue: CGFloat(px[i * 4 + 2]) / 255, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            let w = s * s * b + 0.002, k = Int(h * 12) % 12, o = bins[k] ?? (0, 0, 0, 0)
            bins[k] = (o.w + w, o.h + h * w, o.s + s * w, o.b + b * w)
        }
        let top = bins.values.sorted { $0.w > $1.w }.prefix(2).map { x in NSColor(hue: x.h / x.w, saturation: min(0.85, x.s / x.w), brightness: max(0.72, x.b / x.w), alpha: 1) }
        return (top.first ?? hexNS(0x8E8E9A), top.count > 1 ? top[1] : top.first ?? hexNS(0x5A5A66))
    }
    func send(_ c: String) {
        if c == "toggle" { let p = now.position; now.elapsed = p; now.rate = now.rate > 0 ? 0 : 1; now.ts = Date().timeIntervalSince1970 }   // feels instant
        try? input?.write(contentsOf: Data((c + "\n").utf8))
    }
    func seek(_ s: Double) { now.elapsed = s; now.ts = Date().timeIntervalSince1970; send("seek \(Int(s))") }
    var icon: NSImage? {
        guard !now.app.isEmpty, let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: now.app) else { return nil }
        return Icons.of(u.path)
    }
    var appName: String { NSWorkspace.shared.urlForApplication(withBundleIdentifier: now.app).map { $0.deletingPathExtension().lastPathComponent } ?? "" }

    /// Brings back the exact place it is playing: the browser tab (matched by title), or the app.
    func openSource() {
        let app = now.app; guard !app.isEmpty else { return }
        let browsers = ["com.brave.Browser": "Brave Browser", "com.google.Chrome": "Google Chrome", "com.microsoft.edgemac": "Microsoft Edge",
                        "company.thebrowser.Browser": "Arc", "com.vivaldi.Vivaldi": "Vivaldi", "com.operasoftware.Opera": "Opera"]
        let key = String(now.title.prefix(40)).replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
        let front = { _ = NSRunningApplication.runningApplications(withBundleIdentifier: app).first?.activate() }
        let script: String
        if let name = browsers[app] {
            script = "tell application \"\(name)\"\nrepeat with w in windows\nset i to 0\nrepeat with t in tabs of w\nset i to i + 1\nif title of t contains \"\(key)\" then\nset active tab index of w to i\nset index of w to 1\nactivate\nreturn \"ok\"\nend if\nend repeat\nend repeat\nend tell"
        } else if app == "com.apple.Safari" {
            script = "tell application \"Safari\"\nrepeat with w in windows\nrepeat with t in tabs of w\nif name of t contains \"\(key)\" then\nset current tab of w to t\nset index of w to 1\nactivate\nreturn \"ok\"\nend if\nend repeat\nend repeat\nend tell"
        } else { front(); return }
        run("/usr/bin/osascript", ["-e", script], timeout: 8) { out, _ in if !out.contains("ok") { front() } }
    }
}
