import Foundation

/// "write me the command to check Python version", said with fn+⌃ in a terminal or an editor: the command itself is typed,
/// never run (user's ask, 2027-01-02). Everything else said there is still typed as said, since it may be a prompt to an
/// assistant: it takes a request word, the word "command" soon after it, and what it's for. In the languages the speech models hear.
public enum ShellCommand {
    public static func isAsked(_ heard: String) -> Bool {
        let text = ImpliedPointer.normalized(heard)
        // By code point: a Hindi or Tamil vowel sign makes its letter another `Character`.
        func has(_ part: String) -> Bool { (text as NSString).range(of: part, options: .literal).location != NSNotFound }
        if loose.contains(where: { $0.nouns.contains(where: has) && $0.asks.contains(where: has) }) { return true }
        var words = text.split(separator: " ").map(String.init)[...]
        while let first = words.first, polite.contains(first) { words.removeFirst() }
        guard let opener = openers.first(where: { words.starts(with: $0) }) else { return false }
        words = words.dropFirst(opener.count)
        // Near the request word: "the", "a Python", "me the git".
        guard let noun = words.prefix(6).firstIndex(where: nouns.contains) else { return false }
        let between = words[..<noun], after = words[(noun + 1)...]
        // "what the command does" asks about one; "the command you ran" is one that's already there.
        guard between.allSatisfy({ !about.contains($0) }), let purpose = after.prefix(4).firstIndex(where: purposes.contains),
              after[..<purpose].allSatisfy({ !about.contains($0) }) else { return false }
        return purpose < words.endIndex - 1
    }

    /// The model's command as it's typed: no code fence, no "$ ", nothing but text. Lines joined where the command carries on.
    public static func clean(_ text: String) -> String? {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        lines.removeAll { $0.isEmpty || $0.hasPrefix("```") }
        var command = lines.joined(separator: "\n").replacingOccurrences(of: "\\\n", with: "")
        if command.hasPrefix("$ ") { command.removeFirst(2) }
        // qwen3.5:9b writes Linux's ps whatever it's told; a Mac's has no --sort.
        if command.hasPrefix("ps ") {
            command = command.replacingOccurrences(of: #"--sort[= ]-?%?(mem|rss)"#, with: "-m", options: .regularExpression)
                .replacingOccurrences(of: #"--sort[= ]-?%?p?cpu"#, with: "-r", options: .regularExpression)
        }
        command.unicodeScalars.removeAll { $0 != "\n" && CharacterSet.controlCharacters.contains($0) }
        return command.isEmpty ? nil : command
    }

    /// Several lines could run as they're pasted, so they're only copied.
    public static func isSafeToPaste(_ command: String) -> Bool { !command.contains(where: \.isNewline) }

    static let polite: Set = ["please", "can", "could", "you", "now", "ok", "okay", "hey", "por", "favor", "bitte", "tolong", "пожалуйста"]
    private static func phrases(_ all: String) -> [[String]] { all.split(separator: "|").map { $0.split(separator: " ").map(String.init) } }
    static let openers = phrases("""
        write|give|show|tell me|get me|find|i need|i want|what is|what s|whats|what|which|\
        escribe|escríbeme|escribeme|dame|dime|cuál es|cual es|qué|que|\
        écris|ecris|écrivez|donne|donnez|quelle est|quelle|\
        schreib|schreibe|gib|zeig|was ist|wie lautet|wie ist|welcher|\
        scrivi|scrivimi|dammi|dimmi|qual è|qual é|escreva|escreve|me dê|me dá|dá me|diga|qual o|\
        schrijf|geef|wat is|skriv|ge|ge mig|giv|giv mig|vad är|hva er|hvad er|kirjoita|anna|\
        napisz|podaj|jaka jest|napiš|dej|napíš|scrie|dă|dă mi|care este|írd|add meg|\
        напиши|дай|покажи|скажи|какая|какой|яка|\
        tulis|tuliskan|beri|bagi|apa|cho tôi|viết|lệnh nào
        """)
    static let nouns: Set = ["command", "commands", "one liner", "liner", "oneliner", "query", "regex",
                             "comando", "comandos", "commande", "requête", "befehl", "kommando", "opdracht", "commando", "kommandot", "kommandoen",
                             "komento", "komennon", "polecenie", "komendę", "komenda", "příkaz", "príkaz", "comanda", "comandă", "parancsot", "parancs",
                             "команда", "команду", "perintah", "arahan", "command", "lệnh"]
    static let purposes: Set = ["to", "for", "that", "which", "para", "que", "pour", "um", "zum", "für", "der", "per", "che", "om", "för", "at", "til", "att",
                                "jolla", "do", "żeby", "aby", "k", "pro", "na", "pentru", "care", "ami", "для", "чтобы", "щоб", "untuk", "để"]
    /// Words that make it talk about a command, not ask for one.
    static let about: Set = ["what", "why", "how", "does", "did", "you", "i", "we", "this", "these", "failed", "is", "was", "palette", "prompt"]

    /// Languages that say what it's for first, or are written without spaces.
    private struct Loose { let nouns: [String], asks: [String] }
    private static let loose = [
        Loose(nouns: ["命令", "指令"], asks: ["写", "寫", "给我", "給我", "告诉我", "告訴我"]),
        Loose(nouns: ["コマンド"], asks: ["書いて", "教えて", "ください", "ちょうだい"]),
        Loose(nouns: ["명령어", "명령"], asks: ["써 줘", "써줘", "알려", "작성"]),
        Loose(nouns: ["कमांड", "कमान्ड"], asks: ["लिख", "बता", "दो", "दीजिए"]),
        Loose(nouns: ["கட்டளை", "கமாண்ட்"], asks: ["எழுது", "சொல்", "கொடு"]),
        Loose(nouns: ["คำสั่ง"], asks: ["เขียน", "ขอ", "บอก"]),
        Loose(nouns: ["komutu", "komutunu"], asks: ["yaz", "ver", "söyle"]),
        Loose(nouns: ["أمر", "الأمر"], asks: ["اكتب", "أعطني", "اعطني"]),
    ]
}
