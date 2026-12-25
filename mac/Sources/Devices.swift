import AppKit

/// Notices drives, cards and the charger coming and going.
final class Devices: NSObject {
    private let tell: (String) -> Void
    private var names: [String: String] = [:]      // path -> name, for real drives only
    private var ejecting: Set<String> = []
    private var ejectedByMe = Date.distantPast
    private var battery = BatteryWatch()

    init(tell: @escaping (String) -> Void) {
        self.tell = tell
        super.init()
        for u in FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? [] {
            if let d = drive(u) { names[u.path] = d.name }
        }
        let c = NSWorkspace.shared.notificationCenter
        c.addObserver(self, selector: #selector(mounted), name: NSWorkspace.didMountNotification, object: nil)
        c.addObserver(self, selector: #selector(leaving), name: NSWorkspace.willUnmountNotification, object: nil)
        c.addObserver(self, selector: #selector(gone), name: NSWorkspace.didUnmountNotification, object: nil)
        checkPower()
        let t = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.checkPower() }
        t.tolerance = 1
    }

    private func checkPower() {
        if let p = Probe.power(), let words = battery.update(p) { tell(words) }
    }

    /// nil for the Mac's own disk, hidden system volumes and .dmg installers.
    private func drive(_ u: URL) -> Drive? {
        guard let v = try? u.resourceValues(forKeys: [.volumeNameKey, .volumeIsInternalKey, .volumeIsBrowsableKey,
                                                      .volumeIsLocalKey, .volumeIsRootFileSystemKey,
                                                      .volumeAvailableCapacityKey, .volumeTotalCapacityKey]),
              v.volumeIsBrowsable != false, v.volumeIsRootFileSystem != true else { return nil }
        let how = Probe.connection(u)
        let card = how == "Secure Digital"          // a built-in card slot counts as "internal"
        if how == "Virtual Interface" || (v.volumeIsInternal == true && !card) { return nil }
        return Drive(name: v.volumeName ?? u.lastPathComponent,
                     kind: card ? "SD card" : v.volumeIsLocal == false ? "Network drive" : "Drive",
                     freeMB: Double(v.volumeAvailableCapacity ?? 0) / 1_000_000,
                     totalMB: Double(v.volumeTotalCapacity ?? 0) / 1_000_000)
    }

    var drives: [(path: String, name: String)] {
        names.map { (path: $0.key, name: $0.value) }.sorted { $0.name < $1.name }
    }

    /// A normal eject, never forced: if a file is still open, macOS refuses and he says so.
    func eject(_ path: String, answer: @escaping (String) -> Void) {
        guard let name = names.removeValue(forKey: path) else { return }
        ejectedByMe = Date()
        FileManager.default.unmountVolume(at: URL(fileURLWithPath: path),
                                          options: [.allPartitionsAndEjectDisk, .withoutUI]) { [weak self] error in
            DispatchQueue.main.async {
                self?.ejectedByMe = Date()
                // Already gone counts too: another part of the same drive took it along.
                let there = FileManager.default.fileExists(atPath: path)
                if error == nil || !there {
                    answer("\(name) is ejected. You can remove it now.")
                } else {
                    self?.names[path] = name
                    answer("Chale, I couldn't eject \(name). Something is still using it. Close its files and apps, then try again. Don't pull it out yet.")
                }
            }
        }
    }

    private func path(_ n: Notification) -> URL? { n.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL }

    @objc private func mounted(_ n: Notification) {
        guard let u = path(n), let d = drive(u) else { return }
        ejecting.remove(u.path)
        names[u.path] = d.name
        tell(d.hello)
    }

    @objc private func leaving(_ n: Notification) {
        if let u = path(n) { ejecting.insert(u.path) }
    }

    @objc private func gone(_ n: Notification) {
        guard let u = path(n) else { return }
        let safe = ejecting.remove(u.path) != nil || Date().timeIntervalSince(ejectedByMe) < 15
        guard let name = names.removeValue(forKey: u.path) else { return }
        tell(safe ? "\(name) is ejected. You can unplug it."
                  : "Chale, \(name) looks like it was pulled out without ejecting. Next time eject it first, or you can lose files.")
    }
}
