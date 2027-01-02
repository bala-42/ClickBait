import Foundation

/// A web link that can be saved as a page (user's ask, 2027-01-01).
public enum PageLink {
    /// The link `text` is, when it's nothing else. Secure: http goes up to https, but on this Mac. None with a name or password in it.
    public static func only(in text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Clipboard keeps the first 2,000 characters: a longer link may have lost its end.
        guard text.count < 2000, !text.contains(where: \.isWhitespace), var parts = URLComponents(string: text),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host?.lowercased(), parts.user == nil, parts.password == nil else { return nil }
        let here = isHere(host)
        guard here || host.contains(".") else { return nil }
        if scheme == "http", !here { (parts.scheme, parts.port) = ("https", parts.port == 80 ? nil : parts.port) }
        parts.fragment = nil
        return parts.url
    }

    /// Where a page may take us on its way: secure, or this Mac.
    public static func allows(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return false }
        return url.scheme?.lowercased() == "https" || url.scheme?.lowercased() == "http" && isHere(host)
    }

    private static func isHere(_ host: String) -> Bool { host == "localhost" || host == "127.0.0.1" }

    /// A page's title as a file's name.
    public static func fileName(title: String, host: String) -> String {
        let bad = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        let clean = title.components(separatedBy: bad).joined(separator: " ").split(separator: " ").joined(separator: " ")
        let name = String(clean.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return name.isEmpty ? host : name
    }
}

/// A site's robots.txt, as RFC 9309 reads it: the group naming us, else everyone's; the longest rule that fits wins, allow on a tie.
public struct RobotsRules: Equatable, Sendable {
    private struct Rule: Equatable, Sendable { let allows: Bool, path: String }
    private var rules: [Rule] = []
    public static let agent = "clickbait"

    /// Where a page's site keeps its rules.
    public static func address(for page: URL) -> URL? {
        guard var parts = URLComponents(url: page, resolvingAgainstBaseURL: false) else { return nil }
        (parts.path, parts.query, parts.fragment) = ("/robots.txt", nil, nil)
        return parts.url
    }

    /// From the site's answer. No such file: no rules. Nil when it can't say just now, which counts as no.
    public init?(status: Int, text: String) {
        switch status {
        case 200..<300: self.init(text)
        case 429: return nil
        case 400..<500: self.init("")
        default: return nil
        }
    }

    public init(_ text: String) {
        var ours: [Rule] = [], everyones: [Rule] = []
        var agents: Set<String> = [], named = false, inRules = false
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.prefix { $0 != "#" }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}"))).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "user-agent":
                if inRules { (agents, inRules) = ([], false) }
                let agent = String(value.lowercased().prefix { $0 != "/" && $0 != " " })
                agents.insert(agent)
                if agent == Self.agent { named = true }
            case "allow", "disallow":
                inRules = true
                guard !value.isEmpty else { continue }
                let rule = Rule(allows: key == "allow", path: Self.plain(value))
                if agents.contains(Self.agent) { ours.append(rule) }
                if agents.contains("*") { everyones.append(rule) }
            default: continue
            }
        }
        rules = named ? ours : everyones
    }

    public func allows(_ page: URL) -> Bool {
        guard let parts = URLComponents(url: page, resolvingAgainstBaseURL: false) else { return false }
        let path = Self.plain((parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath) + (parts.percentEncodedQuery.map { "?" + $0 } ?? ""))
        let fitting = rules.filter { Self.fits($0.path, path) }
        guard let longest = fitting.map(\.path.count).max() else { return true }
        return fitting.contains { $0.path.count == longest && $0.allows }
    }

    private static func plain(_ path: String) -> String { path.removingPercentEncoding ?? path }

    /// `*` is anything, `$` at the end is the end; otherwise the path only has to begin so.
    private static func fits(_ rule: String, _ path: String) -> Bool {
        let ends = rule.hasSuffix("$")
        let parts = (ends ? String(rule.dropLast()) : rule).components(separatedBy: "*")
        guard let first = parts.first, path.hasPrefix(first) else { return false }
        var rest = path.dropFirst(first.count)
        guard parts.count > 1 else { return !ends || rest.isEmpty }
        for (index, part) in parts.enumerated().dropFirst() where !part.isEmpty {
            if ends, index == parts.count - 1 { return rest.hasSuffix(part) }
            guard let found = rest.range(of: part) else { return false }
            rest = rest[found.upperBound...]
        }
        return !ends || parts.last?.isEmpty == true
    }
}
