import Foundation
import Observation
import Security

/// Pull requests, today's commits and contributions of the signed-in GitHub account, read every five minutes
/// while the GitHub page is on. The token comes from the GitHub CLI (`gh auth token`) or from the Keychain.
@MainActor @Observable final class GitHubMonitor {
    static let shared = GitHubMonitor()
    private(set) var summary: GitHubSummary?
    private(set) var problem: String?   // why there is no summary, for the settings
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private var timer: Timer?

    func apply() {
        timer?.invalidate()
        timer = nil
        if Demo.on { summary = Demo.github; onChange(); return }
        guard Prefs.bool(Prefs.github) else { summary = nil; problem = nil; onChange(); return }
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.read() }
        }
        Task { await read() }
    }

    private func read() async {
        let useCLI = Prefs.string(Prefs.githubAuth) != "token"
        guard let token = useCLI ? await Self.cliToken() : Self.savedToken, !token.isEmpty else {
            summary = nil
            problem = useCLI ? String(localized: "GitHub CLI is not installed or not signed in (run gh auth login)") : String(localized: "No token saved")
            return onChange()
        }
        var request = URLRequest(url: URL(string: "https://api.github.com/graphql")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let from = ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: Date()))
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["query": gitHubQuery, "variables": ["from": from]])
        guard let (data, response) = try? await URLSession.shared.data(for: request) else {
            problem = String(localized: "GitHub could not be reached")   // the last summary stays while offline
            return
        }
        guard let found = gitHubSummary(data) else {
            guard gitHubRefused(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data) else {
                problem = String(localized: "GitHub could not be reached")   // a server error: the last summary stays
                return
            }
            summary = nil
            problem = String(localized: "GitHub did not accept the token")
            return onChange()
        }
        problem = nil
        if found != summary { summary = found; onChange() }
    }

    /// Token of the account the GitHub CLI is signed in to; nil when `gh` is missing or signed out.
    private static func cliToken() async -> String? {
        guard let path = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(where: FileManager.default.isExecutableFile) else { return nil }
        return await Task.detached {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = ["auth", "token", "--hostname", "github.com"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }

    // MARK: Token in the Keychain

    private static let keychain: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                                  kSecAttrService as String: "com.boredmarcin.BsideNotch.github"]

    static var savedToken: String? {
        var query = keychain
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves the token, or removes it when empty.
    static func save(token: String) {
        SecItemDelete(keychain as CFDictionary)
        guard !token.isEmpty else { return }
        var item = keychain
        item[kSecValueData as String] = Data(token.utf8)
        SecItemAdd(item as CFDictionary, nil)
    }
}
