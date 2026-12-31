import Foundation

/// A Markdown file as blocks to draw (the ⌘ preview, user's ask, 2026-12-31). Foundation reads the
/// Markdown; this puts its runs back together, with what it leaves raw: tick boxes, alerts, front matter, HTML.
public struct MarkdownPage: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case heading(Int), paragraph, rule
        case code(String?)
        /// The first row is the heading, unless there's none (front matter); `right` holds the columns set to the right.
        case table([[AttributedString]], hasHeading: Bool, right: Set<Int>)
        /// A picture's address as written, always one beside the file.
        case picture(String)
    }
    public enum Alert: String, Sendable { case note, tip, important, warning, caution }

    public struct Block: Equatable, Sendable, Identifiable {
        public let id: Int
        public var kind: Kind
        public var text = AttributedString()
        /// "•", "2.", "☐", "☑": on the first block of a list's item.
        public var marker: String?
        /// How many lists in.
        public var indent = 0
        /// The quote it's in; blocks with the same one share its bar.
        public var quote: Int?
        public var alert: Alert?
    }

    public private(set) var blocks: [Block] = []
    public static let extensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn"]

    /// Empty for a file with nothing to show.
    public init(_ source: String) {
        var body = source.replacingOccurrences(of: "\r\n", with: "\n")
        if let facts = Self.frontMatter(&body) { add(.table(facts, hasHeading: false, right: [])) }
        let notes = Self.footnotes(&body)
        numbers = Dictionary(uniqueKeysWithValues: notes.enumerated().map { ($1.name, $0 + 1) })
        guard let page = try? AttributedString(markdown: body, options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)) else { return }
        var item: Int?, runs: [(text: AttributedString, picture: String?)] = [], place: PresentationIntent?
        func close() { finish(runs, in: place, item: &item); runs = [] }
        for run in page.runs {
            var text = AttributedString(page[run.range])
            text.presentationIntent = nil
            text.imageURL = nil
            if run.inlinePresentationIntent?.contains(.blockHTML) == true {
                close(); place = nil
                html(String(text.characters))
                continue
            }
            if run.presentationIntent != place { close(); place = run.presentationIntent }
            if run.inlinePresentationIntent?.contains(.inlineHTML) == true {
                if String(text.characters).lowercased().hasPrefix("<br") { runs.append((AttributedString("\n"), nil)) }
                continue
            }
            if run.inlinePresentationIntent?.contains(.lineBreak) == true { text = AttributedString("\n") }
            if run.inlinePresentationIntent?.contains(.code) != true, run.presentationIntent?.components.contains(where: { if case .codeBlock = $0.kind { true } else { false } }) != true {
                number(&text)
            }
            runs.append((text, run.imageURL?.relativeString))
        }
        close()
        if !notes.isEmpty { add(.rule) }
        for (index, note) in notes.enumerated() {
            var block = Block(id: 0, kind: .paragraph)
            block.marker = "\(index + 1)."
            block.indent = 1
            add(.paragraph, (try? AttributedString(markdown: note.text, options: .init(interpretedSyntax: .inlineOnly))) ?? AttributedString(note.text), like: block)
        }
    }

    private mutating func add(_ kind: Kind, _ text: AttributedString = AttributedString(), like block: Block? = nil) {
        var next = block ?? Block(id: 0, kind: kind)
        next = Block(id: blocks.count, kind: kind, text: text, marker: next.marker, indent: next.indent, quote: next.quote, alert: next.alert)
        blocks.append(next)
    }

    private mutating func finish(_ runs: [(text: AttributedString, picture: String?)], in place: PresentationIntent?, item: inout Int?) {
        guard !runs.isEmpty else { return }
        var text = runs.reduce(into: AttributedString()) { $0 += $1.text }
        guard let parts = place?.components else { return }
        var block = Block(id: 0, kind: .paragraph)
        var cell: (row: Int, column: Int)?, table: (id: Int, columns: [PresentationIntent.TableColumn])?
        var ordinal: (id: Int, number: Int)?, ordered: Bool?
        for part in parts {  // from the inside out
            switch part.kind {
            case .header(let level): block.kind = .heading(level)
            case .codeBlock(let language): block.kind = .code(language)
            case .thematicBreak: block.kind = .rule
            case .listItem(let number): if ordinal == nil { ordinal = (part.identity, number) }
            case .orderedList: block.indent += 1; ordered = ordered ?? true
            case .unorderedList: block.indent += 1; ordered = ordered ?? false
            case .blockQuote: block.quote = part.identity
            case .tableCell(let column): cell = (cell?.row ?? 0, column)
            case .tableRow(let row): cell?.row = row
            case .table(let columns): table = (part.identity, columns)
            default: break
            }
        }
        if let cell, let table { return put(text, row: cell.row, column: cell.column, in: table, like: block) }
        if let ordinal, ordinal.id != item {
            item = ordinal.id
            block.marker = ordered == true ? "\(ordinal.number)." : ["•", "◦", "▪"][min(block.indent - 1, 2)]
            let start = String(text.characters.prefix(4))
            if start.hasPrefix("[ ] ") || start.lowercased().hasPrefix("[x] ") {
                block.marker = start.hasPrefix("[ ]") ? "☐" : "☑"
                text.characters.removeFirst(4)
            }
        }
        if let quote = block.quote {
            if let last = blocks.last, last.quote == quote { block.alert = last.alert }
            else if let kind = String(text.characters).wholeMatch(of: /\[!(\w+)\]\s*(?s:.*)/).flatMap({ Alert(rawValue: $0.output.1.lowercased()) }) {
                block.alert = kind
                text.characters.removeFirst(kind.rawValue.count + 3)
                while text.characters.first?.isWhitespace == true { text.characters.removeFirst() }
            }
        }
        switch block.kind {
        case .code:
            if text.characters.last == "\n" { text.characters.removeLast() }
            add(block.kind, text, like: block)
        case .rule: add(.rule, like: block)
        case .paragraph where runs.contains { $0.picture != nil }:
            // Its pictures on lines of their own; one from the internet is never fetched, only its description shown.
            var words = AttributedString()
            func flush(_ page: inout MarkdownPage) {
                if !String(words.characters).allSatisfy(\.isWhitespace) { page.add(.paragraph, words, like: block); block.marker = nil }
                words = AttributedString()
            }
            for run in runs {
                if let picture = run.picture, Self.isBeside(picture) {
                    flush(&self)
                    add(.picture(picture), run.text, like: block)
                    block.marker = nil
                } else { words += run.text }
            }
            flush(&self)
        default: add(block.kind, text, like: block)
        }
    }

    private var tableID: Int?
    private mutating func put(_ text: AttributedString, row: Int, column: Int, in table: (id: Int, columns: [PresentationIntent.TableColumn]), like block: Block) {
        if tableID != table.id {
            tableID = table.id
            add(.table([], hasHeading: true, right: Set(table.columns.indices.filter { table.columns[$0].alignment == .right })), like: block)
        }
        guard case .table(var rows, let heading, let right) = blocks[blocks.count - 1].kind, column < table.columns.count else { return }
        while rows.count <= row { rows.append(Array(repeating: AttributedString(), count: table.columns.count)) }
        rows[row][column] = text
        blocks[blocks.count - 1].kind = .table(rows, hasHeading: heading, right: right)
    }

    /// A block of HTML, common at the top of a README: its pictures and its words.
    private mutating func html(_ source: String) {
        for match in source.matches(of: /<img\b[^>]*?\bsrc\s*=\s*["']([^"']+)["'][^>]*>/.ignoresCase()) {
            let alt = match.output.0.firstMatch(of: /\balt\s*=\s*["']([^"']*)["']/.ignoresCase()).map { String($0.output.1) } ?? ""
            if Self.isBeside(String(match.output.1)) { add(.picture(String(match.output.1)), AttributedString(alt)) }
            else if !alt.isEmpty { add(.paragraph, AttributedString(alt)) }
        }
        var words = source.replacing(/<(script|style)\b(?s:.*?)<\/(script|style)>|<!--(?s:.*?)-->/.ignoresCase(), with: "").replacing(/<[^>]*>/, with: "")
        for (code, sign) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&amp;", "&")] { words = words.replacingOccurrences(of: code, with: sign) }
        words = words.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
        if !words.isEmpty { add(.paragraph, AttributedString(words)) }
    }

    /// On this Mac, next to the file: no scheme, no server, no path from the root.
    static func isBeside(_ address: String) -> Bool {
        !address.isEmpty && !address.hasPrefix("/") && !address.hasPrefix("\\") && URL(string: address)?.scheme == nil && !address.contains("://")
    }

    private var numbers: [String: Int] = [:]
    /// The scheme on a footnote's number in the text, for drawing it raised; it leads nowhere.
    public static let noteScheme = "footnote"

    /// `[^name]` → its number.
    private func number(_ text: inout AttributedString) {
        for (name, number) in numbers {
            while let range = text.range(of: "[^\(name)]") {
                var raised = AttributedString("\(number)")
                raised.link = URL(string: "\(Self.noteScheme):\(number)")
                text.replaceSubrange(range, with: raised)
            }
        }
    }

    /// The `[^name]: words` lines, taken out of the page: Foundation doesn't know them. Not the ones in code.
    private static func footnotes(_ body: inout String) -> [(name: String, text: String)] {
        guard body.contains("]:") else { return [] }
        var notes: [(name: String, text: String)] = [], kept: [String] = [], fence: Character?, inNote = false
        for line in body.components(separatedBy: "\n") {
            let bare = line.trimmingCharacters(in: .whitespaces)
            if bare.hasPrefix("```") || bare.hasPrefix("~~~") { if fence == nil { fence = bare.first } else if fence == bare.first { fence = nil } }
            if fence == nil, let match = line.wholeMatch(of: /\[\^([^\]\s]+)\]:\s*(.*)/), !notes.contains(where: { $0.name == String(match.output.1) }) {
                notes.append((String(match.output.1), String(match.output.2)))
                inNote = true
            } else if inNote, fence == nil, line.first?.isWhitespace == true, !bare.isEmpty {
                notes[notes.count - 1].text += " " + bare
            } else {
                inNote = false
                kept.append(line)
            }
        }
        body = kept.joined(separator: "\n")
        return notes
    }

    /// What's between the `---` lines at the very top, as names and values.
    private static func frontMatter(_ body: inout String) -> [[AttributedString]]? {
        let lines = body.components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(where: { $0 == "---" || $0 == "..." }), end > 1 else { return nil }
        var facts: [(String, String)] = []
        for line in lines[1..<end] where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            if let colon = line.firstIndex(of: ":"), line.first?.isWhitespace == false, line.first != "-" {
                facts.append((String(line[..<colon]), line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces.union(["\"", "'"]))))
            } else if let last = facts.indices.last {
                let more = line.trimmingCharacters(in: .whitespaces.union(["-"]))
                facts[last].1 += facts[last].1.isEmpty ? more : ", " + more
            } else { return nil }  // a rule, then ordinary words
        }
        guard !facts.isEmpty else { return nil }
        body = lines[(end + 1)...].joined(separator: "\n")
        return facts.map { [AttributedString($0.0), AttributedString($0.1)] }
    }
}
