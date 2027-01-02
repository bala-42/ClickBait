import Foundation

/// "read it aloud", "read me the poem", "write a poem and read it out loud": Deckhand says it with its own voice (user's report,
/// 2027-01-02: it had told them to switch on macOS's Speak Selection instead). Found by fixed rules, never the model.
public enum ReadAloud {
    public enum Ask: Equatable, Sendable {
        /// What's there already: the last answer, or the highlighted text. `pointing`: "this", "the selection", so the highlight first.
        case existing(pointing: Bool)
        /// "read this aloud: …": the words that came with it.
        case text(String)
        /// Something to write or find first ("the second paragraph", "a poem about rain"): the answer itself is read.
        case answer
    }

    public static func ask(in message: String) -> Ask? {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if let given = text.firstMatch(of: /^[^:\n]{0,60}\b(?:read|recite|say|speak)\b[^:\n]{0,40}[:\n]\s*(\S[\s\S]*)$/.ignoresCase()),
           let request = ask(in: String(text[..<given.1.startIndex].dropLast(while: { $0 == ":" || $0.isWhitespace }))), request != .answer {
            return .text(String(given.1))
        }
        // Heard as "allowed" or "a loud".
        var said = " " + ImpliedPointer.normalized(text) + " "
        said = said.replacingOccurrences(of: " a loud ", with: " aloud ").replacingOccurrences(of: " out loud ", with: " aloud ")
        if said.hasSuffix(" allowed ") || said.hasSuffix(" allowed please ") { said = said.replacingOccurrences(of: " allowed ", with: " aloud ") }
        said = said.trimmingCharacters(in: .whitespaces)
        let lead = /^(?:(?:please|can|could|would|will|you|now|ok|okay|hey|deckhand|and|then|just|i want you to|i d like you to) )+/
        if let polite = said.prefixMatch(of: lead) { said.removeSubrange(polite.range) }
        if let whole = said.wholeMatch(of: /(?:read|recite|narrate|speak|say)(?: me| us)?(?: (.+?))??((?: (?:aloud|to me|to us|for me|out|again|please|now|then))*)/) {
            let thing = whole.1.map(String.init) ?? "", told = said.hasPrefix("read") || said.hasPrefix("recite") || said.hasPrefix("narrate")
            if thing.wholeMatch(of: /(?:out )?(?:it|this|that|them|these|(?:the |this |that |your |my )(?:whole |entire |last |full |highlighted |selected )*(?:poem|story|answer|reply|response|message|text|words|haiku|joke|speech|essay|article|paragraph|email|letter|summary|explanation|recipe|selection|lyrics|song|quote|thing|one|lot))/) != nil {
                if told || whole.2.contains("aloud") { return .existing(pointing: thing.contains(/\b(?:this|that|these|selection|selected|highlighted)\b/)) }
            }
            if thing.isEmpty, whole.2.contains("aloud") || said.hasPrefix("read to me") || said.hasPrefix("read again") { return .existing(pointing: false) }
        }
        // A request that ends, or starts, with reading it out; "how do I make my Mac read aloud" is a question.
        guard said.contains(/\b(?:read|recite|say|speak|narrate)\b.*\baloud\b/),
              said.prefixMatch(of: /(?:read|recite|say|speak|narrate|write|compose|make|tell|give|translate|summari[sz]e|find|explain|draft|create|come up with|turn|continue|finish)\b/) != nil else { return nil }
        return .answer
    }

    /// "stop reading".
    public static func isStop(_ message: String) -> Bool {
        ImpliedPointer.normalized(message).wholeMatch(of: /(?:please )?(?:stop|quit)(?: (?:reading|talking|speaking))?(?: (?:it|aloud|that|now|please))*/) != nil
    }

    /// The reply when what's there is read: not an answer, so "read it again" skips it.
    public static let reading = "Reading it aloud."

    /// Beside a request whose answer is read.
    public static let rule = """
        (Your answer is read aloud by Deckhand itself, in its own voice: never say you can't read or speak, and never send \
        me to a Mac setting for it. Answer with only the words to be read, all of them: word for word if they're \
        already in this chat or on the screen, else written now. Nothing before or after them.)
        """

    /// What to say, a breath at a time: no code or markdown, and a poem's lines each on their own.
    public static func pieces(_ text: String) -> [String] {
        MessageFormat.segments(text).flatMap { segment -> [Substring] in
            if case .text(let prose) = segment { prose.split(whereSeparator: \.isNewline) } else { [] }
        }.flatMap { line -> [String] in
            let plain = String(line).replacing(/^\s*(?:#{1,6}|>|[-*•])\s+/, with: "").replacing(/\[([^\]]+)\]\([^)]*\)/) { String($0.1) }
                .replacing(/[*_`]{1,3}(\S(?:.*?\S)?)[*_`]{1,3}/) { String($0.1) }
            var sentences = SentenceSplitter()
            let whole = sentences.feed(plain)
            return whole + [sentences.flush()].compactMap { $0 }
        }.filter { $0.contains { $0.isLetter || $0.isNumber } }
    }
}

private extension Substring {
    func dropLast(while drop: (Character) -> Bool) -> Substring {
        var rest = self
        while let last = rest.last, drop(last) { rest.removeLast() }
        return rest
    }
}
