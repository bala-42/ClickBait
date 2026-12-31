import ClickBaitCore
import SwiftUI

/// Deckhand's look, from the user's own mockups (`DeckLayout`): flat pastel colour, black ink, outlines.
/// Each colour has a light and a dark side, by colour scheme; the app is dark.
enum Paper {
    static let sheet = Color(light: 0xF5F6F8, dark: 0x232428)
    /// The Units machine's keys, the papers on Toolbox's panels and the tool notes that come out of them.
    static let warm = Color(hex: 0xFFFBF7)
    static let stripColor = Color(light: 0xE3E5E9, dark: 0x2D2E33)
    static let ink = Color(light: 0x17181B, dark: 0xF1F2F4)
    static let soft = Color(light: 0x33353B, dark: 0xD3D6DD)
    static let pen = Color(light: 0x17181B, dark: 0xF1F2F4)
    /// The pen on black.
    static let chalk = Color(hex: 0x9DB4FF)
    static let wash = Color(hex: 0xFFEFC4)
    static let green = Color(light: 0x23803D, dark: 0x4CC26B)
    /// Where you write on a card: a darker shade of the card itself (user's ask, 2026-12-30, after NotchOwl's finish).
    static let field = ink.opacity(0.1)
    /// Today's note among the days ahead.
    static let blush = Color(hex: 0xFBE9E8)
    static let corner: CGFloat = 14
    /// Which set the cards wear.
    static let notes = NSAppearance.Name.darkAqua
    /// A sheet's strip along its top.
    static let strip: CGFloat = 34
    static func hand(_ size: CGFloat) -> Font { .custom("BradleyHandITCTT-Bold", size: size) }
}

/// Paper's grain, laid over a card's colour and under its words (user's ask, 2026-12-28, after
/// NotchOwl's cards; drawn afresh): a fine tooth, cream flecks and a few dark specks. One picture,
/// made once and as big as the open card, so moving cards only ever moves it. Stronger since
/// 2026-12-30, like felt (user's pick); the copy preview and the printed paper keep the fine one.
struct PaperGrain: View {
    /// On white or cream paper, where cream flecks don't show: tan ones.
    var pale = false
    /// Repeated, on something that can be larger than a card (the pad).
    var tiled = false

    var body: some View {
        Color.clear.overlay {
            if let sheet = pale ? Self.paleFelt : Self.felt {
                if tiled { Image(decorative: sheet, scale: 2).resizable(resizingMode: .tile) } else { Image(decorative: sheet, scale: 2) }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Takes a moment to draw: made at launch, off the main thread.
    nonisolated static let sheet: CGImage? = draw(width: 1280, height: 728)
    nonisolated static let paleSheet: CGImage? = draw(width: 1280, height: 728, pale: true)
    nonisolated static let felt: CGImage? = draw(width: 1280, height: 728, felt: true)
    nonisolated static let paleFelt: CGImage? = draw(width: 1280, height: 728, pale: true, felt: true)

    nonisolated static func draw(width: Int, height: Int, pale: Bool = false, felt: Bool = false) -> CGImage? {
        guard let context = Dice.canvas(width: width, height: height), let data = context.data else { return nil }
        var dice = Dice()
        // The tooth: each dot a little lighter or darker (black, or white at the same strength).
        let dots = data.bindMemory(to: UInt32.self, capacity: width * height)
        for index in 0..<(width * height) {
            let value = dice.next() >> 40, strength = UInt32(value & 0x0F)
            dots[index] = value & 0x10 == 0 ? strength << 24 : strength &* 0x0101_0101
        }
        // Felt's nap: soft tufts a point or so wide, over the tooth.
        if felt {
            for index in 0..<(width * height / 9) {
                let light = index % 2 == 0, wide = 2 + dice.unit() * 3
                context.setFillColor(CGColor(gray: light ? 1 : 0, alpha: (light ? 0.04 : 0.02) + dice.unit() * (light ? 0.09 : 0.045)))
                context.fillEllipse(in: CGRect(x: dice.unit() * CGFloat(width), y: dice.unit() * CGFloat(height), width: wide, height: wide * 0.7))
            }
        }
        // The fibres: short and at any angle.
        func unit() -> CGFloat { dice.unit() }
        context.setLineCap(.round)
        for index in 0..<(width * height / 130) {
            let dark = index % 4 == 0, turn = unit() * .pi, length = 0.5 + unit() * (dark ? 1.5 : 2.5)
            let start = CGPoint(x: unit() * CGFloat(width), y: unit() * CGFloat(height))
            context.setStrokeColor(dark ? CGColor(red: 0.15, green: 0.12, blue: 0.1, alpha: 0.06 + unit() * 0.12)
                : pale ? CGColor(red: 0.62, green: 0.52, blue: 0.36, alpha: 0.1 + unit() * 0.28) : CGColor(red: 1, green: 0.98, blue: 0.86, alpha: 0.08 + unit() * 0.26))
            context.setLineWidth(1 + unit() * 1.2)
            context.move(to: start)
            context.addLine(to: CGPoint(x: start.x + cos(turn) * length, y: start.y + sin(turn) * length))
            context.strokePath()
        }
        return context.makeImage()
    }
}

/// A cutting mat's rubber (user's ask, 2026-12-28): pebbled, with old knife cuts, mostly along its
/// rulings. Made once, as the paper's grain is; repeated on something taller than a card.
struct MatGrain: View {
    var body: some View {
        if let sheet = Self.sheet {
            Image(decorative: sheet, scale: 2).resizable(resizingMode: .tile).allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    nonisolated static let sheet: CGImage? = draw(width: 1280, height: 728)

    nonisolated static func draw(width: Int, height: Int) -> CGImage? {
        guard let context = Dice.canvas(width: width, height: height) else { return nil }
        var dice = Dice()
        for x in stride(from: 0, to: width, by: 4) {
            for y in stride(from: 0, to: height, by: 4) {
                let at = CGPoint(x: CGFloat(x) + dice.unit() * 2, y: CGFloat(y) + dice.unit() * 2), wide = 1.4 + dice.unit() * 1.6
                context.setFillColor(CGColor(gray: 1, alpha: 0.015 + dice.unit() * 0.065))
                context.fillEllipse(in: CGRect(origin: at, size: CGSize(width: wide, height: wide)))
            }
        }
        for index in 0..<110 {
            let along = index % 5 == 0 ? dice.unit() * .pi : (index % 2 == 0 ? 0 : .pi / 2) + (dice.unit() - 0.5) * 0.12
            let from = CGPoint(x: dice.unit() * CGFloat(width), y: dice.unit() * CGFloat(height)), length = 40 + dice.unit() * 260
            // A cut: its dark slit, and light on the lip beside it.
            for (shift, colour) in [(0.0, CGColor(gray: 0, alpha: 0.55)), (1.2, CGColor(gray: 1, alpha: 0.06 + dice.unit() * 0.14))] {
                context.setStrokeColor(colour)
                context.setLineWidth(1)
                context.move(to: CGPoint(x: from.x + shift, y: from.y + shift))
                context.addLine(to: CGPoint(x: from.x + shift + cos(along) * length, y: from.y + shift + sin(along) * length))
                context.strokePath()
            }
        }
        return context.makeImage()
    }
}

/// Tracing paper (user's ask, 2026-12-30: "i meant like tracing / vellum paper"): cloudy where the pulp lies thicker, with short
/// pale fibres and a fine, even tooth. For something see-through.
struct VellumGrain: View {
    var body: some View {
        ZStack {
            // Stretched rather than repeated: its clouds would show a seam.
            if let clouds = Self.clouds { Image(decorative: clouds, scale: 1).resizable().interpolation(.high) }
            if let fibres = Self.fibres { Image(decorative: fibres, scale: 2).resizable(resizingMode: .tile) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    nonisolated static let clouds: CGImage? = {
        guard let context = Dice.canvas(width: 480, height: 320) else { return nil }
        var dice = Dice()
        for _ in 0..<420 {
            let wide = 14 + dice.unit() * 46, thick = dice.unit() > 0.45
            let at = CGPoint(x: dice.unit() * 480, y: dice.unit() * 320), alpha = 0.03 + dice.unit() * 0.09
            let colours = [CGColor(gray: thick ? 1 : 0.42, alpha: thick ? alpha * 1.6 : alpha * 0.55), CGColor(gray: thick ? 1 : 0.42, alpha: 0)]
            guard let soft = CGGradient(colorsSpace: nil, colors: colours as CFArray, locations: [0, 1]) else { continue }
            context.drawRadialGradient(soft, startCenter: at, startRadius: 0, endCenter: at, endRadius: wide, options: [])
        }
        return context.makeImage()
    }()

    nonisolated static let fibres: CGImage? = {
        let width = 1280, height = 728
        guard let context = Dice.canvas(width: width, height: height), let data = context.data else { return nil }
        var dice = Dice()
        let dots = data.bindMemory(to: UInt32.self, capacity: width * height)
        for index in 0..<(width * height) {
            let value = dice.next() >> 40, strength = UInt32(value & 0x0F)
            dots[index] = value & 0x10 == 0 ? strength << 24 : strength &* 0x0101_0101
        }
        context.setLineCap(.round)
        for index in 0..<4200 {
            let dark = index % 5 == 0, turn = dice.unit() * 2 * .pi, length = 4 + dice.unit() * 13, bend = (dice.unit() - 0.5) * length * 0.4
            let start = CGPoint(x: dice.unit() * CGFloat(width), y: dice.unit() * CGFloat(height))
            let end = CGPoint(x: start.x + cos(turn) * length, y: start.y + sin(turn) * length)
            context.setStrokeColor(CGColor(gray: dark ? 0.3 : 1, alpha: (dark ? 0.05 : 0.08) + dice.unit() * (dark ? 0.08 : 0.2)))
            context.setLineWidth(0.7 + dice.unit() * 0.9)
            context.move(to: start)
            context.addQuadCurve(to: end, control: CGPoint(x: (start.x + end.x) / 2 - sin(turn) * bend, y: (start.y + end.y) / 2 + cos(turn) * bend))
            context.strokePath()
        }
        return context.makeImage()
    }()
}

/// For the drawn textures: the same throws every time, and something to draw on.
private struct Dice {
    private var seed: UInt64 = 0x9E37_79B9_7F4A_7C15

    mutating func next() -> UInt64 {
        seed ^= seed << 13
        seed ^= seed >> 7
        seed ^= seed << 17
        return seed
    }

    /// 0 up to 1.
    mutating func unit() -> CGFloat { CGFloat(next() >> 40) / CGFloat(1 << 24) }

    static func canvas(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
}

extension View {
    /// A panel on a card: a lighter (or darker) piece of the same paper, grain and all.
    func paperPanel(_ colour: Color, corner: CGFloat) -> some View {
        background { ZStack { colour; PaperGrain() }.clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous)) }
    }
}

/// The one line on a card: soft dots.
struct DottedLine: View {
    var body: some View {
        Canvas { context, size in
            let line = Path { $0.move(to: CGPoint(x: 1, y: size.height / 2)); $0.addLine(to: CGPoint(x: size.width - 1, y: size.height / 2)) }
            context.stroke(line, with: .foreground, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [0, 5]))
        }
        .frame(height: 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The dotted sheet everything is on.
struct PaperSheet: View {
    var body: some View { ZStack { Paper.sheet; DotGrid() } }
}

/// The one button: filled with pen (the main one, or on), else an outline.
struct PaperButtonStyle: ButtonStyle {
    var selected = false
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundStyle(selected ? NotchPalette.well : Paper.ink)
            .padding(.horizontal, compact ? 7 : 13)
            .frame(height: compact ? 22 : 28)
            .background(selected ? Paper.pen : Paper.ink.opacity(configuration.isPressed ? 0.1 : 0), in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? .clear : Paper.ink.opacity(0.35), lineWidth: 1))
            .opacity(!isEnabled ? 0.4 : selected && configuration.isPressed ? 0.8 : 1)
            .contentShape(Capsule())
    }
}

/// A card with nothing in it yet: a big symbol, what it's for, maybe a button.
struct EmptyNote: View {
    let symbol: String
    let title: String
    var words = ""
    var button: (title: String, action: () -> Void)?

    var body: some View {
        HStack(spacing: 24) {
            Image(systemName: symbol).font(.system(size: 76, weight: .regular)).foregroundStyle(Paper.ink)
                .frame(width: 210).frame(maxHeight: .infinity)
                .modifier(CardBox())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(size: 28, weight: .bold)).minimumScaleFactor(0.8)
                if !words.isEmpty { Text(words).font(.system(size: 15.5)).foregroundStyle(Paper.soft).lineSpacing(2) }
                if let button {
                    Spacer(minLength: 0)
                    Button(action: button.action) {
                        Text(button.title).font(.system(size: 16, weight: .bold)).foregroundStyle(NotchPalette.well)
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .background(Paper.pen, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlayerPressStyle())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .foregroundStyle(Paper.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor enum HomeGreeting {
    /// "Morning, Balaji."
    static var words: String {
        let name = AppSettings.callsYou().map { ", \($0)" } ?? ""
        return switch Greeting.Period(hour: Calendar.current.component(.hour, from: .now)) {
        case .morning: "Morning\(name)."
        case .afternoon: "Afternoon\(name)."
        case .evening: "Evening\(name)."
        case .lateNight: "Still up\(name)?"
        }
    }
}

struct DotGrid: View {
    var color = Paper.ink.opacity(0.1)
    var body: some View {
        Canvas { context, size in
            for x in stride(from: 10.0, to: size.width, by: 20) {
                for y in stride(from: 10.0, to: size.height, by: 20) {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)), with: .color(color))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The lined cream page: behind Toolbox's notes, and Inventory's boxes and note (user's ask, 2026-12-25).
struct LinedPage: View {
    /// Inventory's, softer than the page behind Toolbox's notes.
    static let shelf = Color(hex: 0xF8EDC4)
    static let pitch: CGFloat = 22
    static let sheet = Color(hex: 0xFFF6D6), rule = Color(hex: 0xEBDDA8), ink = Color(hex: 0x2F2A1B), heading = Color(hex: 0x7A5A12)
    /// Where the first line is; nil for a bare page (the note rules itself, so its lines scroll with its words).
    var top: CGFloat? = 32
    var sheet = Self.sheet
    var tiled = false

    var body: some View {
        ZStack {
            sheet
            PaperGrain(pale: true, tiled: tiled)
            if let top {
                Canvas { context, size in
                    for y in stride(from: top, to: size.height, by: Self.pitch) {
                        context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(Self.rule))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// "✦ FILES", as the page's own headings.
    static func heading(_ text: String) -> some View {
        Text("✦ " + text.uppercased()).font(.system(size: 12, weight: .bold)).tracking(1).foregroundStyle(heading)
            .lineLimit(1).accessibilityLabel(text)
    }
}

/// The agents' paper: dark charcoal ruled like graph paper (user's ask, 2026-12-25). What's on it wears the dark set.
struct GraphSheet: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x1C1D20)))
            for (step, strength) in [(12.0, 0.05), (60.0, 0.06)] {  // each fifth line a little stronger
                var lines = Path()
                for x in stride(from: step, to: size.width, by: step) { lines.addRect(CGRect(x: x, y: 0, width: 0.5, height: size.height)) }
                for y in stride(from: step, to: size.height, by: step) { lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5)) }
                context.fill(lines, with: .color(.white.opacity(strength)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A charcoal cutting mat, its rulings in a task's colour: what background jobs and walkthroughs
/// are on (user's ask, 2026-12-25).
struct CuttingMat: View {
    let tone: Color
    /// The ruler round its edge and the angle lines: not on something small.
    var ruled = true

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x141518)))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(tone.opacity(0.05)))
            for (step, strength) in [(12.0, 0.07), (60.0, 0.15)] {
                var lines = Path()
                for x in stride(from: step, to: size.width, by: step) { lines.addRect(CGRect(x: x, y: 0, width: 0.5, height: size.height)) }
                for y in stride(from: step, to: size.height, by: step) { lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5)) }
                context.fill(lines, with: .color(tone.opacity(strength)))
            }
            guard ruled else { return }
            var angles = Path(), ticks = Path()
            for run in [1, 0.577] {  // 45° and 60°, from the bottom right corner
                angles.move(to: CGPoint(x: size.width, y: size.height))
                angles.addLine(to: CGPoint(x: size.width - size.height * run, y: 0))
            }
            context.stroke(angles, with: .color(tone.opacity(0.16)), style: StrokeStyle(lineWidth: 0.7, dash: [5, 4]))
            for (index, x) in stride(from: 12.0, to: size.width, by: 12).enumerated() {
                let long = index % 5 == 4 ? 7.0 : 3.5
                ticks.addRect(CGRect(x: x, y: size.height - long, width: 0.8, height: long))
            }
            for (index, y) in stride(from: 12.0, to: size.height, by: 12).enumerated() {
                ticks.addRect(CGRect(x: 0, y: y, width: index % 5 == 4 ? 7 : 3.5, height: 0.8))
            }
            context.fill(ticks, with: .color(tone.opacity(0.6)))
        }
        .overlay { MatGrain() }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Setup's pen drawings, on a 78 × 62 sheet.
struct Doodle: View {
    enum Drawing { case calendar, box, search, music, camera, window, envelope, list, triangle }
    let drawing: Drawing

    var body: some View {
        Canvas { context, _ in
            let pen = StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
            func draw(_ path: Path, fill: Color?) {
                if let fill { context.fill(path, with: .color(fill)) }
                context.stroke(path, with: .color(Paper.pen), style: pen)
            }
            func line(_ points: [(Double, Double)], closed: Bool = false, fill: Color? = nil) {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                if closed { path.closeSubpath() }
                draw(path, fill: fill)
            }
            func round(_ x: Double, _ y: Double, _ w: Double, _ h: Double, fill: Color? = nil) {
                draw(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), fill: fill)
            }
            let pink = Color(hex: 0xF7C9CF)
            switch drawing {
            case .calendar:  // a calendar page and the sun
                line([(10, 16), (57, 14), (58, 57), (11, 58)], closed: true, fill: Paper.wash)
                line([(10, 27), (57, 25)])
                line([(22, 10), (22, 19)]); line([(45, 9), (45, 18)])
                for (x, y) in [(20, 36), (32, 35), (44, 35), (20, 47), (32, 47)] { line([(Double(x), Double(y)), (Double(x) + 3, Double(y))]) }
                round(60, 4, 14, 14, fill: pink)
            case .box:  // an open box with a sheet in it
                line([(26, 28), (25, 6), (50, 4), (53, 28)], closed: true, fill: .white)
                line([(31, 13), (45, 12)]); line([(31, 19), (46, 18)])
                line([(8, 28), (70, 27), (64, 57), (14, 58)], closed: true, fill: Paper.wash)
                line([(31, 39), (47, 38)])
            case .search:  // a magnifying glass and a spark
                round(12, 8, 36, 36, fill: Paper.wash)
                line([(44, 39), (63, 57)]); line([(46, 37), (65, 55)])
                line([(22, 22), (28, 16)])
                line([(65, 8), (65, 20)]); line([(59, 14), (71, 14)])
            case .music:  // a record and a note
                round(6, 14, 44, 44, fill: Paper.wash)
                round(22, 30, 12, 12, fill: pink)
                line([(58, 44), (58, 10), (73, 6), (73, 38)])
                round(50, 40, 9, 8, fill: Paper.pen); round(65, 34, 9, 8, fill: Paper.pen)
            case .camera:  // a camera
                line([(8, 20), (24, 19), (29, 10), (48, 10), (53, 19), (70, 18), (71, 54), (9, 56)], closed: true, fill: Paper.wash)
                round(27, 24, 25, 25, fill: .white); round(35, 32, 9, 9, fill: pink)
                line([(60, 26), (64, 26)])
            case .window:  // a window with an eye on it
                line([(6, 8), (72, 6), (73, 54), (7, 56)], closed: true, fill: Paper.wash)
                line([(6, 18), (72, 16)])
                var eye = Path()
                eye.move(to: CGPoint(x: 20, y: 36))
                eye.addQuadCurve(to: CGPoint(x: 60, y: 35), control: CGPoint(x: 40, y: 16))
                eye.addQuadCurve(to: CGPoint(x: 20, y: 36), control: CGPoint(x: 40, y: 56))
                draw(eye, fill: .white)
                round(34, 30, 12, 12, fill: pink)
            case .envelope:  // an envelope
                line([(8, 16), (70, 14), (71, 53), (9, 55)], closed: true, fill: Paper.wash)
                line([(8, 16), (40, 39), (70, 14)])
                round(61, 5, 14, 14, fill: pink)
            case .triangle:  // Deckhand's own
                line([(20, 8), (62, 32), (20, 56)], closed: true, fill: Paper.wash)
            case .list:  // a list being ticked off
                line([(14, 6), (62, 5), (63, 57), (15, 58)], closed: true, fill: Paper.wash)
                for y in [18.0, 32, 46] { line([(34, y), (54, y - 1)]) }
                line([(21, 18), (24, 21), (29, 13)]); line([(21, 32), (24, 35), (29, 27)])
            }
        }
        .frame(width: 78, height: 62)
        .accessibilityHidden(true)
    }
}

/// Behind setup: dark grey dotted paper, black at the top
/// (user's ask, 2026-12-25).
struct NightDots: View {
    var body: some View {
        ZStack {
            Color(hex: 0x3E3F45)
            DotGrid(color: .white.opacity(0.3))
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.06), .init(color: .clear, location: 0.85)],
                           startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

