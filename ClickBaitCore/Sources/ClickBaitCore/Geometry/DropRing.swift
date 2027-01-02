import Foundation

/// The drop ring (user's ask, 2026-12-26, after Radial and Dropover): shake while dragging and the
/// companion opens into as many options as suit what's dragged, Ask at the top when it can be asked about. Where
/// each is, what suits which files. Points are from the ring's centre, y up.
public enum DropRing {
    /// How far out the options' bubbles are: closer in when there are fewer (user's ask, 2026-12-27), down
    /// to four, where the pill in the middle just fits.
    public static func bubbles(_ count: Int) -> Double { 48 + 7 * Double(min(max(count, 4), 8)) }
    static func centre(_ count: Int) -> Double { min(48, bubbles(count) - 34) }
    static func edge(_ count: Int) -> Double { bubbles(count) + 34 }
    /// The arc of choices outside an option that has some (Move to, Convert, Shrink): its middle, and how far it goes.
    public static func choices(_ count: Int) -> Double { bubbles(count) + 77 }
    static func choicesTo(_ count: Int) -> Double { bubbles(count) + 115 }
    /// The farthest any ring goes.
    public static let farthest = choicesTo(8)
    public static let choiceSpan = 32.0
    /// Farther than the dock's: a drag wobbles more than a bare pointer.
    static let shakeLeg = 18.0
    /// One way, side to side or up and down. A hand holding a file is slower than a bare pointer.
    public static let shake = ShakeDetector(leg: shakeLeg, window: 1)

    /// Clockwise from the top; the ones that suit share the circle evenly.
    public enum Option: Int, CaseIterable, Sendable {
        /// At the top, the Shelf on its right and AirDrop on its left (user's ask, 2026-12-26).
        case ask
        /// Inventory's Shelf: the default, what the centre does.
        case shelf
        /// A web link's own (user's ask, 2027-01-01), and a saved page's.
        case savePage, openLink, openPage
        case copy, moveTo, peek, zip, shrink, convert, copyText, airDrop
    }

    public enum Kind: Equatable, Sendable {
        case image, video, pdf, archive, folder, other
        /// Nothing to read or see: sound, disk images, programs, fonts.
        case wordless
        /// Words, from any app.
        case text
        /// A web link, dragged or in a file of its own; a saved page.
        case link, page

        public static func of(_ path: String, archives: Set<String>) -> Kind {
            let ext = (path as NSString).pathExtension.lowercased()
            if ext == "pdf" { return .pdf }
            if archives.contains(ext) { return .archive }
            switch SmartSearch.Kind.of(path) {
            case .image: return .image
            case .video: return .video
            default: return .other
            }
        }
    }

    public enum Target: Equatable, Sendable {
        case option(Option), choice(Option, Int)
        public var option: Option {
            switch self {
            case .option(let option), .choice(let option, _): option
            }
        }
    }

    /// What's being dragged. `kinds`: one per item; empty when the app only says at the drop.
    public struct Drag: Equatable, Sendable {
        public var kinds: [Kind]
        /// The files' extensions; empty when they aren't written yet.
        public var extensions: [String]
        /// The largest file's bytes; nil when it isn't written yet.
        public var largest: Int64?

        public init(_ kinds: [Kind] = [], extensions: [String] = [], largest: Int64? = nil) {
            (self.kinds, self.extensions, self.largest) = (kinds, extensions, largest)
        }
    }

    /// Only what there's a point in (user's ask, 2026-12-26: "no need for zip when it is one single file").
    public static func suits(_ option: Option, _ drag: Drag) -> Bool {
        let kinds = drag.kinds
        func all(_ these: Kind...) -> Bool { !kinds.isEmpty && kinds.allSatisfy(these.contains) }
        // Not files yet: nothing to move or zip.
        let words = drag.extensions.isEmpty && kinds.contains { $0 == .text || $0 == .link }
        return switch option {
        case .savePage, .openLink: kinds == [.link]
        case .openPage: kinds == [.page]
        case .shelf, .airDrop, .copy: true
        case .ask: kinds.isEmpty || kinds.contains { $0 != .folder && $0 != .wordless }
        case .moveTo: !(words && all(.text, .link))
        case .peek: kinds == [.archive]  // what's inside, one at a time
        case .zip: all(.archive) || !words && (kinds.count > 1 || kinds == [.folder])  // archives: Extract
        case .shrink: all(.image, .video, .pdf) && drag.largest ?? .max > 1_000_000
        case .convert: !formats(for: drag).isEmpty
        case .copyText: all(.image, .pdf)  // words: Copy does it
        }
    }

    public static func options(for drag: Drag) -> [Option] { Option.allCases.filter { suits($0, drag) } }

    /// The middle of an option's segment, clockwise from the top.
    public static func degrees(_ option: Option, in options: [Option]) -> Double {
        Double(options.firstIndex(of: option) ?? 0) * 360 / Double(max(options.count, 1))
    }

    /// What they can become, without the format they all have already.
    public static func formats(for drag: Drag) -> [FileFormat] {
        guard let kind = drag.kinds.first, drag.kinds.allSatisfy({ $0 == kind }) else { return [] }
        let offered: [FileFormat] = switch kind {
        case .image: [.jpeg, .png, .pdf]
        case .video: [.mp4, .mov, .gif]
        case .pdf: [.jpeg, .png]
        default: []
        }
        return offered.filter { format in drag.extensions.isEmpty || !drag.extensions.allSatisfy { FileFormat.named($0) == format } }
    }

    /// Shrink's sizes in MB: the four nearest under the largest file's own (user's ask, 2026-12-27), or the
    /// smallest four when its size isn't known yet. Only for pictures and videos, which can be made to fit
    /// one; a PDF is just made smaller.
    public static func sizes(for drag: Drag) -> [Int] {
        guard !drag.kinds.isEmpty, drag.kinds.allSatisfy({ $0 == .image || $0 == .video }) else { return [] }
        let sizes = [1, 2, 5, 10, 20, 25, 50, 100]
        guard let largest = drag.largest else { return Array(sizes.prefix(4)) }
        return sizes.filter { Int64($0) * 1_000_000 < largest }.suffix(4)
    }

    /// What's under the pointer; nil lets go of it all. `open`: the option whose choices show.
    public static func target(x: Double, y: Double, options: [Option], open: Option?, choices: Int) -> Target? {
        let reach = hypot(x, y)
        if reach <= centre(options.count) { return .option(.shelf) }
        let angle = (atan2(x, y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        if reach <= edge(options.count) {
            guard !options.isEmpty else { return nil }
            return .option(options[Int((angle * Double(options.count) / 360).rounded()) % options.count])
        }
        guard let open, choices > 0, reach <= choicesTo(options.count) else { return nil }
        var off = angle - degrees(open, in: options)
        if off > 180 { off -= 360 } else if off < -180 { off += 360 }
        let index = Int((off / choiceSpan + Double(choices) / 2).rounded(.down))
        return (0..<choices).contains(index) ? .choice(open, index) : nil  // past the ring: nothing
    }

    /// Degrees of a choice's middle.
    public static func degrees(_ option: Option, in options: [Option], choice: Int, of count: Int) -> Double {
        degrees(option, in: options) + (Double(choice) - Double(count - 1) / 2) * choiceSpan
    }

    /// The ring's centre for a pointer at `x`, `y`: there, or as near as keeps all of it on `screen`.
    public static func place(x: Double, y: Double, on screen: Rect) -> Point {
        let room = farthest + 8
        return Point(x: min(max(x, screen.minX + room), screen.maxX - room), y: min(max(y, screen.minY + room), screen.maxY - room))
    }
}
