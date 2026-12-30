import ClickBaitCore
import SwiftUI

/// The stopwatch: a box of three glowing tubes, drawn from the user's own picture, wired to a chronograph and a screen. The chronograph's
/// black hands and left dial tell the Mac's time; its coral hand and other dials, and the screen, are the stopwatch. It turns a little to the pointer.
struct FluxStopwatch: View {
    let clock: NotchTimerClock
    @State private var turn = 15.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: clock.running ? 1.0 / 60 : 1)) { context in
            let seconds = clock.shown(at: context.date)
            ZStack(alignment: .topLeading) {
                MachineBody(fill: Color(hex: 0xF8EBD0))
                FluxDrawing(turn: turn, lit: clock.running ? 1 : 0, seconds: seconds, now: context.date, calm: reduceMotion)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: clock.running)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: turn)
                    .accessibilityHidden(true)
                Text(NotchTimer.preciseReadout(seconds))
                    .font(.system(size: 26, weight: .semibold, design: .monospaced)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 10)
                    .frame(width: 160, height: 56)
                    .background(Color(hex: 0x17181B), in: RoundedRectangle(cornerRadius: 8))
                    .offset(x: 424, y: 18)
                    .accessibilityLabel("Stopwatch, \(NotchTimer.readout(seconds.rounded(.down)))")
                button("Crown, start or pause", FluxDrawing.crown, 34) { clock.press() }
                button("Side button, reset", FluxDrawing.side, 26) { clock.pressReset() }
                ClockKeys(clock: clock, main: CGRect(x: 424, y: 102, width: 160, height: 54), reset: CGRect(x: 424, y: 174, width: 160, height: 37))
            }
        }
        .onContinuousHover { phase in
            guard !reduceMotion, case .active(let at) = phase, at.x < 410 else { turn = 15; return }
            turn = 6 + at.x / 410 * 20
        }
    }

    /// The chronograph's own buttons, pressed where they're drawn.
    private func button(_ name: String, _ place: (angle: Double, out: Double), _ size: CGFloat, act: @escaping () -> Void) -> some View {
        let at = FluxDrawing.spot(place, turn: turn)
        return DownButton(name: name, act: act) { down in Circle().fill(Paper.ink.opacity(down ? 0.25 : 0.001)).frame(width: size, height: size) }
            .offset(x: at.x - size / 2, y: at.y - size / 2)
    }
}

/// Both solids, x across, y towards you and z up (see `Isometric`).
struct FluxDrawing: View, Animatable {
    var turn: Double
    /// The tubes: 0 dark, 1 glowing.
    var lit: Double
    let seconds: TimeInterval
    let now: Date
    let calm: Bool
    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(turn, lit) }
        set { (turn, lit) = (newValue.first, newValue.second) }
    }

    private static let tilt = 0.34, wide = 148.0, deep = 50.0, high = 172.0, radius = 78.0, thick = 20.0
    /// Round the chronograph from its top, and how far out from its middle.
    static let crown = (angle: 0.0, out: radius + 17), side = (angle: 40.0, out: radius + 10)

    private static func chronograph(_ turn: Double) -> Isometric { Isometric(turn: turn, tilt: tilt, origin: CGPoint(x: 302, y: 133)) }
    static func spot(_ place: (angle: Double, out: Double), turn: Double) -> CGPoint {
        let angle = place.angle * .pi / 180
        return chronograph(turn).point(sin(angle) * place.out, thick / 2, cos(angle) * place.out)
    }

    var body: some View {
        Canvas { context, _ in
            let c = cos(turn * .pi / 180), s = sin(turn * .pi / 180), wide = Self.wide, deep = Self.deep
            let box = Isometric(turn: turn, tilt: Self.tilt, origin: CGPoint(x: 101 - (wide * c + deep * s) / 2 + deep * s, y: 212 - (wide * s + deep * c) * Self.tilt))
            for (from, to) in [(box.point(wide, deep / 2, 84), CGPoint(x: 240, y: 106)), (box.point(wide, deep / 2, 34), CGPoint(x: 244, y: 168)),
                               (CGPoint(x: 366, y: 124), CGPoint(x: 430, y: 44))] {
                cable(context, from, to)
            }
            draw(box, context)
            draw(Self.chronograph(turn), chronograph: context)
        }
        .allowsHitTesting(false)
    }

    private func cable(_ context: GraphicsContext, _ from: CGPoint, _ to: CGPoint) {
        let bend = (to.x - from.x) * 0.55
        let path = Path { $0.move(to: from); $0.addCurve(to: to, control1: CGPoint(x: from.x + bend, y: from.y), control2: CGPoint(x: to.x - bend, y: to.y)) }
        for (colour, width) in [(Paper.ink, 7.6), (Color(hex: 0xF5DC7D), 5)] { context.stroke(path, with: .color(colour), style: .init(lineWidth: width, lineCap: .round)) }
    }

    /// A shape standing up, facing you.
    private static func disc(_ x: Double, _ z: Double, _ radius: Double) -> [CGPoint] {
        let steps = radius > 40 ? 90 : 28
        return (0..<steps).map { let a = Double($0) * 2 * .pi / Double(steps); return CGPoint(x: x + radius * cos(a), y: z + radius * sin(a)) }
    }
    private static func frame(_ x: ClosedRange<Double>, _ z: ClosedRange<Double>, _ corner: Double) -> [CGPoint] {
        Isometric.ring(x: x, y: z, corner: corner).map { CGPoint(x: $0.x, y: $0.y) }
    }
    private static func at(_ view: Isometric, _ shape: [CGPoint], _ y: Double) -> [CGPoint] { shape.map { view.point($0.x, y, $0.y) } }

    /// That shape made thick, from `back` to `front`.
    private static func solid(_ context: GraphicsContext, _ view: Isometric, _ shape: [CGPoint], _ back: Double, _ front: Double, _ fill: Color, _ width: CGFloat = 1.3, _ strength: Double = 1) {
        context.line(Isometric.hull(at(view, shape, back) + at(view, shape, front)), fill, width, strength)
        context.line(at(view, shape, front), fill, width * 0.75, 0.55)
    }

    // MARK: The box

    private func draw(_ view: Isometric, _ context: GraphicsContext) {
        let wide = Self.wide, deep = Self.deep, high = Self.high, p = view.point
        context.line([p(wide, deep, 0), p(wide, 0, 0), p(wide, 0, high), p(wide, deep, high)], Color(hex: 0x8F8A99))
        context.line([p(0, deep, high), p(wide, deep, high), p(wide, 0, high), p(0, 0, high)], Color(hex: 0xD6D2DD))
        context.line([p(0, deep, 0), p(wide, deep, 0), p(wide, deep, high), p(0, deep, high)], Color(hex: 0xB7B2C0))
        for z in [128.0, 120, 112, 104] { context.rod([p(wide, deep - 12, z), p(wide, 12, z)], Paper.ink, 2) }
        Self.solid(context, view, Self.frame(11...wide - 11, 5...151, 36), deep, deep + 6, Color(hex: 0x3A3A41))
        let window = Self.at(view, Self.frame(18...wide - 18, 12...144, 30), deep + 6), back = 36.0
        context.line(window, Color(hex: 0x2A2829).mix(with: Color(hex: 0x4D4038), by: lit))
        var inside = context
        inside.clip(to: Path { $0.addLines(window); $0.closeSubpath() })
        inside.line(Self.at(view, Self.frame(18...wide - 18, 12...144, 30), back), Color(hex: 0x4A4648).mix(with: Color(hex: 0xA58A72), by: lit), 0.9, 0.7)
        tubes(inside, view, back: back)
        context.stroke(Path { $0.addLines(window); $0.closeSubpath() }, with: .color(Paper.ink), lineWidth: 1.2)

        let front = deep + 0.5
        context.line([p(26, front, 167), p(wide - 26, front, 167), p(wide - 26, front, 155), p(26, front, 155)], Color(hex: 0xA92F27), 1)
        var label = context
        label.concatenate(view.upright(wide / 2, front, 161))
        label.words(Text("do not open while on").font(.system(size: 8.6, weight: .bold)).foregroundStyle(.white), 0, 3.1)
    }

    private func tubes(_ context: GraphicsContext, _ view: Isometric, back: Double) {
        let middle = CGPoint(x: 73, y: 76), ends = [CGPoint(x: 38, y: 121), CGPoint(x: 108, y: 121), CGPoint(x: 73, y: 31)], y = back + 9, time = now.timeIntervalSinceReferenceDate
        if lit > 0.02 {
            var glow = context
            glow.opacity = lit * (calm ? 0.8 : 0.72 + 0.2 * sin(time / 0.13))
            let centre = view.point(middle.x, back + 1, middle.y)
            glow.fill(Path(ellipseIn: CGRect(x: centre.x - 66, y: centre.y - 66, width: 132, height: 132)), with: .radialGradient(
                Gradient(stops: [.init(color: Color(hex: 0xFFF3CF), location: 0), .init(color: Color(hex: 0xFFD992).opacity(0.6), location: 0.45), .init(color: Color(hex: 0xFFD992).opacity(0), location: 1)]),
                center: centre, startRadius: 0, endRadius: 66))
        }
        for (index, end) in ends.enumerated() {
            Self.solid(context, view, Self.disc(end.x, end.y, 17), back, back + 4, Color(hex: 0xC08A45), 1.1)
            let (x, z) = index == 2 ? (end.x + 36, end.y - 2) : (end.x + (index == 1 ? 5 : -5), end.y - 34)
            let wire = [view.point(end.x, y, end.y), view.point(x, y, z), view.point(x, back, z)]
            context.rod(wire, Paper.ink, 6)
            context.rod(wire, Color(hex: 0xF7C52D), 3.6)
        }
        for end in ends {
            let long = hypot(middle.x - end.x, middle.y - end.y), dx = (middle.x - end.x) / long, dz = (middle.y - end.y) / long
            func along(_ d: Double) -> CGPoint { view.point(end.x + dx * d, y, end.y + dz * d) }
            func part(_ from: Double, _ to: Double, _ width: CGFloat, _ colour: Color, cap: CGLineCap = .round) { context.rod([along(from), along(to)], colour, width, cap: cap) }
            part(long - 12, long - 4, 9.4, Paper.ink, cap: .butt)
            part(long - 11, long - 5, 7, Color(hex: 0xD9D4DE), cap: .butt)
            if lit > 0.02 {
                part(8, long - 15, 25, Color(hex: 0xFFCF87).opacity(lit * 0.28))
                part(8, long - 15, 18, Color(hex: 0xFFE9B8).opacity(lit * 0.45))
            }
            part(6, long - 15, 12.6, Paper.ink)
            part(6, long - 15, 10, Color(hex: 0x8D8A92).mix(with: Color(hex: 0xFFF6DC), by: lit))
            if lit > 0.02 {
                // Light runs down each tube to the middle.
                for bead in 0..<7 {
                    let f = Double(bead) / 6, spot = along(8 + f * (long - 24)), wave = (f * 7 - time / 0.075).truncatingRemainder(dividingBy: 7)
                    let bright = calm ? 0.7 : max(0, 1 - abs((wave < 0 ? wave + 7 : wave) - 3.5) / 2.2), r = 3.4 + bright * 3
                    context.fill(Path(ellipseIn: CGRect(x: spot.x - r, y: spot.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(lit * (0.55 + 0.45 * bright))))
                }
            }
            Self.solid(context, view, Self.disc(end.x, end.y, 8), y - 4, y + 6, Color(hex: 0xE5442F), 1.2)
        }
    }

    // MARK: The chronograph

    private func draw(_ view: Isometric, chronograph context: GraphicsContext) {
        let r = Self.radius, d = Self.thick, steel = Color(hex: 0xD6D2DD), cream = Color(hex: 0xFFFBF7), coral = Color(hex: 0xEA6F5A)
        let foot = [(-30.0, -2.0), (30, -2), (30, d + 4), (-30, d + 4)], top = foot.map { view.point($0.0, $0.1, -72) }
        context.line(Isometric.hull(foot.map { view.point($0.0, $0.1, -86) } + top), Color(hex: 0x8F8A99))
        context.line(top, Color(hex: 0xB7B2C0), 0.9, 0.6)
        /// A round rod standing out of the case.
        func stem(_ degrees: Double, _ from: Double, _ to: Double, _ radius: Double, _ fill: Color) {
            let a = degrees * .pi / 180
            func ring(_ out: Double) -> [CGPoint] {
                (0..<20).map { let e = Double($0) * .pi / 10, u = radius * cos(e); return view.point(sin(a) * out + cos(a) * u, d / 2 + radius * sin(e), cos(a) * out - sin(a) * u) }
            }
            context.line(Isometric.hull(ring(from) + ring(to)), fill)
            context.line(ring(to), .white.opacity(0.25), 0.9, 0.5)
        }
        stem(0, r - 4, r + 10, 5, steel); stem(0, r + 9, r + 24, 12, coral)
        for angle in [Self.side.angle, -Self.side.angle] { stem(angle, r - 4, r + 7, 4, steel); stem(angle, r + 5, r + 14, 7, cream) }

        let rim = Self.disc(0, 0, r), glass = Self.at(view, Self.disc(0, 0, r - 8), d)
        context.line(Isometric.hull(Self.at(view, rim, 0) + Self.at(view, rim, d)), Color(hex: 0xA9B4BE))
        context.line(Isometric.hull(Self.at(view, rim, d - 4) + Self.at(view, rim, d)), Color(hex: 0xDFE6EB), 0.9, 0.6)
        context.line(Self.at(view, rim, d), Color(hex: 0xE9EFF3))
        context.line(glass, Color(hex: 0x8F9AA5), 1.1)
        var dial = context
        dial.clip(to: Path { $0.addLines(glass); $0.closeSubpath() })
        dial.line(Self.at(view, Self.disc(0, 0, r - 9.5), d - 5), cream, 0.9, 0.7)
        dial.concatenate(view.upright(0, d - 5, 0))

        let time = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: now)
        let second = Double(time.second ?? 0) + (calm ? 0 : Double(time.nanosecond ?? 0) / 1e9), minute = Double(time.minute ?? 0) + second / 60, hour = Double((time.hour ?? 0) % 12) + minute / 60
        let edge = r - 11
        func hand(_ context: GraphicsContext, _ turns: Double, _ from: Double, _ to: Double, _ width: CGFloat, _ colour: Color, at: CGPoint = .zero) {
            let a = turns * 2 * .pi
            context.rod([from, to].map { CGPoint(x: at.x + sin(a) * $0, y: at.y - cos(a) * $0) }, colour, width)
        }
        for tick in 0..<60 { hand(dial, Double(tick) / 60, edge - (tick % 5 == 0 ? 9 : 5), edge, tick % 5 == 0 ? 2 : 1, Paper.ink) }
        dial.words(Text("12").font(.system(size: 15, weight: .bold)).foregroundStyle(Paper.ink), 0, -(edge - 23))
        for (place, marks, turns) in [(CGPoint(x: -26, y: 0), 4, second / 60), (CGPoint(x: 26, y: 0), 6, seconds / 1800), (CGPoint(x: 0, y: 26), 4, seconds / 43_200)] {
            let small = Path(ellipseIn: CGRect(x: place.x - 13.5, y: place.y - 13.5, width: 27, height: 27))
            dial.fill(small, with: .color(Color(hex: 0xF3ECE6)))
            dial.stroke(small, with: .color(Paper.ink.opacity(0.55)), lineWidth: 1.3)
            for mark in 0..<marks { hand(dial, Double(mark) / Double(marks), 9.1, 12.5, 1, Paper.ink, at: place) }
            hand(dial, turns, -3, 9.5, 1.8, Paper.ink, at: place)
        }
        let sweep = seconds.truncatingRemainder(dividingBy: 60) / 60
        var shadow = dial
        shadow.translateBy(x: -2, y: 3)
        hand(shadow, sweep, -17, 56, 2, Paper.ink.opacity(0.16))

        var hands = context
        hands.concatenate(view.upright(0, d - 2, 0))
        for (turns, long, width) in [(hour / 12, 33.0, 6.0), (minute / 60, 51, 5)] {
            hand(hands, turns, -9, long, width, Paper.ink)
            hand(hands, turns, 13, long - 3, width - 3.2, cream)
        }
        hands = context
        hands.concatenate(view.upright(0, d + 1, 0))
        hand(hands, sweep, -17, 56, 2, coral)
        for (size, colour) in [(5.0, Paper.ink), (1.8, coral)] { hands.fill(Path(ellipseIn: CGRect(x: -size, y: -size, width: size * 2, height: size * 2)), with: .color(colour)) }
        context.stroke(Path { $0.addLines(glass); $0.closeSubpath() }, with: .color(Paper.ink), lineWidth: 1.2)
    }
}
