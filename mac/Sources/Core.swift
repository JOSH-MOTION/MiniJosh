import Foundation

// Pure logic: no Mac UI in here, so it can be tested on its own.

struct ProcRow {
    let pid: Int32
    let cpu: Double      // percent of ONE core, as Activity Monitor shows it
    let memMB: Double
    let path: String
}

struct AppUse {
    var name: String
    var cpu: Double
    var memMB: Double
}

struct Snapshot {
    var cpu: Double = 0          // 0-100, whole machine
    var memUsedPct: Double = 0
    var pressure: Int = 1        // 1 normal, 2 warning, 4 critical (macOS's own rating)
    var swapMB: Double = 0
    var hot: Bool = false
    var warm: Bool = false
    var externalScreen: Bool = false
    var apps: [AppUse] = []
    var awake: [String] = []     // programs keeping the screen on, as video players do
}

/// version.txt on GitHub: one "name=value" per line.
struct Release {
    var version: Int
    var note: String
    var mac: String

    static func parse(_ t: String) -> Release? {
        var d: [String: String] = [:]
        for l in t.split(whereSeparator: { $0.isNewline }) {
            let p = l.split(separator: "=", maxSplits: 1)
            if p.count == 2 { d[String(p[0])] = p[1].trimmingCharacters(in: .whitespaces) }
        }
        guard let v = Int(d["version"] ?? ""), let m = d["mac"], m.count == 64 else { return nil }
        return Release(version: v, note: String((d["note"] ?? "").prefix(200)), mac: m)
    }
}

struct Drive {
    var name: String
    var kind: String
    var freeMB: Double
    var totalMB: Double

    var hello: String {
        func gb(_ mb: Double) -> String {
            mb >= 1_000_000 ? String(format: "%.1f TB", mb / 1_000_000)
                : mb >= 1000 ? String(format: "%.0f GB", mb / 1000) : String(format: "%.0f MB", mb)
        }
        guard totalMB > 0 else { return "\(kind) connected: \(name)." }
        let line = "\(kind) connected: \(name). \(gb(freeMB)) free of \(gb(totalMB))."
        return freeMB / totalMB < 0.1 ? line + " Chale, it's nearly full!" : line
    }
}

struct Power: Equatable {
    var percent: Int
    var plugged: Bool
}

/// Decides when the battery is worth mentioning. Each warning comes once per discharge.
struct BatteryWatch {
    private var last: Power?
    private var warned = 100

    mutating func update(_ p: Power) -> String? {
        defer { last = p }
        if p.plugged { warned = 100 }
        if let l = last, l.plugged != p.plugged {
            if p.plugged { return "Charger connected. Battery at \(p.percent)%." }
            if p.percent > 20 { return "Charger removed. Battery at \(p.percent)%." }
        }
        guard !p.plugged else { return nil }
        if p.percent <= 10 && warned > 10 { warned = 10; return "Chale, battery is at \(p.percent)%! Plug in now and save your work." }
        if p.percent <= 20 && warned > 20 { warned = 20; return "Battery is at \(p.percent)%. Find your charger." }
        return nil
    }
}

enum Mood { case happy, worried, panic }

enum Core {
    /// Parses `ps -Axww -o pid=,pcpu=,rss=,comm=`
    static func parsePS(_ text: String) -> [ProcRow] {
        text.split(separator: "\n").compactMap { line in
            let p = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard p.count == 4, let pid = Int32(p[0]), let cpu = Double(p[1]),
                  let kb = Double(p[2]) else { return nil }
            return ProcRow(pid: pid, cpu: cpu, memMB: kb / 1024,
                           path: p[3].trimmingCharacters(in: .whitespaces))
        }
    }

    /// "/Applications/Google Chrome.app/.../Chrome Helper.app/..." -> "Google Chrome"
    static func appName(_ path: String) -> String {
        for part in path.split(separator: "/") where part.hasSuffix(".app") {
            return String(part.dropLast(4))
        }
        return path.split(separator: "/").last.map(String.init) ?? path
    }

    /// Reads `pmset -g assertions`. Lines look like:
    ///    pid 512(Google Chrome): [0x..] 00:01:10 PreventUserIdleDisplaySleep named: "Video Wake Lock"
    static func screenKeepers(_ text: String) -> [String] {
        text.split(separator: "\n").compactMap { line -> String? in
            guard line.contains("PreventUserIdleDisplaySleep") || line.contains("NoDisplaySleepAssertion"),
                  line.contains("pid "), let a = line.firstIndex(of: "("),
                  let b = line.range(of: "):")?.lowerBound, a < b else { return nil }
            return String(line[line.index(after: a)..<b])
        }
    }

    /// Says nothing about which video, only that this browser keeps the screen on.
    static func isPlayingVideo(_ app: String, _ keepers: [String]) -> Bool {
        keepers.contains { $0.hasPrefix(app) || (app == "Safari" && $0.contains("WebKit")) }
    }

    static func group(_ rows: [ProcRow]) -> [AppUse] {
        var d: [String: AppUse] = [:]
        for r in rows {
            let n = appName(r.path)
            d[n, default: AppUse(name: n, cpu: 0, memMB: 0)].cpu += r.cpu
            d[n]!.memMB += r.memMB
        }
        return d.values.sorted { $0.memMB > $1.memMB }
    }

    static func mood(_ s: Snapshot) -> Mood {
        if s.pressure >= 4 || s.cpu >= 95 { return .panic }
        if s.pressure >= 2 || s.cpu >= 80 || s.hot { return .worried }
        return .happy
    }

    static func size(_ mb: Double) -> String {
        mb >= 1024 ? String(format: "%.1f GB", mb / 1024) : String(format: "%.0f MB", mb)
    }

    /// Plain names for the system processes people meet in Activity Monitor.
    static func friendly(_ name: String) -> String {
        switch name {
        case "WindowServer": return "WindowServer (drawing your screens)"
        case "kernel_task": return "kernel_task (macOS cooling the Mac)"
        case "mds_stores", "mds", "mdworker_shared", "mdworker": return "Spotlight (indexing files)"
        case "photoanalysisd": return "Photos (scanning pictures)"
        case "backupd": return "Time Machine (backing up)"
        default: return name
        }
    }

    // MARK: Refresh

    static func names(_ n: [String]) -> String {
        n.count > 4 ? n.prefix(4).joined(separator: ", ") + " and \(n.count - 4) more" : n.joined(separator: ", ")
    }

    static func refreshed(before: Double, after: Double, closed: Int, open: [String]) -> String {
        var t = closed == 0 ? "Nothing closed yet." : "Refreshed! I closed \(closed) app\(closed == 1 ? "" : "s")."
        if closed > 0 && before - after >= 1 { t += " Memory went from \(Int(before))% to \(Int(after))%." }
        if !open.isEmpty { t += "\n\nStill open: \(names(open)). They may be asking you to save something, so check them." }
        return t
    }

    /// Restarting is the real refresh. Worth saying after a week.
    static func restartTip(days: Int) -> String? {
        days >= 7 ? "The machine has been on for \(days) days. Save your work and restart it: that's the real refresh." : nil
    }

    // MARK: History log

    static let logHeader = "time,cpu,mem,pressure,swapMB,hot,external,windowserver,kerneltask,topcpu"

    static func logLine(_ s: Snapshot, time: Int) -> String {
        func cpu(_ n: String) -> Double { s.apps.first { $0.name == n }?.cpu ?? 0 }
        let top = s.apps.max { $0.cpu < $1.cpu }?.name.replacingOccurrences(of: ",", with: " ") ?? ""
        return "\(time),\(Int(s.cpu)),\(Int(s.memUsedPct)),\(s.pressure),\(Int(s.swapMB)),"
            + "\(s.hot ? 1 : 0),\(s.externalScreen ? 1 : 0),"
            + "\(Int(cpu("WindowServer"))),\(Int(cpu("kernel_task"))),\(top)"
    }

    struct Side {
        var n = 0
        var cpu = 0.0, mem = 0.0, swap = 0.0, ws = 0.0, kt = 0.0
        var hot = 0, tight = 0
        var top: [String: Int] = [:]
        func avg(_ v: Double) -> Double { n == 0 ? 0 : v / Double(n) }
        func pct(_ v: Int) -> Int { n == 0 ? 0 : v * 100 / n }
        var usual: String { top.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? "-" }
    }

    static func sides(_ log: String) -> (alone: Side, hdmi: Side) {
        var a = Side(), h = Side()
        func add(_ s: inout Side, _ f: [Substring]) {
            s.n += 1
            s.cpu += Double(f[1]) ?? 0; s.mem += Double(f[2]) ?? 0
            if (Int(f[3]) ?? 1) >= 2 { s.tight += 1 }
            s.swap += Double(f[4]) ?? 0
            if f[5] == "1" { s.hot += 1 }
            s.ws += Double(f[7]) ?? 0; s.kt += Double(f[8]) ?? 0
            s.top[String(f[9]), default: 0] += 1
        }
        for l in log.split(separator: "\n") {
            let f = l.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count == 10, Int(f[0]) != nil else { continue }
            if f[6] == "1" { add(&h, f) } else { add(&a, f) }
        }
        return (a, h)
    }

    static func report(_ log: String) -> String {
        let (a, h) = sides(log)
        func block(_ t: String, _ s: Side) -> String {
            guard s.n > 0 else { return "\(t): nothing recorded yet" }
            return """
            \(t) (\(s.n) min recorded)
              Processor \(Int(s.avg(s.cpu)))%   Memory \(Int(s.avg(s.mem)))%   Swap \(size(s.avg(s.swap)))
              Running hot \(s.pct(s.hot))% of the time, short of memory \(s.pct(s.tight))%
              Usually busiest: \(friendly(s.usual))
            """
        }
        var out = block("Laptop screen only", a) + "\n\n" + block("With HDMI / second screen", h) + "\n\n"
        guard a.n >= 30, h.n >= 30 else {
            return out + "I need at least 30 minutes of each before I can say what is to blame. Keep working, I'm watching."
        }
        var why: [String] = []
        if h.avg(h.kt) - a.avg(a.kt) > 40 || h.pct(h.hot) - a.pct(a.hot) > 20 {
            why.append("HEAT: with the second screen the Mac gets hot and macOS slows it down to cool it. Raise the laptop for airflow, clean the vents, and lower the second screen's resolution or refresh rate.")
        }
        if h.avg(h.ws) - a.avg(a.ws) > 25 {
            why.append("SCREEN DRAWING: the second screen makes the Mac work much harder to draw. In System Settings > Displays, pick a lower resolution, or 1080p on a 4K screen.")
        }
        if h.pct(h.tight) - a.pct(a.tight) > 15 || h.avg(h.swap) - a.avg(a.swap) > 1500 {
            why.append("MEMORY: you run out of memory more often with the second screen, probably because more apps are open. Close the ones I point out.")
        }
        if why.isEmpty {
            why.append(max(a.pct(a.tight), h.pct(h.tight)) > 25
                ? "The second screen isn't the main problem. Memory is short either way."
                : "I see no big difference between the two so far.")
        }
        out += why.joined(separator: "\n\n")
        return out
    }
}
