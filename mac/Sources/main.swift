import AppKit
import UniformTypeIdentifiers

final class MenuItem: NSMenuItem {
    private var run: () -> Void = {}
    convenience init(_ title: String, on: Bool = false, _ run: @escaping () -> Void) {
        self.init(title: title, action: #selector(fire), keyEquivalent: "")
        self.run = run
        target = self
        state = on ? .on : .off
    }
    @objc private func fire() { run() }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Settings you can change
    let checkEvery = 10.0            // seconds between checks
    let unusedAfter = 45.0 * 60      // an app counts as unused after this long
    let unusedMinMB = 150.0          // ignore small apps
    let snooze = 2.0 * 3600          // "Not now" lasts this long

    let store = UserDefaults.standard
    let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/MiniJosh")
    let queue = DispatchQueue(label: "minijosh.sampler", qos: .utility)
    let sampler = Sampler()
    lazy var history = History(folder: folder)
    var faceFile: URL { folder.appendingPathComponent("face.png") }

    let pet = PetView(frame: NSRect(origin: .zero, size: petSize))
    let window = floatingPanel(petSize)
    let bubble = Bubble()
    let chatter = Bubble(small: true)
    var status: NSStatusItem!

    var now = Snapshot()
    var ticks = 0
    var badTicks = 0
    var lastAlert = Date.distantPast
    var lastAlertMood = Mood.happy
    var unusedFor: [pid_t: Double] = [:]
    var quietUntil: [String: Date] = [:]
    lazy var play = Play(pet: pet, window: window)
    var screens = NSScreen.screens.count
    var devices: Devices?
    let companion = Companion()
    let updater = Updater()
    var update: Release?
    var updateAskAt = Date.distantPast
    var watchingMovie = false
    var hushUntil = Date.distantPast
    var news: [String] = []
    var newsTimer: Timer?

    var protected: Set<String> {
        get { Set(store.stringArray(forKey: "protected") ?? ["Terminal", "iTerm", "Claude", "Music", "Spotify"]) }
        set { store.set(newValue.sorted(), forKey: "protected") }
    }
    var autoClose: Bool { store.bool(forKey: "autoClose") }
    var energy: String { store.string(forKey: "energy") ?? "playful" }     // playful, calm, still
    var petFrame: NSRect { artRect.offsetBy(dx: window.frame.minX, dy: window.frame.minY) }
    var awaySeconds: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    // MARK: Start

    func applicationDidFinishLaunching(_ n: Notification) {
        pet.tone = store.object(forKey: "tone") as? Int ?? 2
        pet.face = NSImage(contentsOf: faceFile)
        pet.onClick = { [weak self] in self?.showStatus() }
        pet.onGrab = { [weak self] in self?.play.stop(land: false) }
        pet.onDragged = { [weak self] in
            guard let self = self else { return }
            self.bubble.hide()
            if self.store.bool(forKey: "bottomOnly") && self.energy != "still" { self.play.fall() } else { self.play.settle() }
        }
        pet.makeMenu = { [weak self] in self?.buildMenu() ?? NSMenu() }
        window.contentView = pet
        window.hasShadow = false
        play.speak = { [weak self] line in
            guard let self = self else { return }
            self.chatter.hide()
            guard let line = line, !self.store.bool(forKey: "noTalk"), !self.bubble.isShown, Date() > self.hushUntil else { return }
            self.chatter.show(line, near: self.petFrame, seconds: max(3.5, Double(line.count) * 0.09), buttons: [])
        }
        play.moved = { [weak self] in
            guard let self = self, self.chatter.isShown else { return }
            self.chatter.follow(self.petFrame)
        }
        play.roam = { [weak self] in !(self?.store.bool(forKey: "bottomOnly") ?? false) }
        let size = store.double(forKey: "size")
        resize(to: size > 0 ? size : 0.75)
        goHome()
        window.orderFrontRegardless()

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.title = "Mini Josh"
        let m = NSMenu()
        m.delegate = self
        status.menu = m

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let t = Timer.scheduledTimer(withTimeInterval: checkEvery, repeats: true) { [weak self] _ in self?.check() }
        t.tolerance = 2
        let b = Timer.scheduledTimer(withTimeInterval: 6, repeats: true) { [weak self] _ in self?.blinkOnce() }
        b.tolerance = 2
        let w = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.entertain() }
        w.tolerance = 0.4
        let o = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.lookAtWork() }
        o.tolerance = 1
        let u = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.checkForUpdate(asked: false) }
        u.tolerance = 600
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self] in self?.checkForUpdate(asked: false) }
        devices = Devices { [weak self] text in self?.tell(text) }
        check()
        if store.integer(forKey: "updatedTo") == Updater.mine, Updater.mine > 0 {
            store.removeObject(forKey: "updatedTo")
            say("Ei, I'm the new me! Your settings are still here.", 8)
            return
        }
        say("Chale, I'm here! I'll watch your Mac and tell you when something is slowing it down. Click me any time, or pick me up and drop me!", 8)
    }

    // MARK: Watching

    func check() {
        let ext = NSScreen.screens.count > 1
        let th = ProcessInfo.processInfo.thermalState
        let hot = th == .serious || th == .critical
        queue.async { [weak self] in
            guard let self = self else { return }
            var s = self.sampler.snapshot()
            s.externalScreen = ext
            s.hot = hot
            s.warm = th == .fair
            DispatchQueue.main.async { self.got(s) }
        }
    }

    func got(_ s: Snapshot) {
        now = s
        ticks += 1
        let mood = Core.mood(s)
        pet.mood = mood
        status.button?.title = "\(mood == .happy ? "🙂" : mood == .worried ? "😓" : "🥵") \(Int(s.memUsedPct))%"
        if ticks % 6 == 0 { history.add(s) }

        countUnused()

        badTicks = mood == .happy ? 0 : badTicks + 1
        if badTicks >= 3 {
            let wait = mood == .panic ? 300.0 : 900.0
            let worse = mood == .panic && lastAlertMood == .worried
            if !bubble.isShown && (worse || Date().timeIntervalSince(lastAlert) > wait) {
                lastAlert = Date()
                lastAlertMood = mood
                warn(s)
                return
            }
        }
        if mood == .happy { lastAlertMood = .happy }
        if !bubble.isShown { offerUnused() }
    }

    func running() -> [(app: NSRunningApplication, name: String)] {
        NSWorkspace.shared.runningApplications.compactMap { a in
            guard a.activationPolicy == .regular, a.bundleIdentifier != "com.apple.finder",
                  let u = a.bundleURL else { return nil }
            return (a, Core.appName(u.path))
        }
    }

    func use(_ name: String) -> AppUse? { now.apps.first { $0.name == name } }

    func countUnused() {
        // Only count time when you are actually at the Mac.
        guard awaySeconds < 120 else { return }
        var next: [pid_t: Double] = [:]
        for (a, _) in running() {
            let id = a.processIdentifier
            next[id] = a.isActive ? 0 : (unusedFor[id] ?? 0) + checkEvery
        }
        unusedFor = next
    }

    func closable(_ name: String) -> Bool {
        !protected.contains(name) && (quietUntil[name] ?? .distantPast) < Date()
    }

    func warn(_ s: Snapshot) {
        let open = running()
        if s.pressure >= 2 || s.hot, idleApps().count >= 2 {
            offerRefresh(s.pressure >= 2 ? "Chale, memory is almost full ooo. Let me refresh the Mac."
                : "Chale, save your work ooo! The machine is heating up. Put it on a hard table so cool air can pass under it, and let me refresh it.")
            return
        }
        if s.pressure >= 2 {
            // Biggest app you are not using right now.
            let target = open
                .filter { !$0.app.isActive && closable($0.name) }
                .compactMap { o in use(o.name).map { (o.app, $0) } }
                .max { $0.1.memMB < $1.1.memMB }
            if let (app, u) = target, u.memMB > 200 {
                ask("Chale, memory is almost full. \(u.name) is holding about \(Core.size(u.memMB)) and you're not on it. Should I close it?", app, u.name)
            } else {
                let top = s.apps.prefix(3).map { "\($0.name) \(Core.size($0.memMB))" }.joined(separator: ", ")
                say("Chale, memory is almost full ooo, so everything will be slow.\n\nDo this:\n" + Advice.steps(["Close browser tabs you're not reading.", "Quit apps you've finished with: press Cmd + Q.", "If it's still slow, save your work and restart the Mac."]) + "\n\nBiggest now: \(top).", 40)
            }
            return
        }
        guard let top = s.apps.max(by: { $0.cpu < $1.cpu }) else { return }
        if s.hot {
            let mine = open.first { $0.name == top.name }
            let text = Advice.heat(busy: top.cpu > 25 ? Core.friendly(top.name) : nil, screen: s.externalScreen)
            if let o = mine, !o.app.isActive, closable(top.name), top.cpu > 25 { ask(text, o.app, top.name) } else { say(text, 40) }
        } else if let o = open.first(where: { $0.name == top.name && !$0.app.isActive }), closable(top.name) {
            ask("Chale, \(top.name) is working the processor hard in the background. If it isn't exporting or rendering something, should I close it?", o.app, top.name)
        } else {
            say("Chale, the machine is working very hard ooo! It's mostly \(Core.friendly(top.name)). If you're exporting or rendering, just wait small. If not, save your work, quit it and open it again.", 25)
        }
    }

    func offerUnused() {
        let list = running().filter { o in
            let u = use(o.name)
            return !o.app.isActive && closable(o.name)
                && (unusedFor[o.app.processIdentifier] ?? 0) >= unusedAfter
                && (u?.memMB ?? 0) >= unusedMinMB
                && (u?.cpu ?? 0) < 3            // still working? leave it alone
        }
        guard let o = list.max(by: { (use($0.name)?.memMB ?? 0) < (use($1.name)?.memMB ?? 0) }) else { return }
        let mb = Core.size(use(o.name)?.memMB ?? 0)
        if autoClose {
            close(o.app, o.name, note: "You weren't using \(o.name), so I closed it. About \(mb) back.")
        } else {
            let mins = Int((unusedFor[o.app.processIdentifier] ?? 0) / 60)
            ask("You haven't touched \(o.name) for \(mins) minutes and it's holding about \(mb). Close it?", o.app, o.name)
        }
    }

    // MARK: Refresh

    /// Open apps you haven't touched for 10 minutes and that aren't busy with something.
    func idleApps() -> [(app: NSRunningApplication, name: String, mb: Double)] {
        running().compactMap { o -> (app: NSRunningApplication, name: String, mb: Double)? in
            guard !o.app.isActive, !protected.contains(o.name), let u = use(o.name), u.cpu < 3,
                  (unusedFor[o.app.processIdentifier] ?? 0) >= 600 else { return nil }
            return (app: o.app, name: o.name, mb: u.memMB)
        }.sorted { $0.mb > $1.mb }
    }

    func offerRefresh(_ intro: String) {
        let list = idleApps()
        let mb = list.reduce(0) { $0 + $1.mb }
        say("\(intro)\n\nI'll close the apps you're not using: \(Core.names(list.map { $0.name })). They're holding about \(Core.size(mb)).", 60, [
            ("Refresh now", { [weak self] in self?.refresh(list.map { (app: $0.app, name: $0.name) }) }),
            ("Not now", {})
        ])
    }

    func askRefresh() {
        bubble.hide()
        if !idleApps().isEmpty { offerRefresh("Let me refresh the Mac."); return }
        let tip = Core.restartTip(days: daysSinceRestart())
            ?? "If it still feels slow, close some browser tabs, or save your work and restart."
        say("There's no unused app to close right now. I count an app as unused after 10 minutes.\n\n\(tip)", 15)
    }

    func refresh(_ list: [(app: NSRunningApplication, name: String)]) {
        let before = now.memUsedPct
        for o in list { quietUntil[o.name] = Date().addingTimeInterval(snooze); _ = o.app.terminate() }
        say("Refreshing, wait small...", 14)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            self?.check()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                guard let self = self else { return }
                let open = list.filter { !$0.app.isTerminated }.map { $0.name }
                self.say(Core.refreshed(before: before, after: self.now.memUsedPct, closed: list.count - open.count, open: open), 15)
            }
        }
    }

    // MARK: Closing

    func ask(_ text: String, _ app: NSRunningApplication, _ name: String) {
        quietUntil[name] = Date().addingTimeInterval(snooze)
        say(text, 45, [
            ("Close it", { [weak self] in self?.close(app, name, note: "Done, \(name) is closed.") }),
            ("Not now", {}),
            ("Never", { [weak self] in
                self?.protected.insert(name)
                self?.say("OK, I'll never offer to close \(name).", 5)
            })
        ])
    }

    /// Always a normal Quit, never a force quit, so apps can still ask about unsaved work.
    func close(_ app: NSRunningApplication, _ name: String, note: String) {
        quietUntil[name] = Date().addingTimeInterval(snooze)
        _ = app.terminate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            self?.say(app.isTerminated ? note
                : "\(name) is still open. It may be asking you to save something, so check it.", 10)
        }
    }

    // MARK: Talking

    func say(_ text: String, _ seconds: Double, _ buttons: [(String, () -> Void)] = []) {
        play.stop(land: true)
        if !window.isVisible { window.orderFrontRegardless() }
        bubble.show(text, near: petFrame, seconds: seconds, buttons: buttons)
    }

    /// Short news. Waits a moment so a dock with a screen, drive and charger makes one message,
    /// and never covers a question you haven't answered.
    func tell(_ text: String) {
        guard !store.bool(forKey: "quietDevices"), window.isVisible else { return }
        news.append(text)
        if newsTimer == nil { tellSoon(1.5) }
    }

    func eject(_ paths: [String]) {
        say("Ejecting, wait small. Don't pull it out yet.", 20)
        var left = paths.count
        var answers: [String] = []
        for p in paths {
            devices?.eject(p) { [weak self] text in
                answers.append(text)
                left -= 1
                if left == 0 { self?.say(answers.joined(separator: "\n"), 12) }
            }
        }
    }

    func tellSoon(_ wait: Double) {
        newsTimer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if self.bubble.asking { self.tellSoon(4); return }
            self.newsTimer = nil
            let text = self.news.joined(separator: "\n")
            self.news = []
            self.say(text, 9)
        }
    }

    func showStatus() {
        if bubble.isShown { bubble.hide(); return }
        let word = now.pressure >= 4 ? "very full" : now.pressure >= 2 ? "getting full" : "fine"
        let mem = now.apps.prefix(4).map { "   \($0.name): \(Core.size($0.memMB))" }.joined(separator: "\n")
        let busy = now.apps.max { $0.cpu < $1.cpu }
        say("""
        Memory \(Int(now.memUsedPct))% (\(word)), swap \(Core.size(now.swapMB))
        Processor \(Int(now.cpu))%\(now.hot ? ", running HOT" : "")
        Second screen: \(now.externalScreen ? "connected" : "no")

        Using the most memory:
        \(mem)
        Busiest: \(Core.friendly(busy?.name ?? "-"))
        """, 25, [("Refresh", { [weak self] in self?.askRefresh() }), ("Why is it slow?", { [weak self] in self?.showReport() })])
    }

    func showReport() {
        let a = NSAlert()
        a.messageText = "Laptop screen vs HDMI"
        a.informativeText = Core.report(history.text)
        a.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    // MARK: Screens and moving

    @objc func screensChanged() {
        let n = NSScreen.screens.count
        if n > screens { tell("Second screen connected. I'll watch if the Mac slows down.") }
        if n < screens { tell("Second screen disconnected.") }
        screens = n
        let c = NSPoint(x: window.frame.midX, y: window.frame.midY)
        if !NSScreen.screens.contains(where: { $0.frame.contains(c) }) { goHome() } else { play.stop(land: true); play.settle() }
    }

    func resize(to scale: Double) {
        play.stop(land: true)
        let mid = petFrame.midX, y = window.frame.minY
        petScale = CGFloat(scale)
        window.setFrame(NSRect(x: mid - petSize.width / 2, y: y, width: petSize.width, height: petSize.height), display: true)
        pet.needsDisplay = true
        play.settle()
    }

    func goHome() {
        guard let f = (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame else { return }
        window.setFrameOrigin(NSPoint(x: f.maxX - petSize.width - 20, y: f.minY))
    }

    func blinkOnce() {
        guard pet.mood == .happy, pet.face == nil, window.isVisible, !play.busy else { return }
        pet.blink = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.pet.blink = false }
    }

    // MARK: Updates

    func checkForUpdate(asked: Bool) {
        guard !updater.working else { return }
        updater.check { [weak self] r in
            guard let self = self else { return }
            if let r = r, r.version > Updater.mine {
                self.update = r
                if asked { self.offerUpdate() }
            } else if asked {
                self.say(r == nil ? "I couldn't check. Is the internet on?" : "I'm already the newest me!", 6)
            }
        }
    }

    func offerUpdate() {
        guard let r = update else { return }
        updateAskAt = Date().addingTimeInterval(24 * 3600)
        say("Chale, a new version of me is out!\n\n\(r.note)", 60, [
            ("Update now", { [weak self] in self?.install(r) }),
            ("Later", {})
        ])
    }

    func install(_ r: Release) {
        say("Updating myself. It takes a minute or two, keep working.", 8)
        updater.install(r) { [weak self] problem in
            if let p = problem { self?.say(p, 12); return }
            self?.say("Done! Let me change my clothes small...", 5)
            self?.store.set(r.version, forKey: "updatedTo")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Updater.restart() }
        }
    }

    /// Comments on what you're doing. Uses the app's name only, never what's inside it.
    func lookAtWork() {
        guard !store.bool(forKey: "noWatch"), window.isVisible, !bubble.isShown,
              let front = NSWorkspace.shared.frontmostApplication, let url = front.bundleURL else { return }
        let app = Core.appName(url.path)
        let kind = Companion.kind(of: app)
        watchingMovie = kind == .movie || (kind == .browser && Core.isPlayingVideo(app, now.awake))
        guard let r = companion.look(app: app, movie: watchingMovie, hot: now.hot, warm: now.warm,
                                     hour: Calendar.current.component(.hour, from: Date()), away: awaySeconds,
                                     key: "Cmd + S", now: ProcessInfo.processInfo.systemUptime) else { return }
        guard Date() > hushUntil else { return }
        if energy == "still" { play.speak(r.line) }
        else { play.remark(r.line, then: r.kind == .movie ? .phone : r.kind == .music ? .dance : .wave) }
        if r.kind == .call { hushUntil = Date().addingTimeInterval(1800) }
    }

    /// Runs once a second and starts the next bit of fun when it's time.
    func entertain() {
        if update != nil, Date() > updateAskAt, window.isVisible, !bubble.isShown, !watchingMovie, Date() > hushUntil, !updater.working {
            offerUpdate()
            return
        }
        guard energy != "still", window.isVisible, !bubble.isShown, NSEvent.pressedMouseButtons == 0 else { return }
        // Don't add to the problem: only gentle moves while the Mac is struggling.
        let struggling = now.pressure >= 4 || now.hot || now.cpu >= 85
        let quiet = watchingMovie || Date() < hushUntil
        play.beat(gentle: struggling || quiet || energy == "calm", away: awaySeconds > 150 && !watchingMovie)
    }

    // MARK: Menu

    func buildMenu() -> NSMenu { let m = NSMenu(); fill(m); return m }

    func fill(_ m: NSMenu) {
        m.removeAllItems()
        m.addItem(MenuItem("How is my Mac doing?") { [weak self] in self?.bubble.hide(); self?.showStatus() })
        m.addItem(MenuItem("Refresh my Mac") { [weak self] in self?.askRefresh() })
        m.addItem(MenuItem("Why is it slow? (laptop vs HDMI)") { [weak self] in self?.showReport() })
        m.addItem(.separator())
        let drives = devices?.drives ?? []
        for d in drives {
            m.addItem(MenuItem("Eject \(d.name)") { [weak self] in self?.eject([d.path]) })
        }
        if drives.count > 1 {
            m.addItem(MenuItem("Eject all drives") { [weak self] in self?.eject(drives.map { $0.path }) })
        }
        if drives.isEmpty { m.addItem(NSMenuItem(title: "No drives to eject", action: nil, keyEquivalent: "")) }
        m.addItem(.separator())
        m.addItem(MenuItem("Close unused apps without asking", on: autoClose) { [weak self] in self?.flip("autoClose") })
        m.addItem(MenuItem("Tell me when things connect", on: !store.bool(forKey: "quietDevices")) { [weak self] in self?.flip("quietDevices") })
        let never = NSMenuItem(title: "Never close (click to remove)", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for n in protected.sorted() {
            sub.addItem(MenuItem(n, on: true) { [weak self] in self?.protected.remove(n) })
        }
        never.submenu = sub
        m.addItem(never)
        m.addItem(.separator())
        m.addItem(MenuItem("Use my photo as the face...") { [weak self] in self?.pickFace() })
        if pet.face != nil {
            m.addItem(MenuItem("Back to the cartoon face") { [weak self] in
                guard let self = self else { return }
                try? FileManager.default.removeItem(at: self.faceFile)
                self.pet.face = nil
            })
        }
        let skin = NSMenuItem(title: "Skin tone", action: nil, keyEquivalent: "")
        let tones = NSMenu()
        for (i, n) in ["Light", "Tan", "Brown", "Dark"].enumerated() {
            tones.addItem(MenuItem(n, on: pet.tone == i) { [weak self] in
                self?.pet.tone = i
                self?.store.set(i, forKey: "tone")
            })
        }
        skin.submenu = tones
        m.addItem(skin)
        let size = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        let sizes = NSMenu()
        for (value, title) in [(0.4, "Tiny"), (0.55, "Small"), (0.75, "Medium"), (1.0, "Big")] {
            sizes.addItem(MenuItem(title, on: abs(Double(petScale) - value) < 0.01) { [weak self] in
                self?.bubble.hide()
                self?.store.set(value, forKey: "size")
                self?.resize(to: value)
            })
        }
        size.submenu = sizes
        m.addItem(size)
        m.addItem(MenuItem("Walk everywhere", on: play.roam()) { [weak self] in self?.flip("bottomOnly") })
        m.addItem(MenuItem("Comment on what I'm doing", on: !store.bool(forKey: "noWatch")) { [weak self] in self?.flip("noWatch") })
        m.addItem(MenuItem("Let him talk", on: !store.bool(forKey: "noTalk")) { [weak self] in
            self?.flip("noTalk")
            self?.chatter.hide()
        })
        let mood = NSMenuItem(title: "Energy", action: nil, keyEquivalent: "")
        let moods = NSMenu()
        for (key, title) in [("playful", "Playful"), ("calm", "Calm"), ("still", "Stand still")] {
            moods.addItem(MenuItem(title, on: energy == key) { [weak self] in
                self?.store.set(key, forKey: "energy")
                self?.play.stop(land: true)
            })
        }
        mood.submenu = moods
        m.addItem(mood)
        let tricks = NSMenuItem(title: "Do a trick", action: nil, keyEquivalent: "")
        let list = NSMenu()
        for t in Play.Trick.allCases {
            list.addItem(MenuItem(t.rawValue) { [weak self] in self?.bubble.hide(); self?.play.perform(t) })
        }
        tricks.submenu = list
        m.addItem(tricks)
        m.addItem(MenuItem(window.isVisible ? "Hide me" : "Show me") { [weak self] in
            guard let self = self else { return }
            if self.window.isVisible { self.bubble.hide(); self.play.stop(land: true); self.window.orderOut(nil) }
            else { self.goHome(); self.window.orderFrontRegardless() }
        })
        m.addItem(.separator())
        m.addItem(MenuItem("Start when I log in", on: startsAtLogin) { [weak self] in self?.flipLogin() })
        m.addItem(MenuItem("Check for updates (this is version \(Updater.mine))") { [weak self] in self?.checkForUpdate(asked: true) })
        m.addItem(MenuItem("Quit Mini Josh") { NSApp.terminate(nil) })
    }

    func flip(_ key: String) { store.set(!store.bool(forKey: key), forKey: key) }

    func pickFace() {
        let p = NSOpenPanel()
        p.message = "Pick a clear photo of your face"
        p.allowedContentTypes = [.image]
        NSApp.activate(ignoringOtherApps: true)
        guard p.runModal() == .OK, let u = p.url else { return }
        guard let img = FaceCutter.cut(u), let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            say("I couldn't open that photo. Try a JPEG or PNG.", 8)
            return
        }
        try? png.write(to: faceFile)
        pet.face = img
        say("Now I look like you!", 5)
    }

    // MARK: Start at login

    var agent: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.khodz.minijosh.plist")
    }
    var startsAtLogin: Bool { FileManager.default.fileExists(atPath: agent.path) }

    func flipLogin() {
        if startsAtLogin { try? FileManager.default.removeItem(at: agent); return }
        let d: [String: Any] = ["Label": "com.khodz.minijosh", "RunAtLoad": true,
                                "ProgramArguments": ["/usr/bin/open", Bundle.main.bundlePath]]
        try? FileManager.default.createDirectory(at: agent.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? PropertyListSerialization.data(fromPropertyList: d, format: .xml, options: 0).write(to: agent)
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
