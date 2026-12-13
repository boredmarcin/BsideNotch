import Foundation

/// "v0.1.10" vs "0.1.9": numeric parts compared in order, missing parts count as 0.
func isNewer(_ remote: String, than local: String) -> Bool {
    func parts(_ v: String) -> [Int] {
        v.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").map { Int($0) ?? 0 }
    }
    let r = parts(remote), l = parts(local)
    for i in 0..<max(r.count, l.count) {
        let a = i < r.count ? r[i] : 0, b = i < l.count ? l[i] : 0
        if a != b { return a > b }
    }
    return false
}

/// Only a GitHub page of this repository is ever opened from the update notice.
func isReleasePage(_ url: URL) -> Bool {
    url.scheme == "https" && url.host() == "github.com" && url.path().hasPrefix("/boredmarcin/BsideNotch/")
}

/// Latest GitHub release of this app: tag and page, or nil when the request fails.
enum UpdateCheck {
    static let latestURL = URL(string: "https://api.github.com/repos/boredmarcin/BsideNotch/releases/latest")!

    nonisolated static func latest() async -> (version: String, page: URL)? {
        var request = URLRequest(url: latestURL, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)), isReleasePage(page) else { return nil }
        return (tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV")), page)
    }
}
