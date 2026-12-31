import Foundation

/// How the user writes: things they typed or dictated before, for "Finish my sentence" and dictation (user's ask, 2026-12-31:
/// hold on to it, as Cotypist and TypeWhisper do). Only the user's own words; off until switched on; the app keeps it in one file.
public struct WritingMemory: Codable, Equatable, Sendable {
    public struct Text: Codable, Equatable, Sendable, Identifiable {
        public var id = UUID()
        public var text: String, app: String?, at: Date
    }

    /// The latest first.
    public private(set) var texts: [Text] = []
    public static let maxTexts = 400, maxDays = 90
    /// Shorter says nothing about how someone writes ("ok, see you").
    static let shortest = 25, longest = 600

    public init() {}

    /// False when there's too little of it, or it looks like a password, key, card or ID number.
    @discardableResult
    public mutating func add(_ text: String, app: String?, at date: Date) -> Bool {
        let text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.longest))
        guard text.count >= Self.shortest, !Memory.looksSecret(text) else { return false }
        // The same thing again, or carried on with: only the fuller one.
        if let same = texts.prefix(5).firstIndex(where: { $0.app == app && ($0.text.hasPrefix(text) || text.hasPrefix($0.text)) }) {
            let old = texts.remove(at: same)
            texts.insert(Text(text: old.text.count > text.count ? old.text : text, app: app, at: date), at: 0)
        } else {
            texts.insert(Text(text: text, app: app, at: date), at: 0)
        }
        texts = Array(texts.prefix(Self.maxTexts).filter { date.timeIntervalSince($0.at) < Double(Self.maxDays) * 86_400 })
        return true
    }

    public mutating func remove(_ id: UUID) { texts.removeAll { $0.id == id } }

    /// Whole texts to go by, at most `limit` characters: about the same thing first (`subject`), then from the same app, then
    /// the latest. The best comes last, nearest to where the model carries on.
    public func examples(app: String?, subject: String = "", limit: Int = 600) -> [String] {
        let wanted = Memory.contentWords(subject)
        let ranked = texts.enumerated().map { index, text in
            (text: text.text, shared: wanted.isEmpty ? 0 : wanted.intersection(Memory.contentWords(text.text)).count, same: text.app == app, index: index)
        }.sorted { ($1.shared, $0.same ? 0 : 1, $0.index) < ($0.shared, $1.same ? 0 : 1, $1.index) }
        var chosen: [String] = [], total = 0
        for text in ranked where total + text.text.count <= limit {
            chosen.append(text.text)
            total += text.text.count
        }
        return chosen.reversed()
    }

    /// Made-up names the user has written, for spelling them again.
    public var names: [String] { Dictation.screenNames(texts.map { ($0.text, nil) }) }

    /// What the user has added since the field held `start`: never what was there already (a letter opened, a quoted mail).
    /// Nil when `now` doesn't carry on from it: another field, or the message was sent. Long texts are read from their end only,
    /// so the start may have scrolled out of `now`.
    public static func typed(from start: String, to now: String) -> String? {
        if now.hasPrefix(start) { return String(now.dropFirst(start.count)) }
        let end = start.suffix(60)
        guard end.count >= 20, let range = now.range(of: end, options: .backwards) else { return nil }
        return String(now[range.upperBound...])
    }
}
