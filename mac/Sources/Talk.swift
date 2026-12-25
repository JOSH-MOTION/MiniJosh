import Foundation

enum Kind: String, CaseIterable { case movie, browser, photo, video, code, music, chat, call, office, ai }

/// Decides when to comment on what you are doing. It only knows app names, never what is inside them.
final class Companion {
    // What he says. Add your own lines here.
    static let words: [(kind: Kind, match: [String], lines: [String])] = [
        (.movie, ["vlc", "iina", "quicktime", "mpc-hc", "potplayer", "wmplayer", "media player", "netflix", "=tv", "=video.ui", "=mpv"],
         ["Eii chale, what movie is that? Make we watch errr!", "Ei, is it sweet? Let me sit and watch small.", "Chale, where is the popcorn?", "Who is the bad guy in this one?"]),
        (.browser, ["chrome", "safari", "firefox", "msedge", "microsoft edge", "brave", "=arc", "=opera"],
         ["Eii, you opened {app}! Chale, try search good things ooo.", "{app} time! Don't open 50 tabs ooo, the memory will cry.", "What are we searching today, chale?"]),
        (.photo, ["photoshop", "lightroom", "illustrator", "capture one", "captureone", "joshgrade"],
         ["Ei, editing time! Save small small ooo.", "Chale, make the skin tones clean wai.", "{app} is open. This one will be a fine picture!"]),
        (.video, ["premiere", "after effects", "afterfx", "resolve", "final cut", "capcut"],
         ["Video work! This one is heavy ooo. Close the apps you're not using.", "Ei, director! Save before you export wai."]),
        (.code, ["visual studio", "xcode", "cursor", "android studio", "antigravity", "devenv", "=code"],
         ["Let's code, chale! Commit small small ooo.", "Ei, who wrote this bug? Let's fix it.", "{app} is open. Today we build something big!"]),
        (.music, ["spotify", "itunes", "=music"],
         ["Ei, play the jam! Let me dance small.", "Chale, increase the volume small!"]),
        (.chat, ["whatsapp", "telegram", "discord", "slack", "=messages"],
         ["Who are we chatting with, chale?", "Reply them quick, then come back to work ooo."]),
        (.call, ["zoom", "facetime", "teams"],
         ["You're on a call ooo. Let me be quiet."]),
        (.office, ["microsoft word", "winword", "excel", "powerpoint", "powerpnt", "keynote", "=pages", "=numbers"],
         ["Office work! Press save small small ooo.", "Chale, let's finish this one today."]),
        (.ai, ["claude", "chatgpt"],
         ["Ei, you're talking to {app}! Ask good questions ooo."])
    ]
    static let save = "Chale, have you saved? Press {key} now now."
    static let rest = ["Chale, you've been here for {h} hours. Stand up small, drink water.", "{h} hours on the machine! Rest your eyes small wai."]
    static let late = ["Chale, it's late ooo. Save your work and go and sleep small."]
    static let warm = ["The machine is getting warm small. Save your work wai."]

    struct Remark { let line: String; let kind: Kind? }

    private var said: [String: Double] = [:]
    private var lastAt = -1e9, before = -1e9
    private var front = "", since = 0.0
    private var work = 0.0, sitting = 0.0, restAt = 7200.0

    /// Matches part of the name, or the whole name when written with "=".
    static func kind(of app: String) -> Kind? {
        let n = app.lowercased()
        return words.first { w in w.match.contains { $0.hasPrefix("=") ? n == $0.dropFirst() : n.contains($0) } }?.kind
    }

    /// "Adobe Photoshop 2024" -> "Photoshop"
    static func short(_ app: String) -> String {
        app.split(separator: " ").filter { !["Google", "Microsoft", "Adobe"].contains($0) && Int($0) == nil }.joined(separator: " ")
    }

    private func ready(_ key: String, _ now: Double, every: Double) -> Bool {
        guard now - (said[key] ?? -1e9) >= every else { return false }
        said[key] = now
        lastAt = now
        return true
    }

    /// Call every few seconds. `now` is in seconds.
    func look(app: String, movie: Bool, hot: Bool, warm: Bool, hour: Int, away: Double, key: String, now: Double) -> Remark? {
        let gap = min(15, max(0, now - before))
        before = now
        if away > 300 { sitting = 0; restAt = 7200 } else { sitting += gap }
        guard away < 120 || movie else { return nil }
        if app != front { front = app; since = now }
        let kind: Kind? = movie ? .movie : Self.kind(of: app)
        if [.photo, .video, .code, .office].contains(kind) { work += gap }
        guard now - since >= 3, now - lastAt >= 40 else { return nil }

        if let k = kind, ready(k == .movie ? "movie" : app, now, every: k == .movie ? 1500 : 2700) {
            let l = Self.words.first { $0.kind == k }!.lines.randomElement()!
            return Remark(line: l.replacingOccurrences(of: "{app}", with: Self.short(app)), kind: k)
        }
        if kind == .call || kind == .movie { return nil }          // don't nag during these
        if warm && !hot && ready("warm", now, every: 3600) { return Remark(line: Self.warm.randomElement()!, kind: nil) }
        if work >= 2700 { work = 0; lastAt = now; return Remark(line: Self.save.replacingOccurrences(of: "{key}", with: key), kind: nil) }
        if sitting >= restAt {
            let h = Int(sitting / 3600)
            restAt = sitting + 3600
            lastAt = now
            return Remark(line: Self.rest.randomElement()!.replacingOccurrences(of: "{h}", with: String(h)), kind: nil)
        }
        if (hour >= 23 || hour < 5) && ready("late", now, every: 28800) { return Remark(line: Self.late.randomElement()!, kind: nil) }
        return nil
    }
}

/// Clear advice, with numbered steps.
enum Advice {
    static func steps(_ s: [String]) -> String { s.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n") }

    static func heat(busy: String?, screen: Bool) -> String {
        var s = ["Put the laptop on a hard table, not on a bed, cloth or your lap, so cool air can pass under it.",
                 "Don't cover the back or the sides where the hot air comes out."]
        if let b = busy { s.append("Close or pause \(b). It's working the hardest.") }
        if screen { s.append("Set the HDMI screen to 1080p, or unplug it for some time.") }
        return "Chale, save your work ooo! The machine is heating up, and it slows itself down to cool.\n\nDo this:\n" + steps(s)
    }
}
