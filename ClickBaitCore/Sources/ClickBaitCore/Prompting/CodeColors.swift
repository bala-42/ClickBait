import Foundation

/// The parts of a piece of code worth a colour, for code blocks in answers (user's ask, 2026-12-26:
/// "like VS Code dark mode"). One pass over the text; no language is really parsed.
/// shortcut: one set of words for every language, upgrade if a language reads wrongly.
public enum CodeColors {
    public enum Kind: Sendable { case comment, string, number, keyword, control, function, type, property }

    static let control: Set = ["if", "else", "elif", "for", "while", "do", "return", "switch", "case", "default", "break", "continue", "try",
                               "catch", "except", "finally", "throw", "throws", "raise", "await", "async", "yield", "guard", "defer", "import",
                               "from", "export", "with", "as", "then", "fi", "done", "esac", "match", "pass", "when", "repeat", "end"]
    static let keywords: Set = ["let", "var", "const", "func", "function", "fn", "def", "class", "struct", "enum", "protocol", "interface",
                                "extension", "impl", "trait", "type", "public", "private", "internal", "static", "final", "mut", "new", "in", "of",
                                "is", "not", "and", "or", "true", "false", "nil", "null", "none", "undefined", "self", "this", "super", "lambda",
                                "void", "int", "float", "double", "bool", "char", "string", "package", "using", "namespace", "init", "some", "any"]
    static let sql: Set = ["select", "from", "where", "join", "left", "right", "inner", "outer", "on", "group", "order", "by", "insert", "into",
                           "values", "update", "set", "delete", "create", "table", "limit", "having", "as", "and", "or", "not", "null", "distinct",
                           "union", "drop", "alter", "index", "primary", "key", "is", "in", "like", "between", "desc", "asc"]
    private static let hash: Set = ["python", "py", "ruby", "rb", "bash", "sh", "zsh", "shell", "console", "yaml", "yml", "toml", "r", "perl",
                                    "make", "makefile", "dockerfile", "ini", "elixir"]

    /// The coloured parts, in order; everything between them is plain.
    public static func parts(of code: String, language: String?) -> [(range: Range<String.Index>, kind: Kind)] {
        let language = language?.lowercased() ?? ""
        let isSQL = language.hasSuffix("sql")
        // What starts a comment: "#" is a colour in CSS and a directive in C; "//" is division in Python.
        let comment = isSQL || language == "lua" ? #"--[^\n]*"#
            : hash.contains(language) ? #"(?<![^\s])#[^\n]*"#
            : language.isEmpty ? #"(?<![^\s])#\s[^\n]*|(?<!:)//[^\n]*|/\*[\s\S]*?(?:\*/|\z)"#
            : ["html", "xml", "svg"].contains(language) ? #"<!--[\s\S]*?(?:-->|\z)"#
            : #"(?<!:)//[^\n]*|/\*[\s\S]*?(?:\*/|\z)"#
        let pattern = "(\(comment))"
            + #"|("""[\s\S]*?(?:"""|\z)|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`)"#
            + #"|(?<![\w$])(0[xX][0-9a-fA-F]+|\d[\d_]*(?:\.\d+)?(?:[eE][+-]?\d+)?)"#
            + #"|([A-Za-z_$][\w$]*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var parts: [(range: Range<String.Index>, kind: Kind)] = []
        for match in regex.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
            guard let range = Range(match.range, in: code) else { continue }
            let after = code[range.upperBound...].prefix(8).drop { $0 == " " }
            func found(_ group: Int) -> Bool { match.range(at: group).location != NSNotFound }
            if found(1) { parts.append((range, .comment)) }
            else if found(2) { parts.append((range, after.first == ":" && ["json", "jsonc", "yaml", "yml"].contains(language) ? .property : .string)) }
            else if found(3) { parts.append((range, .number)) }
            else {
                let word = String(code[range]), before = code[..<range.lowerBound].last
                if before != ".", isSQL ? sql.contains(word.lowercased()) : keywords.contains(word) || ["None", "True", "False", "Self"].contains(word) {
                    parts.append((range, .keyword))
                } else if before != ".", !isSQL, control.contains(word) { parts.append((range, .control)) }
                else if after.first == "(" , word.first?.isUppercase != true { parts.append((range, .function)) }
                else if word.first?.isUppercase == true { parts.append((range, .type)) }
                else if before == "." || after.first == ":" && !after.hasPrefix("::") { parts.append((range, .property)) }
            }
        }
        return parts
    }
}
