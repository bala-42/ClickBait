import Foundation

/// Screen-aware dictation (user's request, 2026-10-20): hold fn+⌃, speak, let go — the words
/// go into the focused text field. Words on screen (window title, nearby labels, the text
/// before the caret) are handed to Whisper as spelling hints, a short local-model pass tidies
/// the text in the app's style, and ClickBait pastes it (the one place it types; user's call).
/// Never into a password field; with no text field focused it's only copied.
///
///     let hints = Dictation.hints(windowTitle: "Atlas launch – Mail", labels: ["Send"], textBeforeCaret: "Hi Priya,")
///     // "Atlas, Priya. Hi Priya,"
///     Dictation.parseTidy(#"{"text": "See you at 3."}"#, raw: "see you at three")  // "See you at 3."
public enum Dictation {
    /// How the tidy-up writes for the app in front.
    public enum Style: String, Sendable {
        case casual, written, code, plain

        /// From the app's name: chat apps casual, mail and documents written, terminals and
        /// editors code, anything else plain.
        public init(app: String?) {
            let name = (app ?? "").lowercased()
            func any(_ words: [String]) -> Bool { words.contains { name.contains($0) } }
            if any(["messages", "slack", "discord", "whatsapp", "telegram", "signal", "teams", "messenger"]) { self = .casual }
            else if any(["mail", "outlook", "spark", "pages", "word", "notes", "textedit", "docs", "notion"]) { self = .written }
            else if any(["terminal", "iterm", "ghostty", "warp", "xcode", "code", "cursor", "zed", "sublime", "nova"]) { self = .code }
            else { self = .plain }
        }

        /// For what was said there: a sentence in an editor or a terminal (a prompt to an assistant, a
        /// message) is written as one; a command stays as it is.
        public init(app: String?, heard: String) {
            self.init(app: app)
            let words = heard.split(separator: " ")
            guard self == .code, words.count >= 5, let first = words.first?.lowercased().filter(\.isLetter),
                  !Self.commands.contains(first) else { return }
            self = .plain
        }
        static let commands: Set<String> = ["git", "cd", "ls", "npm", "npx", "yarn", "bun", "node", "python", "pip", "brew", "swift", "cargo", "go",
                                            "docker", "kubectl", "sudo", "ssh", "curl", "cat", "grep", "echo", "mkdir", "rm", "cp", "mv", "gh", "claude",
                                            "make", "let", "var", "const", "func", "function", "def", "class", "import", "return", "if", "for", "while"]

        var instruction: String {
            switch self {
            case .casual: "a chat message: relaxed, short; no full stop needed at the end of a one-line message"
            case .written: "written text such as an email or a document: full sentences, proper punctuation"
            case .code: "a terminal or code editor: keep commands, names and symbols exactly, lowercase as spoken; no added full stop"
            case .plain: "normal sentences with punctuation"
            }
        }
    }

    /// Whether what's typed there goes to an AI or a shell: the user's own prompt or command.
    public static func talksToAssistant(app: String?, windowTitle: String?) -> Bool {
        if Style(app: app) == .code { return true }
        let names = ["claude", "chatgpt", "gemini", "copilot", "perplexity"]
        return [app, windowTitle].contains { place in names.contains { place?.lowercased().contains($0) == true } }
    }

    /// Whisper's prompt, in characters (~100 tokens): long prompts slow it and can leak into the text.
    public static let maxHintCharacters = 400
    /// The text before the caret kept for the prompt (Whisper reads it as what came before).
    static let caretContext = 160
    static let maxHintWords = 30

    /// The pill when there's no field to paste into.
    public static let copiedNote = "transcribed · ⌘V to paste"

    /// Whisper's prompt: unusual words on screen (names, products, terms: capitalised
    /// mid-text, mixed case or with digits), then the text just before the caret.
    public static func hints(windowTitle: String?, labels: [String], textBeforeCaret: String?, windowText: String? = nil) -> String {
        let tail = String((textBeforeCaret ?? "").suffix(caretContext)).trimmingCharacters(in: .whitespacesAndNewlines)
        var glossary = glossary(windowTitle: windowTitle, labels: labels, textBeforeCaret: textBeforeCaret, windowText: windowText)
        func prompt() -> String {
            [glossary.isEmpty ? "" : glossary.joined(separator: ", ") + ".", tail].filter { !$0.isEmpty }.joined(separator: " ")
        }
        while prompt().count > maxHintCharacters, !glossary.isEmpty { glossary.removeLast() }
        return String(prompt().suffix(maxHintCharacters))
    }

    /// Those unusual words alone, for the tidy-up's spelling. From the window's text only names inside a
    /// sentence count: every sentence starts with a capital.
    public static func glossary(windowTitle: String?, labels: [String], textBeforeCaret: String?, windowText: String? = nil) -> [String] {
        var seen = Set<String>()
        var words: [String] = []
        for source in [windowTitle ?? "", textBeforeCaret ?? "", midSentence(windowText ?? "")] + labels {
            for raw in source.split(whereSeparator: { $0.isWhitespace || ",;!?()[]{}\"“”|–—/".contains($0) }) {
                let word = raw.trimmingCharacters(in: CharacterSet(charactersIn: "'’-_*#.:"))
                guard word.count >= 3, word.count <= 30, isDistinctive(word),
                      !commonWords.contains(word.lowercased()), seen.insert(word.lowercased()).inserted else { continue }
                words.append(word)
            }
        }
        return Array(words.prefix(maxHintWords))
    }

    static let maxScreenNames = 20

    /// The made-up names anywhere on screen ("TypeWhisper", "WhatsApp"), most written first, from the screen's lines and the
    /// app each is in (user's report, 2026-12-31: the name was in the browser below the window being typed in). Code is left
    /// out: its names are made of everyday words ("ActionButton").
    public static func screenNames(_ lines: [(text: String, app: String?)]) -> [String] {
        var counts: [String: (count: Int, first: Int)] = [:]
        for (index, line) in lines.enumerated() where Style(app: line.app) != .code {
            for raw in line.text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
                let word = String(raw)
                guard (5...24).contains(word.count), word.first?.isUppercase == true, word.contains(where: \.isLowercase),
                      zip(word, word.dropFirst()).contains(where: { $0.isLowercase && $1.isUppercase }) else { continue }
                counts[word, default: (0, index)].count += 1
            }
        }
        return counts.sorted { ($1.value.count, $0.value.first, $0.key) < ($0.value.count, $1.value.first, $1.key) }.prefix(maxScreenNames).map(\.key)
    }

    static let maxKeptNames = 60

    /// `names` seen just now, then those seen before, the latest first (user's ask, 2026-12-31: a name still works after its
    /// page is closed).
    public static func keeping(_ names: [String], over kept: [String]) -> [String] {
        Array((names + kept.filter { !names.contains($0) }).prefix(maxKeptNames))
    }

    /// `text` without the first word of each line and sentence.
    static func midSentence(_ text: String) -> String {
        var starts = true
        return text.split(separator: "\n").flatMap { line -> [Substring] in
            starts = true
            return line.split(separator: " ").filter { word in
                defer { starts = word.last.map { ".!?:".contains($0) } ?? false }
                return !starts
            }
        }.joined(separator: " ")
    }

    /// A name or term worth spelling right: a capital letter, a digit, or caps inside.
    static func isDistinctive(_ word: String) -> Bool {
        guard let first = word.first, first.isLetter || first.isNumber else { return false }
        return first.isUppercase || word.contains(where: \.isNumber) || word.dropFirst().contains(where: \.isUppercase)
    }

    /// Menu and window words every app shows: no help spelling them.
    static let commonWords: Set<String> = [
        "the", "and", "for", "you", "your", "file", "edit", "view", "window", "help", "new", "open", "save", "close",
        "format", "insert", "tools", "go", "history", "bookmarks", "share", "send", "reply", "forward", "delete",
        "cancel", "done", "search", "settings", "untitled", "back", "next", "more", "show", "hide", "add", "remove",
        "copy", "paste", "undo", "redo", "select", "all", "find", "print", "today", "inbox", "this", "that", "with",
    ]

    /// Sounds that are never words: removed anywhere.
    static let hesitations: Set<String> = ["um", "umm", "ummm", "uh", "uhh", "uhm", "er", "erm", "hmm", "hm", "mm", "mmm", "ah", "eh"]
    /// Words that open a dictation as filler ("yeah, umm, hi, just send it").
    static let openers: Set<String> = ["yeah", "yea", "yep", "so", "hi", "hey", "just", "okay", "ok", "well", "like",
                                       "right", "alright", "anyway", "basically", "actually", "and"]

    /// The words with filler taken out, before the tidy-up (user's ask, 2026-10-25):
    /// hesitations ("um", "erm") anywhere; at the start, a run of filler openers ("yeah, umm,
    /// hi, just") when it has a hesitation or two or more openers. A single opener stays
    /// ("Yeah, sounds good", "So I think…"). `extra`: the user's own words, removed anywhere.
    public static func withoutFillers(_ heard: String, extra: [String] = []) -> String {
        let text = withoutAsides(heard)
        let extras = extra.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        func bare(_ word: Substring) -> String { word.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        var words = text.split(separator: " ", omittingEmptySubsequences: true)
        // The user's words and phrases, anywhere.
        for phrase in extras {
            let parts = phrase.split(separator: " ").map(String.init)
            var i = 0
            while i + parts.count <= words.count {
                if words[i..<i + parts.count].map(bare) == parts { words.removeSubrange(i..<i + parts.count) } else { i += 1 }
            }
        }
        var kept: [Substring] = []
        for word in words {
            guard hesitations.contains(bare(word)) else { kept.append(word); continue }
            // "tests, erm, pass": the comma around it goes too.
            if word.hasSuffix(","), let last = kept.last, last.hasSuffix(",") { kept[kept.count - 1] = last.dropLast() }
        }
        words = kept
        // The opening run, counted on the original words so "yeah, umm, so" counts the "umm".
        let original = text.split(separator: " ", omittingEmptySubsequences: true)
        let lead = original.prefix { openers.contains(bare($0)) || hesitations.contains(bare($0)) }
        let leadOpeners = lead.filter { openers.contains(bare($0)) }.count
        if lead.count < original.count, leadOpeners > 0, leadOpeners >= 2 || lead.count > leadOpeners {
            while let first = words.first, openers.contains(bare(first)), words.count > 1 { words.removeFirst() }
        }
        var result = words.joined(separator: " ")
        // A comma left in front, and a lowercase start where a capital was taken away.
        while let first = result.first, ",;.".contains(first) { result = String(result.dropFirst()).trimmingCharacters(in: .whitespaces) }
        if result != text, let first = result.first, first.isLowercase, text.first?.isUppercase == true {
            result = first.uppercased() + result.dropFirst()
        }
        return result.isEmpty ? text : result
    }

    /// "It's, you know, slow" → "It's slow", "the the file" → "the file" (user's ask, 2027-01-02). Only between commas,
    /// since "do you know" and "I like it" are words; only little words that are never said twice on purpose.
    static func withoutAsides(_ text: String) -> String {
        text.replacing(/,\s+(?:you know|i mean|like|kind of|sort of|you see),\s+/.ignoresCase(), with: " ")
            .replacing(/,\s+(?:you know|i mean)(?=[.?!]|$)/.ignoresCase(), with: "")
            .replacing(/\b(i|the|a|to|and|of|we|my|what|how|where|if|but)(?:,?\s+\1\b)+/.ignoresCase()) { String($0.1) }
    }

    /// How long the tidy-up may take before the raw text is used: 3 s, plus 1 s per 150
    /// characters heard (a long dictation takes longer to rewrite).
    public static func tidyLimit(for raw: String) -> Duration {
        .milliseconds(3_000 + raw.count * 1_000 / 150)
    }

    /// The tidied text, or `raw` when the reply is missing, malformed, empty, or doesn't look
    /// like the same words (much shorter or longer: the model answered it instead).
    public static func parseTidy(_ reply: String?, raw: String) -> String {
        guard let reply, let data = reply.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = (json["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return raw }
        let ratio = Double(text.count) / Double(max(raw.count, 1))
        guard ratio >= 0.5 || raw.count - text.count < 12, ratio <= 1.5 || text.count - raw.count < 20 else { return raw }
        return text
    }

    /// What's before the cursor: the field's own words or, from one that gives none (VS Code's terminal; user's report,
    /// 2027-01-02: no space between two dictations), what was just dictated there, unless a key or a click came since.
    public static func before(field: String?, lastTyped: String?, untouched: Bool) -> String? {
        guard untouched, let lastTyped, (field ?? "").allSatisfy(\.isWhitespace) else { return field }
        return lastTyped
    }

    /// The text as it should go in after `preceding` (the field's text before the caret): a
    /// space first when it would otherwise run into the previous word.
    public static func joined(_ text: String, after preceding: String?) -> String {
        let text = continuing(text, after: preceding)
        guard let last = preceding?.last, !last.isWhitespace, !"([{\"'“‘/".contains(last),
              let first = text.first, !",.;:!?)]}".contains(first) else { return text }
        return " " + text
    }

    /// `text` without the field's own last words, which the tidy-up sometimes starts with again ("Hi Sam,"
    /// typed twice, 2026-12-26). Kept when they were really said.
    public static func withoutRepeat(_ text: String, of preceding: String?, heard: String) -> String {
        func bare(_ words: [Substring]) -> [String] { words.map { $0.lowercased().filter { $0.isLetter || $0.isNumber } } }
        let before = bare((preceding ?? "").split(whereSeparator: \.isWhitespace)), words = text.split(whereSeparator: \.isWhitespace)
        let typed = bare(words), said = bare(heard.split(whereSeparator: \.isWhitespace))
        for count in stride(from: min(before.count, words.count - 1), to: 1, by: -1)
        where Array(before.suffix(count)) == Array(typed.prefix(count)) && Array(said.prefix(count)) != Array(typed.prefix(count)) {
            return String(text[words[count].startIndex...])
        }
        return text
    }

    /// Mid-sentence, the capital the recogniser starts everything with goes ("I think we should" + "Move
    /// it" → "move it"): only on everyday words, so names and "I" keep theirs.
    static func continuing(_ text: String, after preceding: String?) -> String {
        guard let last = preceding?.last(where: { $0 != " " }), last.isLetter || last.isNumber || last == ",",
              let first = text.split(separator: " ").first, sentenceOpeners.contains(first.lowercased().filter(\.isLetter)) else { return text }
        return first.lowercased() + text.dropFirst(first.count)
    }
    static let sentenceOpeners: Set<String> = [
        "the", "a", "an", "and", "but", "or", "so", "because", "if", "when", "then", "that", "this", "these", "those", "it", "its",
        "we", "you", "they", "he", "she", "my", "your", "our", "their", "his", "her", "to", "for", "with", "from", "in", "on", "at",
        "by", "of", "as", "is", "are", "was", "were", "be", "have", "has", "had", "do", "does", "did", "will", "would", "can",
        "could", "should", "not", "just", "also", "please", "there", "here", "what", "which", "who", "how", "why", "where", "all",
        "some", "any", "more", "make", "move", "send", "get", "go", "put", "take", "give", "let", "see", "add", "use", "after", "before",
    ]

    public enum Delivery: Equatable, Sendable {
        /// Pasted into the focused field.
        case paste
        /// Only copied ("transcribed · ⌘V to paste"): somewhere surely not for typing, a
        /// password field, or the app in front changed while it was being written.
        case copyOnly
    }

    /// What's focused when it's surely not a place to type: buttons, lists, tables, Finder's icons.
    static let notTyping: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXMenu",
                                         "AXMenuItem", "AXMenuBar", "AXMenuBarItem", "AXList", "AXOutline", "AXTable", "AXRow",
                                         "AXCell", "AXImage", "AXSlider", "AXIncrementor", "AXDockItem", "AXTabGroup", "AXToolbar"]

    /// Typed wherever it could be a place to type, as macOS's own dictation (user's report,
    /// 2026-11-03: "it is supposed to type out anywhere"): web pages and Electron apps (Chrome,
    /// Claude, Telegram…) often don't say which box has focus, and were only copied. Copied only
    /// for a password field, a focus surely not for typing, or another app now in front.
    public static func delivery(role: String?, subrole: String?, editable: Bool, sameApp: Bool) -> Delivery {
        guard sameApp, subrole != "AXSecureTextField", role != "AXSecureTextField" else { return .copyOnly }
        if editable { return .paste }
        return role.map(notTyping.contains) == true ? .copyOnly : .paste
    }
}
