import SwiftUI

/// Words as a pen leaves them (user's ask, 2026-12-25): no letter twice the same, each a little
/// up or down, leaning or larger, as the drawings beside them (`BrushStroke`).
struct HandText: View {
    let text: String
    var size: CGFloat = 14

    var body: some View {
        let ink = Self.ink(text, size: size)
        ink.path.fill(style: FillStyle())
            .overlay(ink.path.stroke(style: StrokeStyle(lineWidth: size * 0.022, lineJoin: .round)))
            .frame(width: ink.size.width, height: ink.size.height)
            .accessibilityElement()
            .accessibilityLabel(text)
    }

    /// The few words on the notes, each worked out once.
    private static var kept: [String: (path: Path, size: CGSize)] = [:]
    static func ink(_ text: String, size: CGFloat) -> (path: Path, size: CGSize) {
        let key = "\(size) \(text)"
        if let ink = kept[key] { return ink }
        let ink = write(text, size: size)
        kept[key] = ink
        return ink
    }

    private static func write(_ text: String, size: CGFloat) -> (path: Path, size: CGSize) {
        // HanziPen is a download on some Macs: Bradley Hand is on all of them.
        let font = NSFont(name: "HanziPenSC-W5", size: size) ?? NSFont(name: "BradleyHandITCTT-Bold", size: size) ?? .systemFont(ofSize: size)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        var seed = text.unicodeScalars.reduce(UInt64(7)) { ($0 &* 31 &+ UInt64($1.value)) & 0xFF_FFFF }
        func stray(_ most: CGFloat) -> CGFloat {  // the same every time it's drawn
            seed = (seed &* 1_103_515_245 &+ 12345) & 0x7FFF_FFFF
            return (CGFloat(seed >> 8 & 0xFFFF) / 32768 - 1) * most
        }
        let ascent = font.ascender, letters = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run), all = CFRange()
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, all, &glyphs)
            CTRunGetPositions(run, all, &places)
            let used = (CTRunGetAttributes(run) as? [NSAttributedString.Key: Any])?[.font] as? NSFont ?? font
            for index in 0..<count {
                var turn = CGAffineTransform(translationX: places[index].x + stray(size * 0.015), y: ascent - places[index].y + stray(size * 0.05))
                    .rotated(by: stray(0.08)).scaledBy(x: 1 + stray(0.05), y: -(1 + stray(0.08)))
                if let letter = CTFontCreatePathForGlyph(used, glyphs[index], &turn) { letters.addPath(letter) }
            }
        }
        return (Path(letters), CGSize(width: ceil(CTLineGetTypographicBounds(line, nil, nil, nil)), height: ceil(ascent - font.descender)))
    }
}
