import AppKit
import Vision

/// The window is bigger than the character so he has room to flip.
let baseArt = NSRect(x: 40, y: 0, width: 120, height: 160)
var petScale: CGFloat = 0.75
var petSize: NSSize { NSSize(width: 200 * petScale, height: 200 * petScale) }
var artRect: NSRect {
    NSRect(x: baseArt.minX * petScale, y: 0, width: baseArt.width * petScale, height: baseArt.height * petScale)
}

/// How he looks at one moment.
struct Look: Equatable {
    var pose = "stand"          // stand walk1 walk2 wave1 wave2 cheer sit
    var shut = false            // eyes closed
    var tilt: CGFloat = 0       // degrees
    var lift: CGFloat = 0       // points up, inside the window
    var squash: CGFloat = 1     // 1 = normal height
    var extra: String?          // notes1 notes2 zzz1 zzz2
}

/// The character. Pictures come from Resources; a photo can replace the head.
final class PetView: NSView {
    var tone = 2 { didSet { needsDisplay = true } }
    var mood: Mood = .happy { didSet { if mood != oldValue { needsDisplay = true } } }
    var blink = false { didSet { if blink != oldValue { needsDisplay = true } } }
    var look = Look() { didSet { if look != oldValue { needsDisplay = true } } }
    var facingLeft = false { didSet { if facingLeft != oldValue { needsDisplay = true } } }
    var face: NSImage? { didSet { needsDisplay = true } }

    var onGrab: () -> Void = {}
    var onClick: () -> Void = {}
    var onDragged: () -> Void = {}
    var makeMenu: () -> NSMenu = { NSMenu() }

    private var cache: [String: NSImage] = [:]
    private var grab: NSPoint?
    private var moved = false

    private func pic(_ n: String) -> NSImage? {
        if let i = cache[n] { return i }
        guard let p = Bundle.main.path(forResource: n, ofType: "png"),
              let i = NSImage(contentsOfFile: p) else { return nil }
        cache[n] = i
        return i
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }

        // Lift and squash from the feet, turn around his middle.
        let sit: CGFloat = look.pose == "sit" ? -18 : 0
        let t = NSAffineTransform()
        t.scaleX(by: petScale, yBy: petScale)
        t.translateX(by: baseArt.midX, yBy: look.lift + sit)
        t.scaleX(by: 2 - look.squash, yBy: look.squash)
        t.translateX(by: 0, yBy: baseArt.height / 2)
        t.rotate(byDegrees: look.tilt)
        t.translateX(by: -baseArt.width / 2, yBy: -baseArt.height / 2)
        t.concat()
        let r = NSRect(origin: .zero, size: baseArt.size)

        NSGraphicsContext.saveGraphicsState()
        if facingLeft {
            let m = NSAffineTransform()
            m.translateX(by: r.width, yBy: 0)
            m.scaleX(by: -1, yBy: 1)
            m.concat()
        }
        pic("body_\(tone)_\(look.pose)")?.draw(in: r)
        if face == nil {
            let shut = blink || look.shut
            let h = shut ? "blink" : mood == .panic ? "panic" : mood == .worried ? "worried" : "happy"
            pic("head_\(tone)_\(h)")?.draw(in: r)
        }
        NSGraphicsContext.restoreGraphicsState()

        if let f = face {                       // never mirrored: it's a real face
            let c = NSRect(x: 21, y: 74, width: 78, height: 78)
            NSColor.white.setFill()
            NSBezierPath(ovalIn: c.insetBy(dx: -3, dy: -3)).fill()
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(ovalIn: c).addClip()
            f.draw(in: c)
            NSGraphicsContext.restoreGraphicsState()
        }
        if let e = look.extra { pic(e)?.draw(in: r) }
        else if mood == .worried { pic("sweat")?.draw(in: r) }
        else if mood == .panic { pic("alarm")?.draw(in: r) }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onGrab()
        grab = event.locationInWindow
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let g = grab, let w = window else { return }
        let m = NSEvent.mouseLocation
        let to = NSPoint(x: m.x - g.x, y: m.y - g.y)
        if !moved && hypot(to.x - w.frame.minX, to.y - w.frame.minY) < 4 { return }
        moved = true
        look.pose = "cheer"                    // dangling from your mouse
        look.tilt = max(-18, min(18, (to.x - w.frame.minX) * -1.5))
        w.setFrameOrigin(to)
    }

    override func mouseUp(with event: NSEvent) {
        grab = nil
        look = Look()
        if moved { onDragged() } else { onClick() }
    }

    override func menu(for event: NSEvent) -> NSMenu? { makeMenu() }
}

func floatingPanel(_ size: NSSize) -> NSPanel {
    let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                    styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered, defer: false)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.level = .floating
    p.hidesOnDeactivate = false
    p.isReleasedWhenClosed = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    return p
}

final class ActionButton: NSButton {
    private var run: () -> Void = {}
    convenience init(_ title: String, _ run: @escaping () -> Void) {
        self.init(frame: .zero)
        self.title = title
        self.run = run
        bezelStyle = .rounded
        target = self
        action = #selector(fire)
    }
    @objc private func fire() { run() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The speech bubble.
final class Bubble {
    private let panel = floatingPanel(NSSize(width: 300, height: 100))
    private var closer: Timer?
    var isShown: Bool { panel.isVisible }
    private(set) var asking = false        // waiting for you to press a button

    private let small: Bool

    /// The small one is for chatter: it never catches your clicks.
    init(small: Bool = false) {
        self.small = small
        panel.hasShadow = true
        panel.ignoresMouseEvents = small
    }

    func show(_ text: String, near pet: NSRect, seconds: Double, buttons: [(String, () -> Void)]) {
        asking = !buttons.isEmpty
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: small ? 12 : 13)
        label.isSelectable = false
        label.preferredMaxLayoutWidth = 280

        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 6
        for (title, run) in buttons {
            row.addArrangedSubview(ActionButton(title) { [weak self] in
                self?.hide()
                run()
            })
        }

        let stack = NSStackView(views: buttons.isEmpty ? [label] : [label, row])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = small ? NSEdgeInsets(top: 7, left: 11, bottom: 7, right: 11)
            : NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let back = NSVisualEffectView()
        back.material = .popover
        back.state = .active
        back.wantsLayer = true
        back.layer?.cornerRadius = 14
        back.layer?.masksToBounds = true
        back.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: back.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            stack.topAnchor.constraint(equalTo: back.topAnchor),
            stack.bottomAnchor.constraint(equalTo: back.bottomAnchor)
        ])
        panel.contentView = back
        panel.setContentSize(stack.fittingSize)

        follow(pet)
        panel.orderFrontRegardless()

        closer?.invalidate()
        closer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.hide() }
    }

    /// Stays next to him when he moves.
    func follow(_ pet: NSRect) {
        let size = panel.frame.size
        let mid = NSPoint(x: pet.midX, y: pet.midY)
        let area = (NSScreen.screens.first { $0.frame.contains(mid) } ?? NSScreen.main)?.visibleFrame ?? pet
        var x = pet.midX - size.width / 2
        x = max(area.minX + 8, min(x, area.maxX - size.width - 8))
        var y = pet.maxY + 4
        if y + size.height > area.maxY { y = max(area.minY + 8, pet.minY - size.height - 4) }
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    func hide() {
        closer?.invalidate()
        asking = false
        panel.orderOut(nil)
    }
}

enum FaceCutter {
    /// Finds the face in a photo and crops a square around it. Runs on this Mac only.
    static func cut(_ url: URL) -> NSImage? {
        guard let img = NSImage(contentsOf: url),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let side0 = min(w, h)
        var box = CGRect(x: (w - side0) / 2, y: (h - side0) / 2, width: side0, height: side0)

        let req = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        let faces = req.results ?? []
        if let f = faces.max(by: { $0.boundingBox.width < $1.boundingBox.width })?.boundingBox {
            // Vision counts from the bottom, CGImage cropping counts from the top.
            let side = min(side0, max(f.width * w, f.height * h) * 1.5)
            let cx = f.midX * w, cy = (1 - f.midY) * h - side * 0.05
            box = CGRect(x: max(0, min(cx - side / 2, w - side)),
                         y: max(0, min(cy - side / 2, h - side)), width: side, height: side)
        }
        guard let crop = cg.cropping(to: box) else { return nil }
        let out = NSImage(size: NSSize(width: 312, height: 312))
        out.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        NSImage(cgImage: crop, size: .zero).draw(in: NSRect(x: 0, y: 0, width: 312, height: 312))
        out.unlockFocus()
        return out
    }
}
