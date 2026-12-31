import Foundation

/// What typing does on a page beyond the letters (user's ask, 2026-12-31: "the behaviour should be the same as Antinote"; written afresh).
extension NoteEditing {
    /// Kinds of page whose lines are words, so "- " and "1. " are lists there and not sums.
    static func hasLists(_ text: String) -> Bool { [nil, .list, .count].contains(PadPage.kind(of: text)) }

    /// After a space or an x at `caret`: "- " becomes a bullet, "[] " and "- [x] " a box, "/x" at a box's end ticks it or unticks it. Nil: just typed.
    public static func typed(in text: String, at caret: Int) -> Edit? {
        guard hasLists(text) else { return nil }
        let ns = text as NSString, current = line(in: ns, at: caret)
        let start = current.range.location + (current.indent as NSString).length
        guard caret > start else { return nil }
        let before = ns.substring(with: NSRange(location: start, length: caret - start))
        if before.hasSuffix("/x"), current.marker == unchecked || current.marker == checked, current.body.hasSuffix("/x") {
            var kept = String(before.dropLast(2))
            while kept.last == " ", kept.utf16.count > 2 { kept.removeLast() }
            kept = (current.marker == checked ? unchecked : checked) + kept.dropFirst(2)
            return Edit(text: ns.replacingCharacters(in: NSRange(location: start, length: caret - start), with: kept), caret: start + kept.utf16.count)
        }
        let marker: String
        switch before {
        case "- ", "* ": marker = bullet
        case "[] ", "[ ] ", "- [] ", "- [ ] ": marker = unchecked
        case "[x] ", "- [x] ": marker = checked
        // The dash was a bullet by the time the box was typed.
        case bullet + "[] ", bullet + "[ ] ": marker = unchecked
        case bullet + "[x] ": marker = checked
        default: return nil
        }
        return Edit(text: ns.replacingCharacters(in: NSRange(location: start, length: caret - start), with: marker), caret: start + marker.utf16.count)
    }

    static func number(_ marker: String) -> Int? { marker.hasSuffix(". ") ? Int(marker.dropLast(2)) : nil }

    /// The numbered lines right after the one at `caret`, counted on from it.
    static func renumber(_ text: String, after caret: Int) -> String {
        let ns = NSMutableString(string: text)
        let first = line(in: ns, at: caret)
        guard var count = first.marker.flatMap(number) else { return text }
        var at = NSMaxRange(first.range)
        while at < ns.length {
            let next = line(in: ns, at: at)
            if next.indent.count > first.indent.count { at = NSMaxRange(next.range); continue }
            guard next.indent == first.indent, let marker = next.marker, number(marker) != nil else { break }
            count += 1
            ns.replaceCharacters(in: NSRange(location: at + next.indent.utf16.count, length: marker.utf16.count), with: "\(count). ")
            at = NSMaxRange(ns.lineRange(for: NSRange(location: at, length: 0)))
        }
        return ns as String
    }

    /// Changes each line the selection touches; it stays on those lines.
    private static func eachLine(of text: String, in range: NSRange, _ change: (String, Int) -> String) -> Edit {
        let ns = text as NSString
        var whole = ns.lineRange(for: range)
        if whole.length > 0, ns.character(at: NSMaxRange(whole) - 1) == 10 { whole.length -= 1 }
        let lines = ns.substring(with: whole).components(separatedBy: "\n"), changed = lines.enumerated().map { change($1, $0) }
        let new = changed.joined(separator: "\n"), length = new.utf16.count
        let edited = ns.replacingCharacters(in: whole, with: new)
        if range.length > 0 { return Edit(text: edited, caret: whole.location, length: length) }
        return Edit(text: edited, caret: min(max(range.location + length - whole.length, whole.location), whole.location + length))
    }

    /// ⇧⌘M: box, bullet, number, and round again.
    public static func cycle(in text: String, range: NSRange) -> Edit {
        let first = line(in: text as NSString, at: range.location).marker
        let edit = eachLine(of: text, in: range) { row, index in
            let parts = line(in: row as NSString, at: 0)
            guard !parts.body.isEmpty || parts.marker != nil || range.length == 0 else { return row }
            let marker = first == nil || number(first ?? "") != nil ? unchecked : first == bullet ? "\(index + 1). " : bullet
            return parts.indent + marker + parts.body
        }
        return Edit(text: renumber(edit.text, after: edit.caret), caret: edit.caret, length: edit.length)
    }

    /// ⇧⌘K: ticks the line, or unticks it; a line with no box gets one.
    public static func check(in text: String, range: NSRange) -> Edit {
        eachLine(of: text, in: range) { row, _ in
            let parts = line(in: row as NSString, at: 0)
            return parts.indent + (parts.marker == unchecked ? checked : unchecked) + parts.body
        }
    }

    /// ⌘/: left out of sums and counts, or back in.
    public static func remark(in text: String, range: NSRange) -> Edit {
        eachLine(of: text, in: range) { row, _ in
            let indent = String(row.prefix { $0 == " " }), rest = row.dropFirst(indent.count)
            return indent + (rest.hasPrefix("// ") ? String(rest.dropFirst(3)) : rest.hasPrefix("//") ? String(rest.dropFirst(2)) : "// " + rest)
        }
    }

    /// ⇧⌘H: a larger heading, a smaller, the smallest, none.
    public static func heading(in text: String, range: NSRange) -> Edit {
        eachLine(of: text, in: range) { row, _ in
            let level = row.prefix { $0 == "#" }.count
            let bare = level > 0 ? String(row.dropFirst(level)).trimmingCharacters(in: .whitespaces) : row
            return level >= 3 ? bare : String(repeating: "#", count: level + 1) + " " + bare
        }
    }

    /// ⌘B and its kind: `mark` round what's selected, or the word at the caret; off again when it's there.
    public static func wrap(_ mark: String, in text: String, range: NSRange) -> Edit {
        let ns = text as NSString, size = mark.utf16.count
        var range = range
        if range.length == 0 {
            func isWord(_ at: Int) -> Bool { at >= 0 && at < ns.length && Unicode.Scalar(ns.character(at: at)).map { CharacterSet.alphanumerics.contains($0) } == true }
            var end = range.location
            while isWord(range.location - 1) { range.location -= 1 }
            while isWord(end) { end += 1 }
            range.length = end - range.location
        }
        let inner = ns.substring(with: range)
        func has(_ at: Int) -> Bool { at >= 0 && at + size <= ns.length && ns.substring(with: NSRange(location: at, length: size)) == mark }
        // `*` beside a `**` is that one's.
        let single = mark == "*" && (has(range.location - 2) || has(NSMaxRange(range) + 1))
        if has(range.location - size), has(NSMaxRange(range)), !single {
            return Edit(text: ns.replacingCharacters(in: NSRange(location: range.location - size, length: range.length + 2 * size), with: inner),
                        caret: range.location - size, length: range.length)
        }
        return Edit(text: ns.replacingCharacters(in: range, with: mark + inner + mark), caret: range.location + size, length: range.length)
    }

    /// ⌥↑ and ⌥↓: the line, or the ones selected, past the next. Nil: nowhere to go.
    public static func move(in text: String, range: NSRange, up: Bool) -> Edit? {
        let ns = text as NSString
        var lines = text.components(separatedBy: "\n")
        let first = ns.substring(to: range.location).components(separatedBy: "\n").count - 1
        let whole = ns.lineRange(for: range)
        let last = first + max(ns.substring(with: whole).trimmingCharacters(in: .newlines).components(separatedBy: "\n").count - 1, 0)
        guard up ? first > 0 : last < lines.count - 1 else { return nil }
        let past = lines.remove(at: up ? first - 1 : last + 1)
        lines.insert(past, at: up ? last : first)
        return Edit(text: lines.joined(separator: "\n"), caret: range.location + (up ? -1 : 1) * (past.utf16.count + 1), length: range.length)
    }

    /// Pasted words without their bullets, numbers and outer spaces; as they are on a page of code. On a list, a box each.
    public static func pasted(_ words: String, on text: String) -> String {
        let words = words.replacingOccurrences(of: "\r\n", with: "\n"), kind = PadPage.kind(of: text)
        guard kind != .code else { return words }
        return words.components(separatedBy: "\n").map { row in
            var row = row.trimmingCharacters(in: .whitespaces)
            if hasLists(text), let marker = row.prefixMatch(of: /(?:[•◦▪‣*–-]|\d{1,3}[.)])\s+/) { row = String(row[marker.range.upperBound...]) }
            return row
        }.joined(separator: "\n")
    }

    /// A box on each line of a `list` page still without one.
    static func boxed(_ text: String, from start: Int) -> String {
        let ns = text as NSString
        guard start < ns.length else { return text }
        return ns.substring(to: start) + ns.substring(from: start).components(separatedBy: "\n").map { row in
            let parts = line(in: row as NSString, at: 0)
            return parts.marker != nil || parts.body.isEmpty || ["#", "//"].contains(where: parts.body.hasPrefix) ? row : parts.indent + unchecked + parts.body
        }.joined(separator: "\n")
    }
}

/// How a page's words look: `# `, `**bold**`, `*italic*`, `~~gone~~`, `__underlined__`, `// left out`. The marks stay, quietly.
public enum PadStyle {
    public enum Look: Equatable, Sendable { case heading(Int), bold, italic, strike, underline, remark, done, mark }
    public struct Part: Equatable, Sendable { public let range: NSRange, look: Look }

    public static func parts(of text: String) -> [Part] {
        let kind = PadPage.kind(of: text)
        guard kind != .code else { return [] }
        let ns = text as NSString
        var parts: [Part] = [], at = 0
        while at < ns.length {
            let whole = ns.lineRange(for: NSRange(location: at, length: 0)), row = ns.substring(with: whole).trimmingCharacters(in: .newlines) as NSString
            defer { at = NSMaxRange(whole) }
            func add(_ location: Int, _ length: Int, _ look: Look) { parts.append(Part(range: NSRange(location: whole.location + location, length: length), look: look)) }
            let bare = (row as String).trimmingCharacters(in: .whitespaces)
            if bare.hasPrefix("//") { add(0, row.length, .remark); continue }
            if let marks = (row as String).prefixMatch(of: /(#{1,3})[ ]/) {
                add(0, row.length, .heading(marks.1.count))
                add(0, marks.1.count + 1, .mark)
            }
            if bare.hasPrefix(NoteEditing.checked) { add(0, row.length, .done) }
            guard NoteEditing.hasLists(text) else { continue }  // 2 * 3 * 4 is a sum
            for (mark, look) in [("**", Look.bold), ("*", .italic), ("~~", .strike), ("__", .underline)] {
                let escaped = NSRegularExpression.escapedPattern(for: mark), one = NSRegularExpression.escapedPattern(for: String(mark.prefix(1)))
                guard row.contains(mark), let regex = try? NSRegularExpression(pattern: "(?<![\\w\(one)/])\(escaped)(?![\\s\(one)])(.+?)(?<![\\s\(one)])\(escaped)(?![\\w\(one)])") else { continue }
                for match in regex.matches(in: row as String, range: NSRange(location: 0, length: row.length)) {
                    add(match.range.location, match.range.length, look)
                    add(match.range.location, mark.utf16.count, .mark)
                    add(NSMaxRange(match.range) - mark.utf16.count, mark.utf16.count, .mark)
                }
            }
        }
        return parts
    }
}

extension PadPage {
    /// "code: py" → "py".
    public static func language(of text: String) -> String? {
        guard kind(of: text) == .code, let colon = text.prefix(while: { !$0.isNewline }).firstIndex(of: ":") else { return nil }
        let name = text[text.index(after: colon)...].prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// The rest of a name being typed on a maths page, from the lines above; Tab writes it.
    public static func completion(in text: String, at caret: Int, rates: ExchangeRates? = nil) -> String? {
        guard [.math, .sum, .avg].contains(kind(of: text)) else { return nil }
        let ns = text as NSString
        guard caret <= ns.length, caret == ns.length || ns.character(at: caret) == 10 else { return nil }
        var above = ns.substring(to: caret).components(separatedBy: "\n")
        let typed = above.removeLast().lowercased()
        var sums = PadSums(rates: rates, locale: .current)
        for line in above.dropFirst() where !isRemark(line) { _ = sums.work(line) }
        for name in sums.names.keys.sorted(by: { ($0.count, $0) < ($1.count, $1) }) {
            for length in stride(from: min(name.count - 1, typed.count), through: 3, by: -1) where name.hasPrefix(typed.suffix(length)) {
                if typed.dropLast(length).last?.isLetter != true { return String(name.dropFirst(length)) }
            }
        }
        return nil
    }

    /// "paste" alone, or with what goes between: "paste(, )". Nil: not that.
    public static func paste(_ line: String) -> String? {
        guard let match = line.trimmingCharacters(in: .whitespaces).wholeMatch(of: /(?i:paste)(?:\((.*)\))?/) else { return nil }
        return match.1.map(String.init) ?? "\n"
    }
}
