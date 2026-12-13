import Foundation

/// One copied thing: text, or an image kept as `<digest>.png` next to the history file.
struct ClipEntry: Codable, Equatable, Identifiable {
    var id = UUID()
    var date: Date
    var text: String?
    var digest: String?     // SHA-256 of the image's PNG data, also its file name
    var width = 0
    var height = 0
    var app: String?        // bundle id of the app in front when it was copied

    func sameContent(as other: ClipEntry) -> Bool {
        text != nil ? text == other.text : digest != nil && digest == other.digest
    }
}

/// How long a copy stays in the history.
let clipKeep: TimeInterval = 7 * 24 * 3600

/// The history without anything older than a week and, when `entry` is given, with it on top in place of an earlier copy of the same content.
func clipHistory(_ entries: [ClipEntry], adding entry: ClipEntry? = nil, now: Date) -> [ClipEntry] {
    let kept = entries.filter { now.timeIntervalSince($0.date) < clipKeep }
    guard let entry else { return kept }
    return [entry] + kept.filter { !$0.sameContent(as: entry) }
}

/// The newest `limit` entries whose text contains `query` (any case); an empty query matches everything, images included.
func clipMatches(_ entries: [ClipEntry], query: String, limit: Int) -> [ClipEntry] {
    let query = query.trimmingCharacters(in: .whitespaces)
    let found = query.isEmpty ? entries : entries.filter { $0.text?.localizedCaseInsensitiveContains(query) ?? false }
    return Array(found.prefix(limit))
}
