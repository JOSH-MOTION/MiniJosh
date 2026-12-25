// Runs the real updater against the live download, without needing anyone to click.
import AppKit
func look(_ policy: URLRequest.CachePolicy, _ next: @escaping () -> Void) {
    var q = URLRequest(url: URL(string: Updater.home + "version.txt")!)
    q.cachePolicy = policy
    let t = Date()
    URLSession.shared.dataTask(with: q) { d, a, e in
        let h = a as? HTTPURLResponse
        print("policy", policy.rawValue, "status", h?.statusCode ?? -1, "bytes", d?.count ?? -1, "seconds", Date().timeIntervalSince(t), "error", e.map { "\($0)" } ?? "none")
        if h?.statusCode != 200, let d = d { print(String(decoding: d.prefix(200), as: UTF8.self)) }
        next()
    }.resume()
}
let u = Updater()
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
look(.reloadIgnoringLocalCacheData) { look(.useProtocolCachePolicy) { DispatchQueue.main.async { go() } } }
NSApplication.shared.run()
