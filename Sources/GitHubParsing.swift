import Foundation

/// One pull request as a bubble line.
struct GitHubPull: Equatable {
    var title: String
    var repo: String      // "owner/name"
    var number: Int
    var checks: String?   // "SUCCESS" | "FAILURE" | "ERROR" | "PENDING" | "EXPECTED"; nil = no checks
    var review: String?   // "APPROVED" | "CHANGES_REQUESTED" | "REVIEW_REQUIRED"; nil = no review asked
}

/// What the GitHub page shows, from one GraphQL answer.
struct GitHubSummary: Equatable {
    var login = ""
    var reviews: [GitHubPull] = []   // pull requests waiting for the user's review
    var reviewCount = 0
    var mine: [GitHubPull] = []      // the user's open pull requests
    var mineCount = 0
    var commitsToday = 0
    var commitRepos: [String] = []   // "name 5", most commits first
    var yearTotal = 0
    var days: [Int] = []             // contributions per day, oldest first, ending today
    var streak: Int {                // days in a row with a contribution; a still empty today does not break it
        var rest = days[...]
        if rest.last == 0 { rest = rest.dropLast() }
        return rest.reversed().prefix { $0 > 0 }.count
    }
}

/// The query `gitHubSummary` reads; `$from` is the start of today.
let gitHubQuery = """
query($from: DateTime!) {
  viewer {
    login
    year: contributionsCollection { contributionCalendar { totalContributions weeks { contributionDays { contributionCount } } } }
    today: contributionsCollection(from: $from) {
      totalCommitContributions
      commitContributionsByRepository(maxRepositories: 4) { repository { name } contributions { totalCount } }
    }
  }
  reviews: search(query: "is:pr is:open review-requested:@me archived:false", type: ISSUE, first: 5) { issueCount nodes { ...pull } }
  mine: search(query: "is:pr is:open author:@me archived:false", type: ISSUE, first: 5) { issueCount nodes { ...pull } }
}
fragment pull on PullRequest {
  title number reviewDecision repository { nameWithOwner }
  commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
}
"""

/// The summary in a GraphQL answer to `gitHubQuery`; nil when the answer is not one (bad token, error).
func gitHubSummary(_ data: Data) -> GitHubSummary? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let body = root["data"] as? [String: Any], let viewer = body["viewer"] as? [String: Any],
          let login = viewer["login"] as? String else { return nil }
    var summary = GitHubSummary(login: login)
    func pulls(_ key: String) -> (Int, [GitHubPull]) {
        let search = body[key] as? [String: Any] ?? [:]
        let list = (search["nodes"] as? [[String: Any]] ?? []).compactMap { node -> GitHubPull? in
            guard let title = node["title"] as? String, let number = node["number"] as? Int else { return nil }
            let commit = ((node["commits"] as? [String: Any])?["nodes"] as? [[String: Any]])?.first?["commit"] as? [String: Any]
            return GitHubPull(title: title, repo: (node["repository"] as? [String: Any])?["nameWithOwner"] as? String ?? "", number: number,
                              checks: (commit?["statusCheckRollup"] as? [String: Any])?["state"] as? String,
                              review: node["reviewDecision"] as? String)
        }
        return (search["issueCount"] as? Int ?? list.count, list)
    }
    (summary.reviewCount, summary.reviews) = pulls("reviews")
    (summary.mineCount, summary.mine) = pulls("mine")
    if let calendar = (viewer["year"] as? [String: Any])?["contributionCalendar"] as? [String: Any] {
        summary.yearTotal = calendar["totalContributions"] as? Int ?? 0
        summary.days = (calendar["weeks"] as? [[String: Any]] ?? []).flatMap { $0["contributionDays"] as? [[String: Any]] ?? [] }
            .map { $0["contributionCount"] as? Int ?? 0 }
    }
    if let today = viewer["today"] as? [String: Any] {
        summary.commitsToday = today["totalCommitContributions"] as? Int ?? 0
        summary.commitRepos = (today["commitContributionsByRepository"] as? [[String: Any]] ?? []).compactMap { entry in
            guard let name = (entry["repository"] as? [String: Any])?["name"] as? String,
                  let count = (entry["contributions"] as? [String: Any])?["totalCount"] as? Int else { return nil }
            return "\(name) \(count)"
        }
    }
    return summary
}

/// Whether GitHub turned the token down (wrong, expired, missing scopes), as opposed to a passing server error or rate limit.
func gitHubRefused(status: Int, _ data: Data) -> Bool {
    if status == 401 { return true }
    let errors = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["errors"] as? [[String: Any]] ?? []
    return errors.contains { ["INSUFFICIENT_SCOPES", "FORBIDDEN"].contains($0["type"] as? String) }
}
