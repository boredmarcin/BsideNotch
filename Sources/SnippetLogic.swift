import Foundation

/// A text shortcut: typing `trigger` anywhere replaces it with `text`.
struct Snippet: Codable, Equatable, Identifiable {
    var id = UUID()
    var trigger = ""
    var text = ""
}

/// How many typed characters are remembered; also the longest trigger that can match.
let snippetMemory = 32

/// The remembered tail of what was typed, after one more key: a printable character is appended, Delete drops the last one,
/// anything else (Return, Tab, arrows, Escape, function keys) starts over.
func snippetTyped(_ typed: String, characters: String, deleting: Bool) -> String {
    if deleting { return String(typed.dropLast()) }
    guard characters.count == 1, let scalar = characters.unicodeScalars.first,
          scalar.value >= 0x20, scalar.value != 0x7F, !(0xF700...0xF8FF).contains(scalar.value) else { return "" }
    return String((typed + characters).suffix(snippetMemory))
}

/// The snippet whose trigger the typed text ends with; the longest trigger wins, incomplete snippets never match.
func snippetMatch(_ typed: String, _ snippets: [Snippet]) -> Snippet? {
    snippets.filter { !$0.trigger.isEmpty && !$0.text.isEmpty && typed.hasSuffix($0.trigger) }.max { $0.trigger.count < $1.trigger.count }
}

func decodeSnippets(_ json: String) -> [Snippet] {
    (try? JSONDecoder().decode([Snippet].self, from: Data(json.utf8))) ?? []
}

func encodeSnippets(_ snippets: [Snippet]) -> String {
    (try? JSONEncoder().encode(snippets)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
}
