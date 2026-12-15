import Foundation

/// One copied thing: text, or an image kept as `<digest>.png` next to the history file. A quick note is a text entry typed by hand.
struct ClipEntry: Codable, Equatable, Identifiable {
    var id = UUID()
    var date: Date
    var text: String?
    var digest: String?     // SHA-256 of the image's PNG data, also its file name
    var width = 0
    var height = 0
    var app: String?        // bundle id of the app in front when it was copied
    var note: Bool?         // true = a quick note: it never expires

    var isNote: Bool { note == true }
    static let noteApp = "note"   // `app` of a copy that came from pasting a note

    func sameContent(as other: ClipEntry) -> Bool {
        text != nil ? text == other.text : digest != nil && digest == other.digest
    }
}

/// How long a copy stays in the history.
let clipKeep: TimeInterval = 7 * 24 * 3600

/// The history without copies older than a week (notes stay) and, when `entry` is given, with it on top in place of
/// an earlier one of its kind with the same content.
func clipHistory(_ entries: [ClipEntry], adding entry: ClipEntry? = nil, now: Date) -> [ClipEntry] {
    let kept = entries.filter { $0.isNote || now.timeIntervalSince($0.date) < clipKeep }
    guard let entry else { return kept }
    return [entry] + kept.filter { $0.isNote != entry.isNote || !$0.sameContent(as: entry) }
}

/// What the Copies tab lists: the newest note first (when `lastNote` is on and it matches the query), then the copies
/// without a repeat of that note's text.
func clipCopies(_ entries: [ClipEntry], query: String, limit: Int, lastNote: Bool) -> [ClipEntry] {
    let copies = clipMatches(entries, query: query, limit: limit, notes: false)
    guard lastNote, let note = clipMatches(entries, query: query, limit: 1, notes: true).first else { return copies }
    return [note] + copies.filter { !$0.sameContent(as: note) }.prefix(limit - 1)
}

/// The newest `limit` entries whose text contains `query` (any case); an empty query matches everything, images included.
/// `notes` narrows the list to notes (true) or to copies (false).
func clipMatches(_ entries: [ClipEntry], query: String, limit: Int, notes: Bool? = nil) -> [ClipEntry] {
    let entries = notes.map { wanted in entries.filter { $0.isNote == wanted } } ?? entries
    let query = query.trimmingCharacters(in: .whitespaces)
    let found = query.isEmpty ? entries : entries.filter { $0.text?.localizedCaseInsensitiveContains(query) ?? false }
    return Array(found.prefix(limit))
}
