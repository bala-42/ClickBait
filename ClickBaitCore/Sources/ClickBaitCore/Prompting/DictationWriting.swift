import Foundation

/// fn+⌃ writing (user's ask, 2026-10-25): the one hotkey that types also writes. What was said
/// is either words to type, as before, or a request ("reply to this email", "give it to me in
/// point form", "make this shorter" over a selection) that the local model carries out. Decided by
/// fixed rules on the words, never the model, and when in doubt the words are typed. "type …"
/// always types.
public enum DictationWriting {
    /// What the request works on.
    public enum Subject: String, Sendable, Equatable {
        /// The text selected when fn+⌃ was pressed: rewritten in its place.
        case selection
        /// What ClickBait wrote last, just now, in this field: replaced.
        case lastResult
        /// The draft in the field: rewritten in its place.
        case field
        /// Nothing to rework: written new at the caret, from what's on screen (the email it replies to).
        case screen
        /// A command for the terminal (`ShellCommand`): typed at the caret, never run.
        case command
    }

    public enum Plan: Sendable, Equatable {
        case type(String)
        case write(instruction: String, subject: Subject)
    }

    /// Verbs that open a request, when what follows fits ("write a note", not "write that down").
    static let requestVerbs: Set = ["reply", "respond", "write", "draft", "compose", "rewrite", "rephrase", "summarise",
                                    "summarize", "translate", "shorten", "expand", "proofread", "paraphrase", "answer"]
    /// Verbs that are a request only with a reference and a shape ("make it shorter", not "make it by six").
    static let referringVerbs: Set = ["make", "turn", "put", "give", "convert", "change", "format", "fix", "list", "clean"]
    /// More that are requests about a selection.
    static let selectionVerbs: Set = ["simplify", "correct", "improve", "reword", "soften", "tighten", "remove", "add", "replace"]
    /// How it should look or sound ("in point form", "more formal").
    static let shapes = ["point form", "points", "bullet points", "bullets", "bulleted", "numbered list", "a list",
                         "a table", "one line", "one sentence", "shorter", "longer", "more formal", "less formal",
                         "formal", "friendlier", "more casual", "casual", "simpler", "more polite", "professional",
                         "clearer", "punchier", "grammar", "spelling", "typos",
                         "in spanish", "in french", "in german", "in malay", "in chinese", "in mandarin", "in tamil",
                         "in japanese", "in korean", "in hindi", "in english", "in arabic", "in italian", "in portuguese"]
    /// Words that point back at something ("it", "this").
    static let references: Set = ["it", "this", "that", "these", "those", "them", "everything", "all"]
    /// Said before a request without changing it.
    static let politeness: Set = ["please", "can", "could", "you", "now", "ok", "okay"]

    /// `toAssistant`: the field is a prompt to an AI or a terminal (`Dictation.talksToAssistant`), where
    /// "write a test" and "make it blue" are the words to type, not a request for Deckhand.
    public static func plan(heard: String, hasSelection: Bool, hasLastResult: Bool, fieldHasText: Bool, toAssistant: Bool = false, inTerminal: Bool = false) -> Plan {
        let said = ImpliedPointer.normalized(heard).split(separator: " ").map(String.init)
        // "type …": always the words, as said.
        if said.first == "type" {
            let rest = heard.drop { !$0.isWhitespace }.trimmingCharacters(in: .whitespaces)
            return .type(rest.isEmpty ? heard : rest)
        }
        if inTerminal, ShellCommand.isAsked(heard) { return .write(instruction: heard, subject: .command) }
        let words = Array(said.drop { politeness.contains($0) })
        guard let first = words.first else { return .type(heard) }
        let text = " " + words.joined(separator: " ") + " "
        let refers = words.contains { references.contains($0) }
        let shaped = shapes.contains { text.contains(" " + $0 + " ") }
        let opens = requestVerbs.contains(first) && takes(first, words.dropFirst().first)
        // Over a selection a request reworks it; other words replace it, as typing does.
        if hasSelection, opens || referringVerbs.contains(first) || selectionVerbs.contains(first) || (shaped && words.count <= 6) {
            return .write(instruction: heard, subject: .selection)
        }
        let reshapes = referringVerbs.contains(first) && refers && shaped
        if toAssistant { return reshapes && hasLastResult && !hasSelection ? .write(instruction: heard, subject: .lastResult) : .type(heard) }
        guard !hasSelection, opens || reshapes else { return .type(heard) }
        // "it" is what was just written, else the draft here, else (nothing to rework) the screen.
        let reworks = refers || ["rewrite", "rephrase", "shorten", "expand", "proofread", "paraphrase", "summarise", "summarize"]
            .contains(first) && !text.contains(" email ") && !text.contains(" page ")
        let subject: Subject = reworks && hasLastResult ? .lastResult : reworks && fieldHasText ? .field : .screen
        return .write(instruction: heard, subject: subject)
    }

    /// Whether the word after a verb makes it a request: "answer her", not "answer is five".
    static func takes(_ verb: String, _ next: String?) -> Bool {
        switch verb {
        case "write", "draft", "compose":
            ["a", "an", "the", "my", "me", "back", "something", "some", "to", "him", "her", "them", "about", "two", "three"].contains(next ?? "")
        case "answer": ["the", "this", "that", "his", "her", "him", "them", "it", "with", "saying"].contains(next ?? "")
        case "reply", "respond": ["to", "with", "saying", "and", "that", "yes", "no", nil].contains(next)
        default: true
        }
    }

    /// Something to read or keep (a recipe, a plan, an essay), not a message: written whole and laid out,
    /// in any app. In a chat app "relaxed, short" turned "write me the recipe for butter chicken" into
    /// "butter chicken recipe pls" (user's ask, 2026-12-27).
    static func isDocument(_ instruction: String) -> Bool {
        let words = Set(ImpliedPointer.normalized(instruction).split(separator: " ").map(String.init))
        return words.isDisjoint(with: messages) && !words.isDisjoint(with: documents)
    }

    static let documents: Set = ["recipe", "recipes", "list", "checklist", "plan", "itinerary", "schedule", "agenda", "guide", "instructions",
                                 "steps", "essay", "story", "poem", "article", "blog", "report", "speech", "outline", "routine", "review", "summary"]
    static let messages: Set = ["email", "mail", "reply", "respond", "message", "dm", "back", "him", "her", "them", "tell", "telling", "asking"]
    static let documentStyle = "a document to read or keep, not a message: the whole thing, laid out in lines and paragraphs as described"

    /// The window's words nearest the cursor, up to `limit`: mostly what's before it (the message being
    /// answered), or from the top when the cursor's place isn't known.
    public static func screen(_ parts: [String], cursorAt: Int?, limit: Int = maxScreen) -> String {
        guard let cursorAt else { return String(parts.joined(separator: "\n").prefix(limit)) }
        let after = String(parts[min(cursorAt, parts.count)...].joined(separator: "\n").prefix(limit / 4))
        let before = String(parts[..<min(cursorAt, parts.count)].joined(separator: "\n").suffix(limit - after.count - 1))
        return [before, after].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// The written text from the model's reply, or nil (nothing usable: never the raw request).
    public static func parse(_ reply: String?) -> String? {
        guard let reply, let start = reply.firstIndex(of: "{"), let end = reply.lastIndex(of: "}"),
              let object = try? JSONSerialization.jsonObject(with: Data(reply[start...end].utf8)) as? [String: Any],
              let text = (object["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    /// Text sent along is capped, so a long page doesn't swamp a small model.
    public static let maxSubject = 4_000
    public static let maxScreen = 3_000
}
