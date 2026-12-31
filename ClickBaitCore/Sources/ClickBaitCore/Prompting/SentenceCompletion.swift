import Foundation

/// "Finish my sentence" (user's ask, 2026-12-31): the next few words, offered in grey at the caret. What to ask the local
/// model with, what of its answer is worth showing, and how ⇥ and typing on use it up.
///
///     SentenceCompletion.context("Could we move the ")                                   // "Could we move the"
///     SentenceCompletion.suggestion(" deadline to Fri", after: "Could we move the ", cut: true)  // "deadline to"
public enum SentenceCompletion {
    /// Enough for the tone and the subject; more only slows the answer.
    public static let maxContext = 1_200
    static let maxTokens = 10

    /// Where words are offered: a text area (a form's one-line fields keep their ⇥), at the end of its line, and not where
    /// code or commands are written. Password fields are never text areas; `subrole` is checked all the same.
    public static func offers(role: String?, subrole: String?, app: String?, next: Character?) -> Bool {
        role == "AXTextArea" && subrole != "AXSecureTextField" && Dictation.Style(app: app) != .code && next.map(\.isNewline) ?? true
    }

    /// The text to continue, or nil with too little on the line to go on. Without its last spaces: models write the
    /// space with the word that follows.
    public static func context(_ before: String) -> String? {
        let line = before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last ?? ""
        guard line.contains(where: \.isLetter), line.split(whereSeparator: \.isWhitespace).count >= 2 else { return nil }
        var text = before.suffix(maxContext)
        if text.startIndex != before.startIndex { text = text.drop { !$0.isWhitespace } }  // not from the middle of a word
        while text.last?.isWhitespace == true { text.removeLast() }
        return String(text.drop(while: \.isWhitespace))
    }

    static let maxNear = 900

    /// What the model carries on: the user's earlier writing, the window's text around the field, then `context` itself. Plain
    /// text one after the other, as the model continues text, not a chat. Measured, qwen3.5:9b: "I will book the" gave "meeting
    /// with you." alone, and "Merlion room and send out invites" with both.
    public static func prompt(_ context: String, past: [String], near: String?) -> String {
        let near = near.map { $0.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n") }
        return (past + [near.map { String($0.suffix(maxNear)) } ?? "", context]).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// What to show of the model's answer: whole words, one line, up to the end of the sentence. Nil when it isn't worth it.
    /// `cut`: the answer stopped at its limit, maybe inside a word.
    public static func suggestion(_ raw: String, after before: String, cut: Bool) -> String? {
        let line = raw.prefix { !$0.isNewline }
        var text = Substring(line)
        if cut, line.endIndex == raw.endIndex, let last = text.last, last.isLetter || last.isNumber {
            guard let space = text.lastIndex(where: \.isWhitespace) else { return nil }
            text = text[..<space]
        }
        for index in text.indices where ".!?…。！？".contains(text[index]) {
            let next = text.index(after: index)
            if next == text.endIndex || text[next].isWhitespace { text = text[..<next]; break }
        }
        while text.last?.isWhitespace == true { text.removeLast() }
        if before.last?.isWhitespace == true {
            guard text.first?.isWhitespace == true else { return nil }  // it carried on the last word, which is finished
            text = text.drop(while: \.isWhitespace)
        }
        let words = text.split(whereSeparator: \.isWhitespace)
        guard text.contains(where: { $0.isLetter || $0.isNumber }), words.count < 3 || Set(words).count > 1 else { return nil }
        return String(text)
    }

    /// ⇥: the next word with the space before it, and what's left (nil when that was all).
    public static func nextWord(of text: String) -> (word: String, rest: String?) {
        let start = text.firstIndex { !$0.isWhitespace } ?? text.endIndex
        let end = text[start...].firstIndex(where: \.isWhitespace) ?? text.endIndex
        return (String(text[..<end]), end == text.endIndex ? nil : String(text[end...]))
    }

    /// Typing on: what's left when `typed` is how the words start (nil: they no longer fit, or are used up).
    public static func rest(of text: String, typed: String) -> String? {
        guard !typed.isEmpty, text.hasPrefix(typed), text.count > typed.count else { return nil }
        return String(text.dropFirst(typed.count))
    }

    /// The words that fit in `width`, so what ⇥ takes is what you see.
    public static func fitting(_ text: String, width: Double, measure: (String) -> Double) -> String? {
        var text = text[...]
        while measure(String(text)) > width {
            guard let space = text.lastIndex(where: \.isWhitespace), space > text.startIndex else { return nil }
            text = text[..<space]
        }
        return String(text)
    }
}
