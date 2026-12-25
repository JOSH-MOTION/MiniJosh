import AppKit
import Darwin

/// Reads live numbers from macOS. Only used from one background queue.
final class Sampler {
    private let host = mach_host_self()
    private var lastBusy: UInt64 = 0
    private var lastTotal: UInt64 = 0

    func snapshot() -> Snapshot {
        var s = Snapshot()
        s.cpu = cpu()
        s.memUsedPct = memory()
        s.pressure = pressure()
        s.swapMB = swap()
        s.apps = Core.group(Core.parsePS(run("/bin/ps", ["-Axww", "-o", "pid=,pcpu=,rss=,comm="])))
        s.awake = Core.screenKeepers(run("/usr/bin/pmset", ["-g", "assertions"]))
        return s
    }

    private func cpu() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { q in
                host_statistics(host, HOST_CPU_LOAD_INFO, q, &count)
            }
        }
        guard r == KERN_SUCCESS else { return 0 }
        let t = info.cpu_ticks   // user, system, idle, nice
        let busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3)
        let total = busy + UInt64(t.2)
        defer { lastBusy = busy; lastTotal = total }
        guard lastTotal > 0, total > lastTotal, busy >= lastBusy else { return 0 }
        return Double(busy - lastBusy) / Double(total - lastTotal) * 100
    }

    private func memory() -> Double {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &vm) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { q in
                host_statistics64(host, HOST_VM_INFO64, q, &count)
            }
        }
        guard r == KERN_SUCCESS else { return 0 }
        // Same sum Activity Monitor calls "Memory Used": apps + wired + compressed.
        let apps = Double(vm.internal_page_count) - Double(vm.purgeable_count)
        let pages = apps + Double(vm.wire_count) + Double(vm.compressor_page_count)
        let used = pages * Double(getpagesize())
        return min(100, max(0, used / Double(ProcessInfo.processInfo.physicalMemory) * 100))
    }

    private func pressure() -> Int {
        var v: Int32 = 1
        var size = MemoryLayout<Int32>.size
        let r = sysctlbyname("kern.memorystatus_vm_pressure_level", &v, &size, nil, 0)
        return r == 0 ? Int(v) : 1
    }

    private func swap() -> Double {
        var x = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        let r = sysctlbyname("vm.swapusage", &x, &size, nil, 0)
        return r == 0 ? Double(x.xsu_used) / 1_048_576 : 0
    }

    private func run(_ tool: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.environment = ["LC_ALL": "C"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}

func daysSinceRestart() -> Int {
    var t = timeval()
    var size = MemoryLayout<timeval>.size
    guard sysctlbyname("kern.boottime", &t, &size, nil, 0) == 0, t.tv_sec > 0 else { return 0 }
    return Int(Date().timeIntervalSince1970 - Double(t.tv_sec)) / 86400
}

/// One line a minute, on this Mac only. Used for the HDMI comparison.
final class History {
    let file: URL
    private var lines: [String] = []
    private let keep = 20_000      // about two weeks of being switched on

    init(folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = folder.appendingPathComponent("history.csv")
        if let t = try? String(contentsOf: file, encoding: .utf8) {
            lines = t.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("time,") }
        }
        lines = Array(lines.suffix(keep))
        write()
    }

    private func write() {
        let t = ([Core.logHeader] + lines).joined(separator: "\n") + "\n"
        try? t.write(to: file, atomically: true, encoding: .utf8)
    }

    func add(_ s: Snapshot) {
        let l = Core.logLine(s, time: Int(Date().timeIntervalSince1970))
        lines.append(l)
        if lines.count > keep + 1000 { lines = Array(lines.suffix(keep)); write(); return }
        guard let h = try? FileHandle(forWritingTo: file) else { write(); return }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: Data((l + "\n").utf8))
        try? h.close()
    }

    var text: String { lines.joined(separator: "\n") }
}
