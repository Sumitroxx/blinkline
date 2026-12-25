// Line: is there an internet connection? Without one the helper says so at once instead of thinking forever.
import Foundation
import Network

enum Line {
    private static let watch = NWPathMonitor(), queue = DispatchQueue(label: "blinkline.line"); private static let lock = NSLock(); private static var ok = true, on = false
    static func start() { guard !on else { return }; on = true; watch.pathUpdateHandler = { p in lock.lock(); ok = p.status == .satisfied; lock.unlock() }; watch.start(queue: queue) }
    static var up: Bool { lock.lock(); defer { lock.unlock() }; return ok }
    /// The Mac is short of memory. Then another Claude process would slow everything down even more.
    static var tight: Bool { var v: Int32 = 1, n = MemoryLayout<Int32>.size; return sysctlbyname("kern.memorystatus_vm_pressure_level", &v, &n, nil, 0) == 0 && v > 1 }
}
