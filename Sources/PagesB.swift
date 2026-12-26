// Pages, part two: Focus, Controls, Shelf, Notes with the teleprompter, Mac and Settings.
import AppKit
import SwiftUI
import Speech
import AVFoundation
import UniformTypeIdentifiers

// MARK: Focus

struct FocusPage: View {
    @ObservedObject private var f = FocusStore.shared
    @ObservedObject private var prefs = Prefs.shared
    var body: some View {
        VStack(spacing: 12) {
        HStack(spacing: 24) {
            Dial().frame(width: 186, height: 186).arrive(0)
            VStack(alignment: .leading, spacing: 13) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.active ? (f.resting ? "Take a break" : f.paused != nil ? "Paused" : "Stay with it") : "How long?").font(.system(size: 18, weight: .bold)).contentTransition(.opacity)
                    Text(f.active ? (f.end.map { "Ends at " + $0.formatted(date: .omitted, time: .shortened) } ?? "Press resume to go on") : "Turn the dial, or pick one").quiet(12.5)
                }
                HStack(spacing: 6) {
                    if f.active { Chip(f.paused == nil ? "Pause" : "Resume", icon: f.paused == nil ? "pause.fill" : "play.fill", on: true, tint: Color(hex: 0xE88A00)) { f.paused == nil ? f.pause() : f.resume() }; Chip("5 min", icon: "plus") { f.add(5) }; Chip("Stop", icon: "stop.fill") { f.stop() } }
                    else { ForEach([5, 15, 25, 45, 60], id: \.self) { m in Chip("\(m)", on: f.minutes == m, tint: Color(hex: 0xE88A00)) { haptic(); withAnimation(Move.tab) { f.minutes = m } } } }
                }
                if !f.active {
                    Button { f.start(f.minutes) } label: { HStack(spacing: 7) { Image(systemName: "play.fill").font(.system(size: 12)); Text("Start \(f.minutes) minutes").font(.system(size: 13.5, weight: .semibold)).contentTransition(.numericText()) }.foregroundStyle(.white).padding(.horizontal, 20).frame(height: 38).background(LinearGradient(colors: [Color(hex: 0xF08A00), Color(hex: 0xF2602E)], startPoint: .leading, endPoint: .trailing), in: Capsule()).shadow(color: Color(hex: 0xFF7A1A, 0.5), radius: 10, y: 3) }.buttonStyle(Press())
                }
                Toggle2("Repeat with breaks", "Focus, short break, focus again", f.cycle) { f.cycle = $0 }.frame(maxWidth: 290)
                Spacer(minLength: 0)
            }.padding(.top, 8).arrive(1)
            Spacer(minLength: 0)
            FocusWeek().frame(width: 104).arrive(2)
        }.frame(height: 196).padding(.horizontal, 8)
        HStack(spacing: 7) {
            Image(systemName: "cup.and.saucer.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.good)
            if f.resting, f.active { Text("On a break").font(.system(size: 13, weight: .semibold)); Chip("Skip it", on: true, tint: Color(hex: 0x2FA866)) { f.skip() } }
            else { Text("Take a break").font(.system(size: 13, weight: .semibold)).padding(.trailing, 4); ForEach([1, 5, 15], id: \.self) { m in Chip("\(m) min") { f.rest(m) } } }
            Spacer()
            Text("Dim the screen").quiet(12.5)
            Toggle2("", "", prefs.breakCover) { prefs.breakCover = $0 }.frame(width: 44).accessibilityLabel("Dim the screen during breaks")
        }.padding(.horizontal, 14).frame(height: 46).card(18).arrive(3)
        }
    }
}
/// Turn it like a kitchen timer. While running, it empties like liquid.
struct Dial: View {
    @ObservedObject private var f = FocusStore.shared
    @Local private var last = 0
    @Local private var slosh = 0.0
    private let warm = Color(hex: 0xFF9F0A)
    var body: some View {
        GeometryReader { g in
            let r = g.size.width / 2, tint = f.resting ? Color.good : warm
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let v = f.active ? f.share : Double(f.minutes) / 60
                ZStack {
                    Circle().fill(.primary.opacity(0.06)).padding(17)
                    if f.active { Liquid(level: v, phase: slosh).fill(LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.2)], startPoint: .top, endPoint: .bottom)).clipShape(Circle()).padding(17).animation(.linear(duration: 1), value: v) }
                    ForEach(0..<60, id: \.self) { i in
                        let on = Double(i) < v * 60 - 0.01, big = i % 5 == 0
                        Capsule().fill(on ? AnyShapeStyle(tint) : AnyShapeStyle(Color.primary.opacity(big ? 0.4 : 0.18))).frame(width: big ? 3 : 2, height: big ? 11 : 7).offset(y: -r + 7).rotationEffect(.degrees(Double(i) * 6))
                    }.animation(Move.soft, value: v)
                    if !f.active { Circle().fill(.white).frame(width: 15, height: 15).shadow(color: tint, radius: 6).offset(y: -r + 24).rotationEffect(.degrees(v * 360)).animation(Move.pop, value: v) }
                    VStack(spacing: 0) {
                        if f.active { Countdown(size: 34) } else { Text("\(f.minutes)").font(.system(size: 46, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText(value: Double(f.minutes))); Text("minutes").quiet() }
                    }
                }
            }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { e in
                guard !f.active else { return }
                NotchModel.shared.menuOpen = true
                var a = atan2(e.location.x - r, r - e.location.y) * 180 / .pi; if a < 0 { a += 360 }
                var m = max(1, Int((a / 6).rounded())); if f.minutes > 50 && m < 12 { m = 60 } else if f.minutes < 10 && m > 48 { m = 1 }
                if m != f.minutes { haptic(m % 5 == 0 ? .levelChange : .alignment); withAnimation(Move.pop) { f.minutes = m } }
            }.onEnded { _ in NotchModel.shared.menuOpen = false })
        }.onAppear { if !Move.calm { withAnimation(.linear(duration: 60)) { slosh = 90 } } }
    }
}
struct FocusWeek: View {
    @ObservedObject private var f = FocusStore.shared
    var body: some View {
        let cal = Calendar.current, fmt: DateFormatter = { let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = "yyyy-MM-dd"; return d }()
        let days = (0..<7).reversed().map { cal.date(byAdding: .day, value: -$0, to: Date())! }, vals = days.map { f.log[fmt.string(from: $0)] ?? 0 }, top = max(30, vals.max() ?? 0)
        VStack(alignment: .leading, spacing: 7) {
            Text("This week").font(.system(size: 12, weight: .semibold))
            HStack(alignment: .bottom, spacing: 5) { ForEach(Array(vals.enumerated()), id: \.offset) { i, v in
                VStack(spacing: 4) { RoundedRectangle(cornerRadius: 3.5).fill(.primary.opacity(0.1)).frame(height: 88).overlay(alignment: .bottom) { RoundedRectangle(cornerRadius: 3.5).fill(Color(hex: 0xFF9F0A).gradient).frame(height: v > 0 ? max(6, 88 * CGFloat(v) / CGFloat(top)) : 0) }; Text(days[i].formatted(.dateTime.weekday(.narrow))).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.primary.opacity(i == 6 ? 0.9 : 0.45)) }
            } }.frame(height: 106, alignment: .bottom)
            Text(vals.last! > 0 ? "\(span(vals.last! * 60)) today" : "Nothing yet today").quiet(11.5)
        }
    }
}

// MARK: Controls

struct ControlsPage: View {
    @ObservedObject private var s = ControlStore.shared
    var body: some View {
        VStack(spacing: 12) {
            PillRow(items: [Ctl.awake, .beast, .dark].filter { s.available.contains($0) }, width: 628, height: 52).arrive(0)
            LevelRow().arrive(1)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 14) {
                ForEach([Ctl.wifi, .mic, .low, .lock, .saver, .shot, .picker, .mirror, .read, .desk, .hidden, .trash].filter { s.available.contains($0) }) { CtlRound(c: $0, size: 48, label: true) }
            }.padding(.vertical, 13).card().arrive(2)
            if !s.swatches.isEmpty {
                HStack(spacing: 9) {
                    Text("Picked colors").quiet(); ForEach(s.swatches, id: \.self) { h in Swatch(hex: h) }; Spacer()
                }.padding(.horizontal, 14).frame(height: 42).card(18).arrive(3)
            }
        }.onAppear { s.refresh() }
    }
}
struct Swatch: View {
    let hex: String
    @Local private var hover = false
    var body: some View {
        Button { copyText(hex); ControlStore.shared.say("\(hex) copied") } label: {
            HStack(spacing: 5) { Circle().fill(Color(hex: Int(hex.dropFirst(), radix: 16) ?? 0)).overlay(Circle().stroke(.primary.opacity(0.25), lineWidth: 1)).frame(width: 21, height: 21); if hover { Text(hex).font(.system(size: 11, weight: .semibold, design: .monospaced)).fixedSize().transition(.opacity) } }
        }.buttonStyle(Press()).onHover { h in withAnimation(Move.tab) { hover = h } }.accessibilityLabel("Copy \(hex)")
    }
}

// MARK: Shelf

struct ShelfPage: View {
    @ObservedObject private var s = ShelfStore.shared
    @ObservedObject private var clip = ClipStore.shared
    @ObservedObject private var prefs = Prefs.shared
    var body: some View {
        VStack(spacing: 10) {
            if s.items.isEmpty {
                VStack(spacing: 8) { Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 28, weight: .semibold)).foregroundStyle(.primary.opacity(0.4)); Text("Drag anything up here").font(.system(size: 15, weight: .semibold)); Text("Files, images and text wait here until you need them in another app.").quiet() }
                    .frame(maxWidth: .infinity).frame(height: 138).overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.primary.opacity(0.18), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [7, 8]))).arrive(0)
            } else {
                HStack { Text(s.items.count == 1 ? "1 item" : "\(s.items.count) items").quiet(); Spacer(); Chip("AirDrop all", icon: "dot.radiowaves.left.and.right") { s.airdrop(s.items); NotchModel.shared.close() }; Chip("Clear", icon: "xmark") { s.clear() } }.arrive(0)
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) { ForEach(s.items) { ShelfCell(item: $0).transition(.scale(scale: 0.3).combined(with: .opacity)) } }
                }.frame(height: s.items.count > 6 ? 206 : 98).arrive(1)
                if let it = s.items.first(where: { $0.id == s.picked }) { actions(it).transition(.modifier(active: Haze(amount: 1, y: -10), identity: Haze(amount: 0, y: 0))) }
            }
            if prefs.clipboard {
                if !clip.items.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack { Text("Copied lately").font(.system(size: 12, weight: .semibold)); Spacer(); Chip("Clear") { clip.clear() } }
                        ForEach(clip.items.prefix(4), id: \.self) { t in Button { clip.use(t); ControlStore.shared.say("Copied") } label: { Text(t.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 12.5)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 11).frame(height: 30).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous)) }.buttonStyle(Press(scale: 0.98)) }
                    }.padding(12).card(18).arrive(2)
                }
            }
        }
    }
    /// Choices for the picked item open right here, inside the page.
    private func actions(_ it: ShelfItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(it.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
            HStack(spacing: 6) {
                Chip("Copy", icon: "doc.on.doc", on: true) { s.copy(it); ControlStore.shared.say("Copied") }
                if let u = it.url { Chip("AirDrop") { s.airdrop([it]); NotchModel.shared.close() }; Chip("Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]); NotchModel.shared.close() }; Chip("Open") { NSWorkspace.shared.open(u); NotchModel.shared.close() } }
                Rectangle().fill(.primary.opacity(0.15)).frame(width: 1, height: 18)
                ForEach(it.path == nil ? ["Explain", "Summarize", "Translate"] : ["Explain", "Get text", "Summarize"], id: \.self) { k in Chip(k, icon: k == "Explain" ? "sparkle" : nil) { s.ask(k, it) } }
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).card(18)
    }
}
struct ShelfCell: View {
    let item: ShelfItem
    @ObservedObject private var s = ShelfStore.shared
    @Local private var hover = false
    var body: some View {
        let on = s.picked == item.id
        VStack(spacing: 5) {
            Group {
                if let t = s.thumb(item) { Image(nsImage: t).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous)) }
                else { Text(item.text ?? "").font(.system(size: 9)).lineLimit(5).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
            }.frame(height: 56).frame(maxWidth: .infinity)
            Text(item.name).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.middle)
        }
        .padding(8).frame(height: 96).card(16, hover: hover, tint: on ? Color(hex: 0x3D9BFF) : nil).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? Color(hex: 0x3D9BFF) : .clear, lineWidth: 1.6))
        .overlay(alignment: .topTrailing) { if hover { Button { s.remove(item) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white).frame(width: 20, height: 20).background(Color(hex: 0x3A3A42), in: Circle()) }.buttonStyle(Press()).padding(4).transition(.scale.combined(with: .opacity)) } }
        .scaleEffect(hover ? 1.03 : 1).onHover { h in withAnimation(Move.pop) { hover = h } }
        .onTapGesture { haptic(); withAnimation(Move.tab) { s.picked = on ? nil : item.id } }
        .onDrag { item.url.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider(object: (item.text ?? "") as NSString) }
    }
}

// MARK: Notes and teleprompter

struct NotesPage: View {
    @ObservedObject private var n = NoteStore.shared
    @FocusState private var typing: Bool
    var body: some View {
        VStack(spacing: 10) {
            TextEditor(text: $n.text).font(.system(size: 14)).lineSpacing(3).scrollContentBackground(.hidden).focused($typing).takesKeys().onChange(of: typing) { _, t in if t { NotchModel.shared.host?.key() } }.padding(.horizontal, 9).padding(.vertical, 10).frame(height: 176)
                .overlay(alignment: .topLeading) { if n.text.isEmpty { Text("Write a note, or paste a script and read it like a teleprompter.").font(.system(size: 14)).foregroundStyle(.primary.opacity(0.42)).padding(.horizontal, 14).padding(.vertical, 10).allowsHitTesting(false) } }.card().arrive(0)
            HStack(spacing: 8) {
                Text(n.words == 0 ? "Saved as you type" : "\(n.words) words · about \(clock(Int(Double(n.words) / 2.5))) to read").quiet().contentTransition(.numericText()); Spacer()
                if !n.text.isEmpty { Chip("Copy", icon: "doc.on.doc") { copyText(n.text); ControlStore.shared.say("Copied") } }
                Chip("Paste", icon: "clipboard") { if let s = NSPasteboard.general.string(forType: .string) { n.append(s) } }
                Chip("Start teleprompter", icon: "play.fill", on: true, tint: Color(hex: 0xE0457F)) {
                    guard n.words > 0 else { ControlStore.shared.say("Write or paste a script first"); return }
                    NotchModel.shared.host?.key(); withAnimation(Move.open) { n.prompting = true }; after(1.4) { if n.prompting { n.playing = true } }
                }
            }.arrive(1)
        }.onDisappear { n.write() }
    }
}
/// The script scrolls right under the camera, so you look at the lens while reading.
struct PrompterView: View {
    @ObservedObject private var n = NoteStore.shared
    private final class Reel { var y = 0.0, last: Date?, height = 1.0, seen = 0 }
    @Local private var reel = Reel()
    private var camera: Bool { n.camera }
    var body: some View {
        VStack(spacing: 12) {
            TimelineView(.animation(paused: !n.playing)) { t in
                let y = advance(t.date)
                Text(n.text).font(.system(size: n.size, weight: .semibold, design: .rounded)).lineSpacing(n.size * 0.32).multilineTextAlignment(.center).frame(width: 520).fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { reel.height = $0 }
                    .offset(y: 34 - y).frame(width: 560, height: 196, alignment: .top).clipped()
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12), .init(color: .black, location: 0.5), .init(color: .black.opacity(0.15), location: 1)], startPoint: .top, endPoint: .bottom))
            .background { if camera { CameraView().opacity(0.4).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)).frame(width: 628).transition(.opacity) } }
            .contentShape(Rectangle()).onTapGesture { n.playing.toggle() }
            HStack(spacing: 10) {
                RoundButton(icon: n.playing ? "pause.fill" : "play.fill", on: true, tint: Color(hex: 0xE0457F), size: 36, label: nil, says: n.playing ? "Pause" : "Play") { n.playing.toggle() }
                RoundButton(icon: "backward.end.fill", on: false, tint: .gray, size: 36, label: nil, says: "Back to the start") { n.rewind += 1 }
                RoundButton(icon: "video.fill", on: camera, tint: Color(hex: 0x3D9BFF), size: 36, label: nil, says: "Camera") { Camera.ask { ok in withAnimation(Move.soft) { n.camera = ok && !n.camera } } }
                FatSlider(icon: "hare.fill", value: (n.speed - 8) / 112, tint: Color(hex: 0xF4F4F7), label: "Speed", set: { n.speed = 8 + $0 * 112 }, tap: {})
                FatSlider(icon: "textformat.size", value: (n.size - 16) / 32, tint: Color(hex: 0xF4F4F7), label: "Text size", set: { n.size = 16 + $0 * 32 }, tap: {})
                Chip("Done", icon: "xmark") { withAnimation(Move.open) { n.prompting = false; n.playing = false; n.camera = false } }
            }
        }
    }
    private func advance(_ now: Date) -> Double {
        if reel.seen != n.rewind { reel.seen = n.rewind; reel.y = 0 }
        if n.playing, let l = reel.last { reel.y = min(reel.height, reel.y + n.speed * min(0.1, now.timeIntervalSince(l))) }
        reel.last = n.playing ? now : nil
        if n.playing, reel.y >= reel.height { DispatchQueue.main.async { n.playing = false } }
        return reel.y
    }
}

// MARK: mirror

enum Camera {
    static func ask(_ f: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { if !ok { ControlStore.shared.say("Turn on the Camera for this app in System Settings") }; f(ok) } }
    }
}
/// Live camera picture, flipped like a real mirror. Nothing is recorded.
struct CameraView: NSViewRepresentable {
    final class V: NSView {
        let session = AVCaptureSession(); private let q = DispatchQueue(label: "blinkline.camera")
        override init(frame f: NSRect) {
            super.init(frame: f); wantsLayer = true
            guard let d = AVCaptureDevice.default(for: .video), let i = try? AVCaptureDeviceInput(device: d), session.canAddInput(i) else { return }
            session.addInput(i); let l = AVCaptureVideoPreviewLayer(session: session); l.videoGravity = .resizeAspectFill
            if let c = l.connection, c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = true }
            layer = l; q.async { [session] in session.startRunning() }
        }
        required init?(coder: NSCoder) { fatalError() }
        func stop() { q.async { [session] in session.stopRunning() } }
    }
    func makeNSView(context: Context) -> V { V(frame: .zero) }
    func updateNSView(_ v: V, context: Context) {}
    static func dismantleNSView(_ v: V, coordinator: ()) { v.stop() }
}
struct MirrorPage: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            CameraView().frame(height: 340).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            HStack { Text("Only you can see this").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 12).frame(height: 28).background(.black.opacity(0.5), in: Capsule()); Spacer(); Chip("Done", icon: "xmark", on: true) { withAnimation(Move.open) { NotchModel.shared.mirror = false } } }.padding(12)
        }
    }
}

// MARK: Mac

struct MacPage: View {
    @ObservedObject private var h = Health.shared
    @ObservedObject private var b = Battery.shared
    @Local private var arm: String? = nil
    var body: some View {
        let v = h.verdict
        VStack(spacing: 10) {
            HStack(spacing: 11) { Image(systemName: v.2).font(.system(size: 17, weight: .semibold)).foregroundStyle(v.1); Text(h.cpuLine.isEmpty ? "Checking your Mac" : v.0).font(.system(size: 13, weight: .semibold)).lineLimit(1).contentTransition(.opacity); Spacer(minLength: 0) }.padding(.horizontal, 15).frame(height: 44).card(18, tint: v.1).arrive(0)
            HStack(spacing: 10) {
                tile("Processor", "\(Int(h.cpu * 100))%", h.fan > 0 ? "Fan \(h.fan) rpm" : "", h.cpuLine, Color(hex: 0x3D9BFF), 1)
                tile("Memory", "\(Int(h.mem * 100))%", h.swap > 50 << 20 ? "\(bytes(h.swap)) on disk" : "of \(bytes(h.ram))", h.memLine, h.mem > 0.8 ? .amber : Color(hex: 0x8C7BFF), 1)
                tile("Network", rate(h.down), "up \(rate(h.up))", h.netLine, Color(hex: 0x34C7A5), nil)
                tile(b.present ? "Battery" : "Disk", b.present ? "\(b.level)%" : "\(Int(h.disk * 100))%", b.present ? (b.charging ? (b.minutes.map { "Full in \(span($0 * 60))" } ?? "Plugged in") : b.minutes.map { "\(span($0 * 60)) left" } ?? "On battery") : "\(bytes(h.diskFree)) free", [], b.level <= 20 && !b.charging ? .hot : .good, 1, fill: b.present ? Double(b.level) / 100 : h.disk)
            }.arrive(1)
            VStack(spacing: 2) {
                HStack { Text("Using the most memory").font(.system(size: 12, weight: .semibold)); Spacer(); Text("\(bytes(h.diskFree)) of disk free").quiet(11.5) }.padding(.bottom, 4)
                let top = Double(h.apps.first?.mem ?? 1)
                ForEach(h.apps.prefix(5)) { a in row(a, top) }
                if h.apps.isEmpty { Color.clear.frame(height: 150) }
            }.padding(.horizontal, 14).padding(.vertical, 11).card().arrive(2)
        }.onAppear { h.begin() }.onDisappear { h.end() }
    }
    private func rate(_ b: Double) -> String { b >= 1_000_000 ? String(format: "%.1f MB/s", b / 1_000_000) : "\(Int(b / 1000)) KB/s" }
    private func tile(_ t: String, _ v: String, _ s: String, _ line: [Double], _ c: Color, _ top: Double?, fill: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) { Text(t).quiet(11.5); Text(v).font(.system(size: 19, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).contentTransition(.numericText()); Text(s.isEmpty ? " " : s).quiet(11).lineLimit(1) }
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 30).frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .bottom) { if let fill { Liquid(level: fill, phase: 1).fill(c.opacity(0.28).gradient).frame(maxHeight: .infinity) } else { Spark(values: line, color: c, top: top).frame(height: 32) } }.card(18)
    }
    private func row(_ a: AppLoad, _ top: Double) -> some View {
        HStack(spacing: 10) {
            Group { if a.path.isEmpty { Image(systemName: "terminal.fill").font(.system(size: 13)).foregroundStyle(.primary.opacity(0.6)) } else { Image(nsImage: Icons.of(a.path)).resizable() } }.frame(width: 21, height: 21)
            Text(a.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1).frame(width: 146, alignment: .leading)
            GeometryReader { g in Capsule().fill(.primary.opacity(0.1)).overlay(alignment: .leading) { Capsule().fill(Color(hex: 0x8C7BFF).gradient).frame(width: max(5, g.size.width * Double(a.mem) / top)) } }.frame(height: 6)
            Text(bytes(a.mem)).font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit().frame(width: 60, alignment: .trailing)
            Text(a.cpu > 0.005 ? "\(Int((a.cpu * 100).rounded()))% cpu" : "").quiet(11).monospacedDigit().frame(width: 58, alignment: .trailing)
            // Quitting is polite: the app can still ask to save. A second click confirms.
            if a.canQuit {
                Chip(arm == a.id ? "Sure?" : "Quit", on: arm == a.id, tint: .hot) { if arm == a.id { NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == a.path }.forEach { $0.terminate() }; arm = nil } else { withAnimation(Move.pop) { arm = a.id }; after(3) { if arm == a.id { withAnimation { arm = nil } } } } }.frame(width: 58, alignment: .trailing)
            } else { Color.clear.frame(width: 58, height: 1) }
        }.frame(height: 30)
    }
}

// MARK: Settings

struct SettingsPage: View {
    @ObservedObject private var p = Prefs.shared
    @ObservedObject private var cards = CardsControl.shared
    @ObservedObject private var notices = NoticeStore.shared
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 7) { Text("Material").quiet(); Segments(items: Look.offered.map { ($0, $0.rawValue) }, pick: $p.look) }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 7) { Text("Colors").quiet(); Segments(items: Tone.allCases.map { ($0, $0.rawValue) }, pick: Binding(get: { p.tone }, set: { p.tone = $0; NotchModel.shared.host?.apply() })) }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 7) { Text("Opens").quiet(); Segments(items: [(0.0, "Fast"), (0.08, "Normal"), (0.3, "Slow")], pick: $p.hoverDelay) }
            }.padding(.horizontal, 14).padding(.vertical, 11).card().arrive(0)
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 3) {
                    Toggle2("Eyes", "They follow you and show the mood", p.buddy) { p.buddy = $0 }
                    Toggle2("Glow", "Soft moving light in the panel", p.glow) { p.glow = $0 }
                    Toggle2("Sounds", "", p.sounds) { p.sounds = $0 }
                    Toggle2("Trackpad taps", "", p.haptics) { p.haptics = $0 }
                    Toggle2("Reopen on the last page", "", p.rememberTab) { p.rememberTab = $0 }
                }.padding(.horizontal, 14).padding(.vertical, 9).card()
                VStack(spacing: 3) {
                    if AccountStore.shared.on { Toggle2("Show Claude chats", "When one needs you or is done", p.peekChats) { p.peekChats = $0 } } else { LoginToggle() }
                    Toggle2("Show music", "Small view while something plays", p.peekMusic) { p.peekMusic = $0; Live.shared.changed() }
                    Toggle2("Show charger and speakers", "", p.peekMac) { p.peekMac = $0 }
                    Toggle2("Keep a clipboard history", "", p.clipboard) { p.clipboard = $0; ClipStore.shared.sync() }
                    Toggle2("Use over full screen apps", "", p.fullScreen) { p.fullScreen = $0; NotchModel.shared.host?.apply() }
                }.padding(.horizontal, 14).padding(.vertical, 9).card()
            }.fixedSize(horizontal: false, vertical: true).arrive(1)
            HStack(spacing: 6) {
                Text("Home shows").quiet(); Spacer(minLength: 4)
                ForEach(HomeCard.possible) { c in Chip(c.rawValue, on: c.on) { haptic(); withAnimation(Move.pop) { c.set(!c.on) } } }
            }.padding(.horizontal, 14).frame(height: 46).card(18).arrive(2)
            VStack(spacing: 5) {
                Toggle2("Show every app's notifications in Blinkline", notices.on && !notices.allowed ? "Waiting for macOS: allow \(Paths.appName) under Privacy & Security, Accessibility" : "Alerts that need an answer stay on the right. macOS asks for Accessibility once.", notices.on) { notices.set($0) }
                if AccountStore.shared.on { LoginToggle() }
            }.padding(.horizontal, 14).padding(.vertical, 7).card(18, tint: notices.on && !notices.allowed ? .amber : nil).arrive(2)
            HStack(spacing: 7) {
                Chip("Accounts", icon: "person.2.fill") { SetupStore.shared.begin(.claude, single: true) }
                Chip("Pages", icon: "square.grid.2x2.fill") { SetupStore.shared.begin(.pages, single: true) }
                if AccountStore.shared.on { Chip("Widgets", icon: "rectangle.on.rectangle", on: !cards.hidden) { cards.toggle() } }
                Spacer(); Text("Control Option N opens it").quiet(11.5).lineLimit(1).fixedSize(); Spacer()
                Chip("Quit", icon: "power") { NightDesk.shared.quit(); NSApp.terminate(nil) }
            }.arrive(3)
        }
    }
}

// MARK: voice

final class VoiceStore: ObservableObject {
    static let shared = VoiceStore()
    @Published private(set) var on = false
    private var engine: AVAudioEngine?, request: SFSpeechAudioBufferRecognitionRequest?, task: SFSpeechRecognitionTask?, silence: DispatchWorkItem?
    func toggle() {
        if on { finish(); return }
        // macOS closes an app at once if it asks for speech without saying why, so make sure the reason is there.
        guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else { ControlStore.shared.say("Voice only works in the installed app"); return }
        SFSpeechRecognizer.requestAuthorization { st in DispatchQueue.main.async {
            guard st == .authorized else { ControlStore.shared.say("Turn on Speech Recognition for this app in System Settings"); return }
            AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { ok ? self.begin() : ControlStore.shared.say("Turn on the Microphone for this app in System Settings") } }
        } }
    }
    private func begin() {
        guard let rec = SFSpeechRecognizer(), rec.isAvailable else { ControlStore.shared.say("Speech recognition isn't available right now"); return }
        let e = AVAudioEngine(), r = SFSpeechAudioBufferRecognitionRequest(); r.shouldReportPartialResults = true
        let input = e.inputNode; input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { b, _ in r.append(b) }
        do { e.prepare(); try e.start() } catch { ControlStore.shared.say("Couldn't start the microphone"); return }
        engine = e; request = r; AskStore.shared.text = ""; NotchModel.shared.menuOpen = true; withAnimation(Move.pop) { on = true }
        task = rec.recognitionTask(with: r) { [weak self] res, err in DispatchQueue.main.async {
            guard let self, self.on else { return }
            if let res { AskStore.shared.text = res.bestTranscription.formattedString }
            if err != nil || res?.isFinal == true { self.finish(); return }; self.wait(1.8)
        } }
        wait(8)
    }
    private func wait(_ s: Double) { silence?.cancel(); let w = DispatchWorkItem { [weak self] in self?.finish() }; silence = w; DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w) }
    private func finish() {
        guard let e = engine else { return }
        silence?.cancel(); e.stop(); e.inputNode.removeTap(onBus: 0); request?.endAudio(); task?.cancel(); engine = nil; request = nil; task = nil
        NotchModel.shared.menuOpen = false; withAnimation(Move.pop) { on = false }; AskStore.shared.submit()
    }
}
