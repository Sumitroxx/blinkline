// System: volume, brightness, battery, audio devices, and how the Mac is doing.
import AppKit
import SwiftUI
import CoreAudio
import AudioToolbox
import IOKit.ps

// MARK: volume and brightness

final class Levels: ObservableObject {
    static let shared = Levels()
    @Published private(set) var volume = 0.5
    @Published private(set) var muted = false
    @Published private(set) var brightness = 0.5
    @Published private(set) var device = ""
    var onDevice: ((String) -> Void)?
    private var mine = Date.distantPast, hooked: AudioDeviceID = 0

    private let ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private typealias GetB = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetB = @convention(c) (UInt32, Float) -> Int32
    private var display: UInt32 {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8); var n: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &n); return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }
    private func addr(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private var output: AudioDeviceID {
        var id = AudioDeviceID(0), size = UInt32(4), a = addr(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id); return id
    }
    private func name(_ id: AudioDeviceID) -> String {
        var s: Unmanaged<CFString>?, size = UInt32(8), a = addr(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &s) == noErr, let s else { return "" }
        return s.takeRetainedValue() as String
    }
    func start() {
        read(); device = name(output); hook()
        var a = addr(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [weak self] _, _ in
            guard let self else { return }
            self.hook(); self.read(); let n = self.name(self.output)
            if n != self.device { self.device = n; self.mine = Date(); self.onDevice?(n) }
        }
    }
    /// macOS tells us when the volume changes, so nothing has to keep checking.
    private func hook() {
        let id = output; guard id != hooked else { return }; hooked = id
        for s in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var a = addr(s)
            AudioObjectAddPropertyListenerBlock(id, &a, .main) { [weak self] _, _ in
                guard let self, self.hooked == id else { return }
                if Date().timeIntervalSince(self.mine) > 0.3 { self.read() }
            }
        }
    }
    func read() {
        var v = Float32(0), m = UInt32(0), size = UInt32(4), a = addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        AudioObjectGetPropertyData(output, &a, 0, nil, &size, &v)
        a = addr(kAudioDevicePropertyMute); size = 4; AudioObjectGetPropertyData(output, &a, 0, nil, &size, &m)
        if abs(volume - Double(v)) > 0.001 { volume = Double(v) }
        if muted != (m != 0) { muted = m != 0 }
        if let p = dlsym(ds, "DisplayServicesGetBrightness") {
            var b: Float = 0.5; _ = unsafeBitCast(p, to: GetB.self)(display, &b)
            if abs(brightness - Double(b)) > 0.004 { brightness = Double(b) }
        }
    }
    func setVolume(_ x: Double) {
        mine = Date(); volume = max(0, min(1, x))
        var v = Float32(volume), a = addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        AudioObjectSetPropertyData(output, &a, 0, nil, 4, &v); if v > 0, muted { setMuted(false) }
    }
    func setMuted(_ on: Bool) {
        mine = Date(); muted = on
        var m = UInt32(on ? 1 : 0), a = addr(kAudioDevicePropertyMute); AudioObjectSetPropertyData(output, &a, 0, nil, 4, &m)
    }
    func setBrightness(_ x: Double) {
        brightness = max(0, min(1, x))
        if let p = dlsym(ds, "DisplayServicesSetBrightness") { _ = unsafeBitCast(p, to: SetB.self)(display, Float(brightness)) }
    }
}

// MARK: battery

final class Battery: ObservableObject {
    static let shared = Battery()
    @Published private(set) var level = 100
    @Published private(set) var charging = false      // on the charger
    @Published private(set) var minutes: Int? = nil    // to empty, or to full
    @Published private(set) var present = false
    var onPlug: ((Bool) -> Void)?, onLow: ((Int) -> Void)?
    private var source: CFRunLoopSource?, warned = 101
    func start() {
        read(first: true)
        source = IOPSNotificationCreateRunLoopSource({ _ in DispatchQueue.main.async { Battery.shared.read(first: false) } }, nil)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }
    private func read(first: Bool) {
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue(), list = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
        for s in list {
            guard let d = IOPSGetPowerSourceDescription(blob, s)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            present = true; level = d[kIOPSCurrentCapacityKey] as? Int ?? level
            let plug = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let m = d[plug ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1; minutes = m > 0 ? m : nil
            if plug != charging { charging = plug; if !first { onPlug?(plug) } }
            if plug { warned = 101 }
            else if !first { for t in [10, 20] where level <= t && warned > t { warned = t; onLow?(level); break } }
        }
    }
}

// MARK: Mac health (only measured while its page is open)

struct AppLoad: Identifiable, Equatable { let id: String; var name: String, path: String, mem: UInt64, cpu: Double, count: Int, canQuit = false }

final class Health: ObservableObject {
    static let shared = Health()
    @Published private(set) var cpu = 0.0
    @Published private(set) var mem = 0.0
    @Published private(set) var down = 0.0
    @Published private(set) var up = 0.0
    @Published private(set) var disk = 0.0
    @Published private(set) var memUsed: UInt64 = 0
    @Published private(set) var swap: UInt64 = 0
    @Published private(set) var diskFree: UInt64 = 0
    @Published private(set) var cpuLine: [Double] = []
    @Published private(set) var memLine: [Double] = []
    @Published private(set) var netLine: [Double] = []
    @Published private(set) var apps: [AppLoad] = []
    @Published private(set) var fan = 0
    let ram = ProcessInfo.processInfo.physicalMemory
    private var timer: Timer?, users = 0
    private var ticks: (Double, Double) = (0, 0), net: (UInt64, UInt64) = (0, 0), at = Date(), spent: [Int32: UInt64] = [:]
    private let queue = DispatchQueue(label: "blinkline.health", qos: .utility)
    private let base: Double = { var t = mach_timebase_info(); mach_timebase_info(&t); return Double(t.numer) / Double(t.denom) / 1e9 }()

    func begin() { users += 1; guard timer == nil else { return }; sample(); timer = every(2) { [weak self] in self?.sample() } }
    func end() { users = max(0, users - 1); if users == 0 { timer?.invalidate(); timer = nil } }

    /// One plain sentence about what matters most.
    var verdict: (String, Color, String) {
        let big = apps.first.map { "\($0.name) is using the most: \(bytes($0.mem))." } ?? ""
        if swap > ram || mem > 0.92 { return ("Memory is very full, so everything feels slow. " + big, .hot, "exclamationmark.triangle.fill") }
        if cpu > 0.85 { return ("The processor is working flat out. " + (apps.max { $0.cpu < $1.cpu }.map { "Busiest: \($0.name)." } ?? ""), .hot, "flame.fill") }
        if swap > ram / 4 || mem > 0.8 { return ("Memory is getting tight. " + big, .amber, "gauge.with.dots.needle.67percent") }
        if disk > 0.93 { return ("The disk is nearly full: \(bytes(diskFree)) left.", .amber, "internaldrive.fill") }
        return ("Your Mac is running well.", .good, "checkmark.seal.fill")
    }
    private func sample() {
        queue.async { [self] in
            // processor
            var info = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / 4)
            _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) } }
            let t = info.cpu_ticks, idle = Double(t.2), all = Double(t.0) + Double(t.1) + Double(t.2) + Double(t.3)
            let c = all > ticks.1 && ticks.1 > 0 ? 1 - (idle - ticks.0) / (all - ticks.1) : cpu; ticks = (idle, all)
            // memory
            var vm = vm_statistics64(), k = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / 4)
            _ = withUnsafeMutablePointer(to: &vm) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(k)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &k) } }
            let page = UInt64(vm_kernel_page_size)
            let used = (UInt64(vm.internal_page_count) - min(UInt64(vm.internal_page_count), UInt64(vm.purgeable_count)) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)) * page
            var sw = xsw_usage(), sz = MemoryLayout<xsw_usage>.size; sysctlbyname("vm.swapusage", &sw, &sz, nil, 0)
            // network
            var i: UInt64 = 0, o: UInt64 = 0, p: UnsafeMutablePointer<ifaddrs>?
            if getifaddrs(&p) == 0 {
                var q = p
                while let x = q { if x.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), String(cString: x.pointee.ifa_name).hasPrefix("en"), let d = x.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) { i += UInt64(d.pointee.ifi_ibytes); o += UInt64(d.pointee.ifi_obytes) }; q = x.pointee.ifa_next }
                freeifaddrs(p)
            }
            let dt = max(0.5, Date().timeIntervalSince(at)); at = Date()
            let dn = net.0 > 0 && i >= net.0 ? Double(i - net.0) / dt : 0, un = net.1 > 0 && o >= net.1 ? Double(o - net.1) / dt : 0; net = (i, o)
            // disk
            let v = try? URL(fileURLWithPath: Paths.home).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
            let free = UInt64(max(0, v?.volumeAvailableCapacityForImportantUsage ?? 0)), total = Double(v?.volumeTotalCapacity ?? 1)
            let load = topApps(dt)
            let rpm = (FileManager.default.contents(atPath: Paths.state + "/beastmode.json").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["rpm"] as? Int ?? 0
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 0.6)) {
                    self.cpu = max(0, min(1, c)); self.memUsed = used; self.mem = min(1, Double(used) / Double(self.ram)); self.swap = sw.xsu_used
                    self.down = dn; self.up = un; self.diskFree = free; self.disk = 1 - Double(free) / total; self.fan = rpm
                    func push(_ a: inout [Double], _ x: Double) { a.append(x); if a.count > 40 { a.removeFirst(a.count - 40) } }
                    push(&self.cpuLine, self.cpu); push(&self.memLine, self.mem); push(&self.netLine, dn + un)
                    if self.apps != load { self.apps = load }
                }
            }
        }
    }
    /// Memory and processor use added up per app, helpers included.
    private func topApps(_ dt: Double) -> [AppLoad] {
        var pids = [Int32](repeating: 0, count: 4096); let n = Int(proc_listallpids(&pids, Int32(pids.count * 4)))
        var by: [String: AppLoad] = [:], now: [Int32: UInt64] = [:]; var buf = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(max(0, n)) where pid > 0 {
            var r = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
            guard ok == 0, proc_pidpath(pid, &buf, 4096) > 0 else { continue }
            let path = String(cString: buf), cpu = r.ri_user_time + r.ri_system_time; now[pid] = cpu
            var key = path, name = (path as NSString).lastPathComponent
            if path.contains("/claude-code") { key = "claude-code"; name = "Claude Code" }
            else if let e = path.range(of: ".app/") { key = String(path[..<e.lowerBound]) + ".app"; name = String((key as NSString).lastPathComponent.dropLast(4)) }
            else if path.contains("com.apple.WebKit") { key = "webkit"; name = "Web pages (Safari)" }
            else if name == "node" || name.hasPrefix("python") || name == "ffmpeg" { key = name }
            var a = by[key] ?? AppLoad(id: key, name: name, path: key.hasSuffix(".app") ? key : "", mem: 0, cpu: 0, count: 0)
            a.mem += r.ri_phys_footprint; a.count += 1
            if let old = spent[pid], cpu > old { a.cpu += Double(cpu - old) * base / dt }
            by[key] = a
        }
        spent = now
        let regular = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != "com.apple.finder" }.compactMap { $0.bundleURL?.path })
        return by.values.sorted { $0.mem > $1.mem }.prefix(6).map { var a = $0; a.canQuit = regular.contains(a.path); if a.name.hasPrefix("com.apple.") { a.name = String(a.name.split(separator: ".").last ?? "System") }; return a }
    }
}
