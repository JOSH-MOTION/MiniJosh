import AppKit
import CryptoKit

/// Fetches new versions from Josh's GitHub. Nothing is installed until you click "Update now".
final class Updater {
    /// The second is a mirror of the same GitHub files, for when GitHub says "too many requests".
    static var homes = ["https://raw.githubusercontent.com/JOSH-MOTION/MiniJosh/main/",
                        "https://cdn.jsdelivr.net/gh/JOSH-MOTION/MiniJosh@main/"]
    static var mine: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }

    private(set) var working = false

    /// Tries each home until one gives an answer that passes `good`.
    private func get(_ name: String, home: Int = 0, good: @escaping (Data) -> Bool, _ done: @escaping (Data?) -> Void) {
        guard home < Self.homes.count, let url = URL(string: Self.homes[home] + name) else { done(nil); return }
        var r = URLRequest(url: url)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.timeoutInterval = 60
        URLSession.shared.dataTask(with: r) { data, answer, _ in
            if (answer as? HTTPURLResponse)?.statusCode == 200, let d = data, good(d) { done(d) }
            else { self.get(name, home: home + 1, good: good, done) }
        }.resume()
    }

    /// Answers on the main thread. nil means it couldn't check.
    func check(_ done: @escaping (Release?) -> Void) {
        let read: (Data) -> Release? = { Release.parse(String(decoding: $0, as: UTF8.self)) }
        get("version.txt", good: { read($0) != nil }) { data in
            let r = data.flatMap(read)
            DispatchQueue.main.async { done(r) }
        }
    }

    /// Downloads, checks the fingerprint, builds and swaps the app. The answer is nil when all went well.
    func install(_ r: Release, _ done: @escaping (String?) -> Void) {
        guard !working else { return }
        working = true
        let finish: (String?) -> Void = { problem in
            DispatchQueue.main.async { self.working = false; done(problem) }
        }
        // Only a file with the exact fingerprint from version.txt is accepted.
        let right: (Data) -> Bool = { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() == r.mac }
        get("downloads/Mini-Josh-\(r.version).zip", good: right) { data in
            guard let data = data else { finish("I couldn't get the new version now. Check the internet, or try again later."); return }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MiniJosh-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let zip = folder.appendingPathComponent("new.zip")
                try data.write(to: zip)
                guard try Self.run("/usr/bin/ditto", ["-xk", zip.path, folder.path]) == 0,
                      try Self.run("/bin/bash", [folder.appendingPathComponent("Mini Josh/install.command").path]) == 0
                else { finish("The update didn't work, so I'm still the old me. Nothing is lost."); return }
                finish(nil)
            } catch { finish("The update didn't work, so I'm still the old me. Nothing is lost.") }
        }
    }

    private static func run(_ tool: String, _ args: [String]) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["MINIJOSH_UPDATE"] = "1"            // the installer swaps the app but leaves restarting to us
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.qualityOfService = .utility
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// Opens the new copy, then leaves.
    static func restart() {
        let app = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Mini Josh.app")
        let c = NSWorkspace.OpenConfiguration()
        c.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: app, configuration: c) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
