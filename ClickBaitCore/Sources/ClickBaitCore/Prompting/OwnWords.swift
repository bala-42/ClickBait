import Foundation

/// The user's own words, spelled their way in everything they say (user's report, 2026-12-31: six tries at "TypeWhisper").
/// Typed in Settings, separated by commas; "what's heard = what to write" for the ones that don't sound as they're spelled.
///
///     let own = OwnWords("TypeWhisper, Cotypist, cube control = kubectl")
///     own.spell("open type whisper and run cube control")  // "open TypeWhisper and run kubectl"
public struct OwnWords: Equatable, Sendable {
    /// As they should be written, in the user's order.
    public private(set) var words: [String] = []
    private var heard: [(said: [String], written: String)] = []
    /// Read off the screen, not chosen by the user: "linked in" may well not mean LinkedIn.
    private var fromScreen: Set<String> = []

    public init(_ list: String) {
        for entry in list.split(whereSeparator: { $0 == "," || $0.isNewline }) {
            let sides = entry.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard let written = sides.last, !written.isEmpty else { continue }
            if !words.contains(written) { words.append(written) }
            if sides.count == 2 {
                let said = sides[0].split(whereSeparator: \.isWhitespace).map { Self.letters($0) }.filter { !$0.isEmpty }
                if !said.isEmpty { heard.append((said, written)) }
            }
        }
    }

    /// With the names on screen just now (`Dictation.screenNames`), after the user's own.
    public func adding(screen names: [String]) -> OwnWords {
        var all = self
        for name in names where !all.words.contains(name) {
            all.words.append(name)
            all.fromScreen.insert(name)
        }
        return all
    }

    public static func == (a: Self, b: Self) -> Bool { a.words == b.words && a.heard.map(\.said) == b.heard.map(\.said) }

    /// For Whisper: these first, then what the screen gave, cut so that these stay.
    public func prompt(with screen: String?) -> String? {
        guard !words.isEmpty else { return screen }
        var own = words[0]
        for word in words.dropFirst() where own.count + word.count < 200 { own += ", " + word }  // whole words only
        own = own.prefix(200) + "."
        return own + " " + (screen ?? "").suffix(max(0, Dictation.maxHintCharacters - own.count - 1))
    }

    /// `text` with these words written the user's way: said as separate words ("type whisper"), nearly right
    /// ("type whisperer"), or as listed ("cube control").
    public func spell(_ text: String) -> String {
        guard !words.isEmpty, !text.isEmpty else { return text }
        let parts = text.split(whereSeparator: \.isWhitespace), bare = parts.map { Self.letters(Self.core($0)) }
        var found: [(start: Int, count: Int, off: Int, written: String)] = []
        for start in parts.indices {
            for rule in heard where bare[start...].starts(with: rule.said) && runs(parts, start, rule.said.count) {
                found.append((start, rule.said.count, -1, rule.written))
            }
            for count in 1...4 where start + count <= parts.count && runs(parts, start, count) {
                let said = bare[start..<start + count].joined()
                for word in words {
                    guard let off = Self.off(said, from: word, spoken: count) else { continue }
                    // "type a whisper", "linked in": little words between are the sentence's own.
                    if count > 1, off.distance > 0 || fromScreen.contains(word), bare[start..<start + count].contains(where: { $0.count < 3 }) { continue }
                    found.append((start, count, off.distance, off.plural ? word + "s" : word))
                }
            }
        }
        if found.isEmpty, let word = words.first(where: { Self.soundsLike(bare, $0) }), runs(parts, 0, parts.count) { found = [(0, parts.count, 0, word)] }
        // The surest first, then the shortest, so a near miss never swallows the word beside it.
        var taken = Set<Int>(), written: [Int: (count: Int, word: String)] = [:]
        for match in found.sorted(by: { ($0.off, $0.off < 0 ? -$0.count : $0.count, $0.start) < ($1.off, $1.off < 0 ? -$1.count : $1.count, $1.start) }) {
            let range = match.start..<match.start + match.count
            guard taken.isDisjoint(with: range) else { continue }
            taken.formUnion(range)
            written[match.start] = (match.count, match.written)
        }
        guard !written.isEmpty else { return text }
        var result = "", at = text.startIndex, index = 0
        while index < parts.count {
            result += text[at..<parts[index].startIndex]
            let match = written[index], last = index + (match?.count ?? 1) - 1
            if let match {
                let first = Self.core(parts[index]), end = Self.core(parts[last])
                result += parts[index][..<first.startIndex] + match.word + parts[last][end.endIndex...]
            } else {
                result += parts[index]
            }
            at = parts[last].endIndex
            index = last + 1
        }
        return result + text[at...]
    }

    /// Whether `count` words from `start` were said in one go: no comma or full stop between them.
    private func runs(_ parts: [Substring], _ start: Int, _ count: Int) -> Bool {
        (start..<start + count - 1).allSatisfy { parts[$0].last.map { $0.isLetter || $0.isNumber || $0 == "-" } ?? false }
    }

    /// How far `said` is from `word`, or nil when it isn't it. A plain name ("Will", "Grace") is also an everyday word, so
    /// alone it's left to the tidy-up, which knows the sentence; only a made-up word (capitals inside, a digit) may be a near miss.
    private static func off(_ said: String, from word: String, spoken count: Int) -> (distance: Int, plural: Bool)? {
        let target = letters(word[...]), madeUp = word.contains(where: \.isNumber) || word.dropFirst().contains(where: \.isUppercase)
        guard !word.contains(where: \.isWhitespace), target.count >= 3, madeUp || count > 1, count == 1 || target.count >= 6 else { return nil }
        if said == target { return (0, false) }
        if said == target + "s" { return (0, true) }
        guard madeUp, target.count >= 9, said.first == target.first, abs(said.count - target.count) <= 2 else { return nil }
        let distance = ScriptFollower.distance(said, target)
        return distance <= 2 ? (distance, false) : nil
    }

    /// The name was all that was said, with nothing around it to go by ("Tight whisper" for TypeWhisper): one of its longer
    /// parts is right, and the others start the same.
    private static func soundsLike(_ said: [String], _ word: String) -> Bool {
        var parts: [String] = []
        for letter in word { if letter.isUppercase || parts.isEmpty { parts.append(String(letter)) } else { parts[parts.count - 1].append(letter) } }
        parts = parts.map { letters($0) }
        return parts.count > 1 && parts.count == said.count && zip(said, parts).allSatisfy { $0.first == $1.first }
            && zip(said, parts).contains { $0 == $1 && $0.count >= 5 }
    }

    /// Without the punctuation around it and a closing 's.
    private static func core(_ word: Substring) -> Substring {
        var word = word
        while let first = word.first, !first.isLetter, !first.isNumber { word.removeFirst() }
        while let last = word.last, !last.isLetter, !last.isNumber { word.removeLast() }
        for ending in ["'s", "’s"] where word.count > 3 && word.hasSuffix(ending) { word.removeLast(2) }
        return word
    }

    private static func letters(_ word: some StringProtocol) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }
}
