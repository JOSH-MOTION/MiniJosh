// Runs the real updater against the live download, without needing anyone to click.
import AppKit
let u = Updater()
u.check { r in
    guard let r = r else { print("::error::could not check"); exit(1) }
    print("online version", r.version, "-", r.note)
    u.install(r) { problem in
        if let p = problem { print("::error::\(p)"); exit(1) }
        print("installed by the updater"); Updater.restart()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { exit(0) }
    }
}
NSApplication.shared.run()
