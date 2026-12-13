import AppKit
import Carbon.HIToolbox

/// Text shortcuts: watches typed keys in other apps and, once the last characters spell a trigger,
/// deletes the trigger and types the snippet's text in its place. Only the last few characters are remembered, nothing is stored.
/// Needs Accessibility; password fields are not seen at all (the system hides their keys).
@MainActor final class SnippetExpander {
    static let shared = SnippetExpander()
    /// Marks the key events posted here, so they are not read back as typing.
    private static let mark: Int64 = 0x4253_4e53   // "BSNS"

    private var snippets: [Snippet] = []
    private var monitor: Any?
    private var activation: NSObjectProtocol?
    private var typed = ""

    /// Reloads the snippets; keys are watched only while there is at least one complete snippet.
    func apply() {
        snippets = (Demo.on ? Demo.snippets : decodeSnippets(Prefs.string(Prefs.snippets))).filter { !$0.trigger.isEmpty && !$0.text.isEmpty }
        typed = ""
        // Typing never carries over from one app to the next.
        activation = activation ?? NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SnippetExpander.shared.typed = "" }
        }
        if snippets.isEmpty {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        } else if monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { event in
                MainActor.assumeIsolated { SnippetExpander.shared.handle(event) }
            }
        }
    }

    private func handle(_ event: NSEvent) {
        // A click moves the caret and a shortcut is not typing: both start over.
        guard event.type == .keyDown, event.modifierFlags.intersection([.command, .control]).isEmpty else { typed = ""; return }
        guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != Self.mark else { return }
        typed = snippetTyped(typed, characters: event.characters ?? "", deleting: Int(event.keyCode) == kVK_Delete)
        guard let snippet = snippetMatch(typed, snippets) else { return }
        typed = ""
        replace(snippet.trigger.count, with: snippet.text)
    }

    /// Presses Delete `count` times, then types `text` as Unicode key events.
    /// shortcut: a line break is typed as a key press, so apps that send on Return send there; switch to pasting if multi-line snippets matter.
    private func replace(_ count: Int, with text: String) {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.userData = Self.mark
        func press(_ key: Int, _ string: String? = nil) {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down)
                event?.flags = []
                if let string {
                    let units = Array(string.utf16)
                    event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                }
                event?.post(tap: .cghidEventTap)
            }
        }
        for _ in 0..<count { press(kVK_Delete) }
        // One event carries at most 20 UTF-16 units; characters are never split between events.
        var chunk = ""
        for character in text {
            if chunk.utf16.count + character.utf16.count > 20 { press(0, chunk); chunk = "" }
            chunk.append(character)
        }
        if !chunk.isEmpty { press(0, chunk) }
    }
}
