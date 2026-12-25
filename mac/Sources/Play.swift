import AppKit

/// All the moving about. Every move is based on time, so it stays smooth-looking on a slow Mac.
final class Play {
    enum Trick: String, CaseIterable {
        case walk = "Walk", run = "Run", jump = "Jump", flip = "Backflip", dance = "Dance"
        case wave = "Wave", chase = "Chase the mouse", phone = "Sit down", stand = "Stand small"
        case top = "Climb to the top", drop = "Jump down"
    }

    private let pet: PetView
    private let window: NSPanel
    private var timer: Timer?
    private var nextAt = Date()
    private var last: Trick?
    private(set) var sleeping = false
    var moved: () -> Void = {}
    var speak: (String?) -> Void = { _ in }        // nil means stop talking

    /// What he says. Add your own lines here.
    static let lines: [Trick: [String]] = [
        .stand: ["Chale, I want to stand small wai.", "Let me stand here small.", "I'm just standing ooo.", "Let me rest my legs small."],
        .phone: ["OK, let me sit.", "Chale, let me sit small wai.", "I'm tired ooo. Let me sit.", "Let me check my phone small."],
        .wave: ["Chale, how far?", "I'm here ooo!", "You're working hard ooo."],
        .walk: ["Let me go round small.", "I'm just checking the place."],
        .run: ["Let me stretch my legs ooo!"],
        .top: ["I'm going up ooo!", "Let me see what's up there."],
        .drop: ["I'm coming down ooo!"],
        .dance: ["Ei, this is my song!", "Chale, let's dance small!"]
    ]
    var busy: Bool { timer != nil }

    init(pet: PetView, window: NSPanel) { self.pet = pet; self.window = window }

    // Where he may go. The window has 40 empty points on each side of him.
    private var area: NSRect { (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame }
    private var minX: CGFloat { area.minX - artRect.minX }
    private var maxX: CGFloat { area.maxX - artRect.maxX }
    private var minY: CGFloat { area.minY }
    private var maxY: CGFloat { max(minY, area.maxY - artRect.height) }
    private func place(_ x: CGFloat, _ y: CGFloat) {
        window.setFrameOrigin(NSPoint(x: max(minX, min(x, maxX)), y: max(minY, min(y, maxY))))
    }
    /// Keeps him on the screen after a change of size or display.
    func settle() { place(window.frame.minX, window.frame.minY) }

    /// true: the whole screen is his. false: only the bottom edge.
    var roam: () -> Bool = { true }
    private var feet: CGFloat?          // where to land if a jump is cut short

    private func animate(_ fps: Double, _ step: @escaping (Double) -> Bool) {
        timer?.invalidate()
        let start = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1 / fps, repeats: true) { [weak self] _ in
            if step(Date().timeIntervalSince(start)) { self?.moved() } else { self?.finish() }
        }
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        feet = nil
        sleeping = false
        pet.look = Look()
    }

    func stop(land: Bool) {
        let landing = feet
        finish()
        speak(nil)
        if land, let y = landing { place(window.frame.minX, y) }
        nextAt = Date().addingTimeInterval(2)
    }

    /// Called once a second.
    func beat(gentle: Bool, away: Bool) {
        if sleeping {
            if !away { stop(land: true); wave(); speak("Ei, you're back!") }
            return
        }
        guard !busy, Date() >= nextAt else { return }
        if !roam() && window.frame.minY > minY + 2 { fall(); return }
        if away { sleep(); return }
        var bag: [Trick] = gentle ? [.walk, .walk, .wave, .phone, .stand]
            : [.walk, .walk, .run, .run, .jump, .flip, .dance, .dance, .wave, .chase, .phone, .phone, .stand, .stand]
        if roam() && !gentle {
            bag += [.top]
            if window.frame.minY > minY + 200 { bag += [.drop, .drop] }
        }
        bag.removeAll { $0 == last }
        let t = bag.randomElement() ?? .walk
        perform(t)
        nextAt = Date().addingTimeInterval(gentle ? .random(in: 14...24) : .random(in: 5...10))
    }

    func perform(_ t: Trick) {
        finish()
        last = t
        settle()
        switch t {
        case .walk: go(to: somewhere(150...400), speed: 48, hop: 2)
        case .run: go(to: somewhere(300...800), speed: 120, hop: 6)
        case .jump: jump(times: Int.random(in: 2...3))
        case .flip: flip()
        case .dance: dance()
        case .wave: wave()
        case .chase:
            // Stops just under the pointer, so he doesn't sit on what you're clicking.
            let m = NSEvent.mouseLocation
            go(to: NSPoint(x: m.x - petSize.width / 2, y: roam() ? m.y - artRect.height - 30 : minY), speed: 135, hop: 6)
        case .top: go(to: NSPoint(x: .random(in: minX...max(minX, maxX)), y: maxY), speed: 80, hop: 3)
        case .drop: fall()
        case .phone: phone()
        case .stand: stand()
        }
        // He doesn't talk on every walk, that would be too much.
        if (t == .walk || t == .run) && Int.random(in: 0..<3) > 0 { return }
        speak(Self.lines[t]?.randomElement())
    }

    /// Stops, waves and says something about what you're doing.
    func remark(_ line: String, then trick: Trick) {
        perform(trick)
        speak(line)
        nextAt = Date().addingTimeInterval(8)
    }

    /// A spot some distance away: anywhere on the screen, or along the bottom.
    private func somewhere(_ far: ClosedRange<CGFloat>) -> NSPoint {
        let o = window.frame.origin
        var best = NSPoint(x: o.x - minX > maxX - o.x ? minX : maxX, y: roam() ? (minY + maxY) / 2 : minY)
        for _ in 0..<40 {
            let p = NSPoint(x: .random(in: minX...max(minX, maxX)), y: roam() ? .random(in: minY...maxY) : minY)
            if far.contains(hypot(p.x - o.x, p.y - o.y)) { best = p; break }
        }
        return best
    }

    private func go(to target: NSPoint, speed: CGFloat, hop: CGFloat) {
        let from = window.frame.origin
        let to = NSPoint(x: max(minX, min(target.x, maxX)), y: max(minY, min(target.y, maxY)))
        let dx = to.x - from.x, dy = to.y - from.y, far = hypot(dx, dy)
        guard far > 20 else { wave(); return }
        let dir: CGFloat = dx < 0 ? -1 : 1
        pet.facingLeft = dir < 0
        let climbing = dy > abs(dx) * 1.2                 // steep way up: arms go too
        let curve = roam() && abs(dx) > 60 ? min(60, far * 0.12) * (Bool.random() ? 1 : -1) : 0
        let stepsPerSecond = Double(speed / petScale) / 32 + 1.5
        animate(24) { [weak self] t in
            guard let self = self else { return false }
            let p = min(1, speed * CGFloat(t) / far)
            // A gentle curve, so he doesn't walk like a ruler.
            self.place(from.x + dx * p, from.y + dy * p + curve * CGFloat(sin(Double(p) * .pi)))
            let s = t * stepsPerSecond
            let odd = Int(s) % 2 == 0
            var l = Look()
            l.pose = climbing ? (odd ? "cheer" : "wave2") : (odd ? "walk1" : "walk2")
            l.lift = abs(CGFloat(sin(s * .pi))) * hop
            l.tilt = climbing ? (odd ? 6 : -6) : hop > 5 ? -5 * dir : 0
            self.pet.look = l
            return p < 1
        }
    }

    private func jump(times: Int) {
        let x = window.frame.minX, y = window.frame.minY, one = 0.78
        animate(30) { [weak self] t in
            guard let self = self else { return false }
            if t >= one * Double(times) { self.place(x, y); return false }
            let p = CGFloat((t / one).truncatingRemainder(dividingBy: 1))
            self.place(x, y + 4 * 75 * petScale * p * (1 - p))
            var l = Look()
            l.pose = p > 0.12 && p < 0.88 ? "cheer" : "stand"
            l.squash = p < 0.1 || p > 0.92 ? 0.9 : 1
            self.pet.look = l
            return true
        }
        feet = y
    }

    private func flip() {
        let x = window.frame.minX, y = window.frame.minY, long = 1.2
        let spin: CGFloat = pet.facingLeft ? -360 : 360
        animate(30) { [weak self] t in
            guard let self = self else { return false }
            if t >= long { self.place(x, y); return false }
            let p = CGFloat(t / long)
            self.place(x, y + 4 * 120 * petScale * p * (1 - p))
            var l = Look()
            l.pose = "cheer"
            l.tilt = spin * p * p * (3 - 2 * p)
            l.lift = 20 * CGFloat(sin(Double(p) * .pi))
            self.pet.look = l
            return true
        }
        feet = y
    }

    private func dance() {
        let x = window.frame.minX, y = window.frame.minY
        animate(20) { [weak self] t in
            guard let self = self else { return false }
            let beat = Int(t * 3)
            let wave = CGFloat(sin(t * 3 * .pi))
            self.place(x + CGFloat(sin(t * .pi * 0.75)) * 22 * petScale, y)
            self.pet.facingLeft = (beat / 8) % 2 == 1
            var l = Look()
            l.pose = ["cheer", "walk1", "cheer", "walk2"][beat % 4]
            l.tilt = wave * 8
            l.lift = abs(wave) * 9
            l.shut = (beat / 4) % 2 == 1
            l.extra = beat % 2 == 0 ? "notes1" : "notes2"
            self.pet.look = l
            return t < 8
        }
    }

    private func wave() {
        animate(8) { [weak self] t in
            guard let self = self else { return false }
            var l = Look()
            l.pose = Int(t * 3.5) % 2 == 0 ? "wave1" : "wave2"
            l.tilt = 3
            self.pet.look = l
            return t < 2.6
        }
    }

    private func stand() {
        animate(4) { [weak self] t in
            guard let self = self else { return false }
            var l = Look()
            l.shut = Int(t * 4) % 14 == 13
            l.tilt = CGFloat(sin(t * 1.2)) * 1.5
            self.pet.look = l
            return t < 7
        }
    }

    private func phone() {
        animate(4) { [weak self] t in
            guard let self = self else { return false }
            var l = Look()
            l.pose = "sit"
            l.shut = Int(t * 4) % 12 == 11
            l.tilt = CGFloat(sin(t * 1.5)) * 2
            self.pet.look = l
            return t < 7
        }
    }

    /// Naps while you are away from the Mac. Almost free to run.
    private func sleep() {
        animate(1) { [weak self] t in
            guard let self = self else { return false }
            var l = Look()
            l.pose = "sit"
            l.shut = true
            l.tilt = 5
            l.extra = Int(t) % 2 == 0 ? "zzz1" : "zzz2"
            self.pet.look = l
            return true
        }
        sleeping = true
    }

    /// Drops to the bottom of the screen and bounces.
    func fall() {
        finish()
        let x = window.frame.minX
        var h = window.frame.minY - minY, v: CGFloat = 0, before = 0.0
        animate(30) { [weak self] t in
            guard let self = self else { return false }
            let dt = CGFloat(min(0.08, t - before))
            before = t
            v -= 1500 * dt
            h += v * dt
            var l = Look()
            l.pose = "cheer"
            if h <= 0 {
                h = 0
                v = -v * 0.38
                l.pose = "stand"
                l.squash = 0.85
                self.place(x, self.minY)
                self.pet.look = l
                return v > 110
            }
            self.place(x, self.minY + h)
            self.pet.look = l
            return true
        }
        nextAt = Date().addingTimeInterval(1.5)
    }
}
