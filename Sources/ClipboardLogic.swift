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
    var pinned: Bool?       // true = a pinned copy: it never expires and lists first

    var isNote: Bool { note == true }
    var isPinned: Bool { pinned == true }
    static let noteApp = "note"   // `app` of a copy that came from pasting a note

    func sameContent(as other: ClipEntry) -> Bool {
        text != nil ? text == other.text : digest != nil && digest == other.digest
    }
}

/// How long a copy stays in the history.
let clipKeep: TimeInterval = 7 * 24 * 3600

/// The history without copies older than a week (notes and pinned copies stay) and, when `entry` is given, with it on top
/// in place of an earlier one of its kind with the same content, keeping that one's pin.
func clipHistory(_ entries: [ClipEntry], adding entry: ClipEntry? = nil, now: Date) -> [ClipEntry] {
    let kept = entries.filter { $0.isNote || $0.isPinned || now.timeIntervalSince($0.date) < clipKeep }
    guard var entry else { return kept }
    let same = { (e: ClipEntry) in e.isNote == entry.isNote && e.sameContent(as: entry) }
    if kept.contains(where: { same($0) && $0.isPinned }) { entry.pinned = true }
    return [entry] + kept.filter { !same($0) }
}

/// What the Copies tab lists: the newest note first (when `lastNote` is on and it matches the query), then the newest copy,
/// the pinned ones and the rest, without a repeat of that note's text.
func clipCopies(_ entries: [ClipEntry], query: String, limit: Int, lastNote: Bool) -> [ClipEntry] {
    let note = lastNote ? clipMatches(entries, query: query, limit: 1, notes: true).first : nil
    var copies = clipMatches(entries, query: query, limit: .max, notes: false)
    if let note { copies.removeAll { $0.sameContent(as: note) } }
    let newest = copies.map(\.date).max()
    if let i = copies.firstIndex(where: { $0.date == newest }) { copies.insert(copies.remove(at: i), at: 0) }
    return Array(((note.map { [$0] } ?? []) + copies).prefix(limit))
}

/// The Cmd-digit of a row: with the last note on top of the Copies tab it is ⌘0 and the copies are ⌘1-9, otherwise the rows are ⌘1-9.
func clipShortcut(_ index: Int, noteFirst: Bool) -> Int? {
    let digit = noteFirst ? index : index + 1
    return digit <= 9 ? digit : nil
}

/// The row a Cmd-digit pastes; the inverse of `clipShortcut`.
func clipIndex(digit: Int, noteFirst: Bool) -> Int? { noteFirst ? digit : digit == 0 ? nil : digit - 1 }

/// The newest `limit` entries whose text contains `query` (any case); an empty query matches everything, images included.
/// `notes` narrows the list to notes (true) or to copies (false).
func clipMatches(_ entries: [ClipEntry], query: String, limit: Int, notes: Bool? = nil) -> [ClipEntry] {
    let entries = (notes.map { wanted in entries.filter { $0.isNote == wanted } } ?? entries)
        .sorted { $0.isPinned && !$1.isPinned }   // stable: pinned first, newest first within each
    let query = query.trimmingCharacters(in: .whitespaces)
    let found = query.isEmpty ? entries : entries.filter { $0.text?.localizedCaseInsensitiveContains(query) ?? false }
    return Array(found.prefix(limit))
}

/// Text as the HTML the Notes app keeps a note's body in: one block, line breaks kept.
func noteHTML(_ text: String) -> String {
    let escaped = text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    return "<div>" + escaped.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "<br>") + "</div>"
}

/// AppleScript that puts `text` at the end of the Notes note called `title`; the note is made when there is none.
/// A note's name is its first line, so a new note starts with the title as a heading.
/// shortcut: deleted notes are skipped by the folder's scripting name "Recently Deleted", which Notes reports in English
/// on a Polish system too; check other accounts and languages if a deleted note ever gets the text.
/// shortcut: appending rewrites the note's whole body, which may drop what HTML cannot carry (checklists, attachments);
/// move to a note per entry if people keep more than text in that note.
func notesAppendScript(title: String, text: String) -> String {
    """
    tell application "Notes"
        set target to missing value
        repeat with f in folders
            if name of f is not "Recently Deleted" then
                set found to (notes of f whose name is \(appleScriptString(title)))
                if found is not {} then
                    set target to item 1 of found
                    exit repeat
                end if
            end if
        end repeat
        if target is missing value then
            make new note with properties {body:\(appleScriptString("<div><h1>" + noteHTML(title).dropFirst(5).dropLast(6) + "</h1></div>" + noteHTML(text)))}
        else
            set body of target to (body of target) & \(appleScriptString(noteHTML(text)))
        end if
    end tell
    """
}

/// Whether a copy carries formatting that can be dropped: styled text next to the plain one. A copy with a picture (cells, drawings) is left alone.
func hasFormatting(_ types: [String]) -> Bool {
    types.contains { ["public.rtf", "com.apple.flat-rtfd", "public.html", "com.apple.webarchive"].contains($0) } && !hasPicture(types)
}

func hasPicture(_ types: [String]) -> Bool { types.contains { ["public.png", "public.tiff", "public.jpeg"].contains($0) } }

/// A copied web address without its tracking parameters; nil when the text is not a single address or has none of them.
/// Everything else in the address stays exactly as it was.
func cleanLink(_ text: String) -> String? {
    let link = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !link.contains(where: \.isWhitespace), let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased()),
          let host = url.host()?.lowercased() else { return nil }
    let parts = link.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
    let address = parts[0].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
    guard address.count == 2 else { return nil }
    let query = address[1].split(separator: "&", omittingEmptySubsequences: false)
    let kept = query.filter { !isTracking($0.prefix { $0 != "=" }.lowercased(), host: host) }
    guard kept.count < query.count else { return nil }
    return address[0] + (kept.isEmpty ? "" : "?" + kept.joined(separator: "&")) + (parts.count == 2 ? "#" + parts[1] : "")
}

private let trackingNames: Set<String> = ["fbclid", "gclid", "gclsrc", "gbraid", "wbraid", "dclid", "gad_source", "gad_campaignid", "srsltid", "msclkid", "yclid",
                                          "twclid", "ttclid", "li_fat_id", "igsh", "igshid", "mc_cid", "mc_eid", "_hsenc", "_hsmi", "mkt_tok", "vero_id"]

private func isTracking(_ name: String, host: String) -> Bool {
    if name.hasPrefix("utm_") || trackingNames.contains(name) { return true }
    // "si" is a share tag only on these sites.
    return name == "si" && ["youtube.com", "youtu.be", "spotify.com"].contains { host == $0 || host.hasSuffix("." + $0) }
}

/// Texts of the marked entries, one under another in the order they were marked; nil when none is left.
func clipMerged(_ entries: [ClipEntry], marked: [UUID]) -> String? {
    let texts = marked.compactMap { id in entries.first { $0.id == id }?.text }
    return texts.isEmpty ? nil : texts.joined(separator: "\n")
}
