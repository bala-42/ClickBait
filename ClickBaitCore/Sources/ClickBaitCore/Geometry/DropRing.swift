import Foundation

/// The drop ring (user's ask, 2026-12-26, after Radial and Dropover): shake while dragging and the
/// companion opens into as many options as suit what's dragged, Ask always at the top. Where
/// each is, what suits which files. Points are from the ring's centre, y up.
public enum DropRing {
    public static let centre = 48.0, edge = 138.0
    /// How far out the options' bubbles are.
    public static let bubbles = 104.0
    /// The arc of choices outside an option that has some (Move to, Convert).
    public static let choicesFrom = 143.0, choicesTo = 219.0, choiceSpan = 32.0
    /// Farther than the dock's: a drag wobbles more than a bare pointer.
    public static let shakeLeg = 26.0

    /// Clockwise from the top; the ones that suit share the circle evenly.
    public enum Option: Int, CaseIterable, Sendable {
        /// Always at the top, the Shelf on its right and AirDrop on its left (user's ask, 2026-12-26).
        case ask
        /// Inventory's Shelf: the default, what the centre does.
        case shelf
        case copy, moveTo, zip, shrink, convert, copyText, airDrop
    }

    public enum Kind: Equatable, Sendable {
        case image, video, pdf, archive, other
        /// Words or a link, from any app.
        case text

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

    /// `kinds`: the dragged files'; empty when the app only says what they are at the drop.
    public static func suits(_ option: Option, _ kinds: [Kind]) -> Bool {
        switch option {
        case .shelf, .airDrop, .copy, .moveTo, .ask: true
        case .zip: kinds != [.text]
        case .shrink: !kinds.isEmpty && kinds.allSatisfy { [.image, .video, .pdf].contains($0) }
        case .convert: !formats(for: kinds).isEmpty
        case .copyText: !kinds.isEmpty && kinds.allSatisfy { $0 == .image || $0 == .pdf }  // words: Copy does it
        }
    }

    public static func options(for kinds: [Kind]) -> [Option] { Option.allCases.filter { suits($0, kinds) } }

    /// The middle of an option's segment, clockwise from the top.
    public static func degrees(_ option: Option, in options: [Option]) -> Double {
        Double(options.firstIndex(of: option) ?? 0) * 360 / Double(max(options.count, 1))
    }

    public static func formats(for kinds: [Kind]) -> [FileFormat] {
        guard let kind = kinds.first, kinds.allSatisfy({ $0 == kind }) else { return [] }
        switch kind {
        case .image: return [.jpeg, .png, .pdf]
        case .video: return [.mp4, .mov, .gif]
        case .pdf: return [.jpeg, .png]
        case .archive, .other, .text: return []
        }
    }

    /// Shrink's sizes in MB: the ones under the largest file's `bytes` (nil: not known yet). Only for
    /// pictures and videos, which can be made to fit one; a PDF is just made smaller.
    public static func sizes(for kinds: [Kind], largest bytes: Int64?) -> [Int] {
        guard !kinds.isEmpty, kinds.allSatisfy({ $0 == .image || $0 == .video }) else { return [] }
        return [1, 2, 5, 10].filter { Int64($0) * 1_000_000 < bytes ?? .max }
    }

    /// What's under the pointer; nil lets go of it all. `open`: the option whose choices show.
    public static func target(x: Double, y: Double, options: [Option], open: Option?, choices: Int) -> Target? {
        let reach = hypot(x, y)
        if reach <= centre { return .option(.shelf) }
        let angle = (atan2(x, y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        if reach <= edge {
            guard !options.isEmpty else { return nil }
            return .option(options[Int((angle * Double(options.count) / 360).rounded()) % options.count])
        }
        guard let open, choices > 0, reach <= choicesTo else { return nil }
        var off = angle - degrees(open, in: options)
        if off > 180 { off -= 360 } else if off < -180 { off += 360 }
        let index = Int((off / choiceSpan + Double(choices) / 2).rounded(.down))
        return (0..<choices).contains(index) ? .choice(open, index) : .option(open)
    }

    /// Degrees of a choice's middle.
    public static func degrees(_ option: Option, in options: [Option], choice: Int, of count: Int) -> Double {
        degrees(option, in: options) + (Double(choice) - Double(count - 1) / 2) * choiceSpan
    }

    /// The ring's centre for a pointer at `x`, `y`: there, or as near as keeps all of it on `screen`.
    public static func place(x: Double, y: Double, on screen: Rect) -> Point {
        let room = choicesTo + 8
        return Point(x: min(max(x, screen.minX + room), screen.maxX - room), y: min(max(y, screen.minY + room), screen.maxY - room))
    }
}
