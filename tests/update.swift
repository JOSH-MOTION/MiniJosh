import AppKit
let raw = "https://raw.githubusercontent.com/JOSH-MOTION/MiniJosh/main/version.txt"
func one(_ name: String, _ url: String, _ ua: String?) {
    var q = URLRequest(url: URL(string: url)!); q.cachePolicy = .reloadIgnoringLocalCacheData
    if let ua = ua { q.setValue(ua, forHTTPHeaderField: "User-Agent") }
    let s = DispatchSemaphore(value: 0)
    URLSession(configuration: .ephemeral).dataTask(with: q) { d, a, e in
        print("policy", name, "status", (a as? HTTPURLResponse)?.statusCode ?? -1, String(decoding: (d ?? Data()).prefix(40), as: UTF8.self).replacingOccurrences(of: "\n", with: " ")); s.signal()
    }.resume(); s.wait()
}
func curl(_ url: String) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/curl"); p.arguments = ["-sSL", "-o", "/dev/null", "-w", "policy curl status %{http_code}\n", url]
    fflush(stdout); try! p.run(); p.waitUntilExit()
}
setvbuf(stdout, nil, _IOLBF, 0)
curl(raw)
one("default", raw, nil); one("named", raw, "MiniJosh/4 (Mac)"); one("curl-like", raw, "curl/8.7.1"); curl(raw)
one("github.com/raw", "https://github.com/JOSH-MOTION/MiniJosh/raw/main/version.txt", "MiniJosh/4 (Mac)")
one("api", "https://api.github.com/repos/JOSH-MOTION/MiniJosh/contents/version.txt", "MiniJosh/4 (Mac)")
one("jsdelivr", "https://cdn.jsdelivr.net/gh/JOSH-MOTION/MiniJosh@main/version.txt", nil)
exit(1)
