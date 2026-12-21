import Foundation

/// Where a strip module sits: its page (scroll card, from 1) and order within it.
struct LayoutEntry: Equatable {
    var module: String
    var page: Int
}

enum Layouts {
    static let left = [LayoutEntry(module: "privacy", page: 1), LayoutEntry(module: "output", page: 1), LayoutEntry(module: "silent", page: 1), LayoutEntry(module: "mic", page: 1),
                       LayoutEntry(module: "awake", page: 1), LayoutEntry(module: "pomodoro", page: 1),
                       LayoutEntry(module: "music", page: 2), LayoutEntry(module: "mirror", page: 2), LayoutEntry(module: "batteries", page: 3), LayoutEntry(module: "cpu", page: 3), LayoutEntry(module: "ram", page: 3),
                       LayoutEntry(module: "net", page: 3), LayoutEntry(module: "picker", page: 3)]
    static let right = [LayoutEntry(module: "agents", page: 1), LayoutEntry(module: "tray", page: 1), LayoutEntry(module: "pomodoro", page: 1),
                        LayoutEntry(module: "calendar", page: 2), LayoutEntry(module: "weather", page: 2),
                        LayoutEntry(module: "ghReviews", page: 3), LayoutEntry(module: "ghPulls", page: 3), LayoutEntry(module: "ghCommits", page: 3), LayoutEntry(module: "ghContributions", page: 3)]
}

/// "module:page" lines in order; unknown modules dropped, missing ones added on their default page.
func parseLayout(_ text: String, defaults: [LayoutEntry]) -> [LayoutEntry] {
    let known = Set(defaults.map(\.module))
    var entries: [LayoutEntry] = []
    for line in text.split(separator: "\n") {
        let parts = line.split(separator: ":")
        guard parts.count == 2, let page = Int(parts[1]), page > 0 else { continue }
        let module = String(parts[0])
        if known.contains(module), !entries.contains(where: { $0.module == module }) { entries.append(LayoutEntry(module: module, page: page)) }
    }
    entries += defaults.filter { d in !entries.contains { $0.module == d.module } }
    return compactPages(entries)
}

func layoutText(_ entries: [LayoutEntry]) -> String {
    entries.map { "\($0.module):\($0.page)" }.joined(separator: "\n")
}

/// Modules per page, pages in order, the list order kept inside a page.
func layoutPages(_ entries: [LayoutEntry]) -> [[String]] {
    Set(entries.map(\.page)).sorted().map { page in entries.filter { $0.page == page }.map(\.module) }
}

/// Pages renumbered 1, 2, 3... so a page emptied by a move disappears.
func compactPages(_ entries: [LayoutEntry]) -> [LayoutEntry] {
    let order = Set(entries.map(\.page)).sorted()
    return entries.map { LayoutEntry(module: $0.module, page: (order.firstIndex(of: $0.page) ?? 0) + 1) }
}

/// Moves a module to `page` (past the last page = a new one), in front of `before` or at the page's end.
func moveModule(_ entries: [LayoutEntry], _ module: String, toPage page: Int, before: String? = nil) -> [LayoutEntry] {
    guard module != before else { return entries }
    var rest = entries.filter { $0.module != module }
    let moved = LayoutEntry(module: module, page: page)
    if let before, let index = rest.firstIndex(where: { $0.module == before }) {
        rest.insert(LayoutEntry(module: module, page: rest[index].page), at: index)
    } else if let last = rest.lastIndex(where: { $0.page == page }) {
        rest.insert(moved, at: last + 1)
    } else {
        rest.append(moved)
    }
    return compactPages(rest)
}

/// A page's modules as cards of at most `max` icons. A module moves to the next card whole; only one larger than a card is split.
func splitPage<Item>(_ modules: [[Item]], max: Int) -> [[Item]] {
    var cards: [[Item]] = []
    for module in modules where !module.isEmpty {
        if let last = cards.last, last.count + module.count <= max {
            cards[cards.count - 1] += module
        } else {
            cards += stride(from: 0, to: module.count, by: max).map { Array(module[$0..<min($0 + max, module.count)]) }
        }
    }
    return cards
}
