import ClickBaitCore
import SwiftUI

/// Deckhand's look, from the user's own mockups (`DeckLayout`): flat pastel colour, black ink, outlines.
/// Each colour has a light and a dark side, by colour scheme; the app is dark.
enum Paper {
    static let sheet = Color(light: 0xF5F6F8, dark: 0x232428)
    static let stripColor = Color(light: 0xE3E5E9, dark: 0x2D2E33)
    static let ink = Color(light: 0x17181B, dark: 0xF1F2F4)
    static let soft = Color(light: 0x33353B, dark: 0xD3D6DD)
    static let pen = Color(light: 0x17181B, dark: 0xF1F2F4)
    /// The pen on black.
    static let chalk = Color(hex: 0x9DB4FF)
    static let wash = Color(hex: 0xFFEFC4)
    static let green = Color(light: 0x23803D, dark: 0x4CC26B)
    static let corner: CGFloat = 14
    /// Which set the cards wear.
    static let notes = NSAppearance.Name.darkAqua
    /// A sheet's strip along its top.
    static let strip: CGFloat = 34
    static func hand(_ size: CGFloat) -> Font { .custom("BradleyHandITCTT-Bold", size: size) }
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
            VStack(alignment: .leading, spacing: 10) {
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
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .foregroundStyle(Paper.ink)
        .padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 8))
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
    static let pitch: CGFloat = 22
    static let sheet = Color(hex: 0xFFF6D6), rule = Color(hex: 0xEBDDA8), ink = Color(hex: 0x2F2A1B), heading = Color(hex: 0x7A5A12)
    /// Where the first line is; nil for a bare page (the note rules itself, so its lines scroll with its words).
    var top: CGFloat? = 32

    var body: some View {
        ZStack {
            Self.sheet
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

