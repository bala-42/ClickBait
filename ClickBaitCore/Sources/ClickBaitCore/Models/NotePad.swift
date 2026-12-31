import Foundation

/// Inventory's note as a pad of pages (user's ask, 2026-12-31, after Antinote): oldest first, one of them on top. Never empty.
public struct NotePad: Codable, Equatable, Sendable {
    public struct Page: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public var text: String
        public init(_ text: String = "") { (id, self.text) = (UUID(), text) }
        public var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public private(set) var pages: [Page]
    public private(set) var at: Int
    /// Thrown away, the last one last: they can come back.
    public private(set) var bin: [Page] = []
    static let mostBinned = 20

    /// Notes from before there were pages; the first of them on top.
    public init(_ texts: [String] = []) {
        let kept = texts.map(Page.init).filter { !$0.isBlank }
        (pages, at) = (kept.isEmpty ? [Page()] : kept, 0)
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        pages = try box.decode([Page].self, forKey: .pages)
        if pages.isEmpty { pages = [Page()] }
        at = min(max(try box.decode(Int.self, forKey: .at), 0), pages.count - 1)
        bin = try box.decode([Page].self, forKey: .bin)
    }

    public var page: Page { pages[at] }
    public var text: String {
        get { pages[at].text }
        set { pages[at].text = newValue }
    }

    /// +1 the next newer page, −1 the one before. Past the newest is a new one; an empty page is gone once left. False: nowhere to go.
    @discardableResult public mutating func turn(_ step: Int) -> Bool {
        let blank = page.isBlank
        if step > 0 {
            if at == pages.count - 1 {
                guard !blank else { return false }
                pages.append(Page())
                at += 1
            } else if blank { pages.remove(at: at) } else { at += 1 }
        } else {
            guard at > 0 else { return false }
            if blank { pages.remove(at: at) }
            at -= 1
        }
        return true
    }

    /// A new page at the end, or the empty one already there.
    public mutating func add() {
        if page.isBlank, pages.count > 1 { pages.remove(at: at) }
        if pages.last?.isBlank != true { pages.append(Page()) }
        at = pages.count - 1
    }

    /// To the page with this id (a search's, or the newest).
    public mutating func open(_ id: UUID) {
        guard id != page.id, pages.contains(where: { $0.id == id }) else { return }
        if page.isBlank { pages.remove(at: at) }
        at = pages.firstIndex { $0.id == id } ?? pages.count - 1
    }

    /// This page to the front, the newest place.
    public mutating func promote() {
        pages.append(pages.remove(at: at))
        at = pages.count - 1
    }

    /// Pages with every word of `words`, newest first; all of them for none.
    public func search(_ words: String) -> [Page] {
        let wanted = words.split(whereSeparator: \.isWhitespace)
        return pages.reversed().filter { page in !page.isBlank && wanted.allSatisfy { page.text.localizedStandardContains($0) } }
    }

    /// This page away, the one before it on top.
    public mutating func discard() {
        let gone = pages.remove(at: at)
        if !gone.isBlank { bin = Array((bin + [gone]).suffix(Self.mostBinned)) }
        if pages.isEmpty { pages = [Page()] }
        at = max(min(at, pages.count) - 1, 0)
    }

    /// The last one thrown away, back at the end and on top.
    public mutating func bringBack() {
        guard let page = bin.popLast() else { return }
        if self.page.isBlank { pages.remove(at: at) }
        pages.append(page)
        at = pages.count - 1
    }
}
