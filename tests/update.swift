// Runs the real updater against the live download, without needing anyone to click.
import AppKit
setvbuf(stdout, nil, _IOLBF, 0)
let u = Updater()
let real = Updater.homes
func go() {
    u.check { r in
        guard let r = r else { print("::error::could not check"); exit(1) }
        print("online version", r.version, "-", r.note)
        u.install(r) { problem in
            if let p = problem { print("::error::\(p)"); exit(1) }
            print("installed by the updater"); Updater.restart()
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { exit(0) }
        }
    }
}
// First pretend GitHub refuses, to prove the mirror works.
Updater.homes[0] = "https://raw.githubusercontent.com/JOSH-MOTION/not-there/main/"
u.check { r in
    print("online through the mirror:", r.map { "version \($0.version)" } ?? "nothing")
    if r == nil { print("::error::mirror failed"); exit(1) }
    Updater.homes = real
    go()
}
NSApplication.shared.run()
