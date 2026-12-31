import ClickBaitCore
import SwiftUI

/// The stopwatch (user's pick from two working drawings, 2026-12-31): a flux box, drawn from the user's own photo, wired to three
/// time circuits — the split you're in, the total, and a finished split — with every split listed beside them. Nothing turns.
struct FluxStopwatch: View {
    let clock: NotchTimerClock
    /// The split on the amber circuit; the last one until another is clicked.
    @State private var picked: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let splits = clock.splits, index = picked.flatMap { splits.indices.contains($0) ? $0 : nil } ?? splits.count - 1
        ZStack(alignment: .topLeading) {
            MachineBody(fill: Color(hex: 0xF8EBD0))
            CircuitPanels(last: index == splits.count - 1 ? "last split" : "earlier split").accessibilityHidden(true)
            TimelineView(.animation(minimumInterval: clock.running ? 1.0 / 60 : 1)) { context in
                let total = clock.shown(at: context.date), current = total - splits.reduce(0, +)
                FluxLights(lit: clock.running ? 1 : 0, flare: splits.isEmpty || !clock.running || reduceMotion ? 0 : max(0, 1 - current / 0.45),
                           beat: reduceMotion ? nil : context.date.timeIntervalSinceReferenceDate,
                           rows: [NotchTimer.circuit(split: splits.count + 1, current), NotchTimer.circuit(split: splits.count, total),
                                  splits.isEmpty ? nil : NotchTimer.circuit(split: index + 1, splits[index])])
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: clock.running)
                    .accessibilityElement()
                    .accessibilityLabel("Stopwatch, \(NotchTimer.readout(total.rounded(.down))), split \(splits.count + 1), \(NotchTimer.readout(current.rounded(.down)))")
            }
            ClockKeys(clock: clock, main: CGRect(x: 198, y: 193, width: 130, height: 29), reset: CGRect(x: 412, y: 193, width: 58, height: 29),
                      split: CGRect(x: 336, y: 193, width: 68, height: 29))
            log(splits, index)
        }
        .onChange(of: splits.count) { picked = nil }
    }

    private func log(_ splits: [TimeInterval], _ shown: Int) -> some View {
        VStack(spacing: 0) {
            Text("splits").font(.system(size: 13, weight: .bold)).frame(height: 24)
            DottedLine().padding(.horizontal, 8)
            if splits.isEmpty {
                Text("none yet").font(.system(size: 12)).padding(.top, 10)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(splits.indices.reversed(), id: \.self) { index in
                            Button { picked = index } label: {
                                HStack(spacing: 4) {
                                    Text("\(index + 1)")
                                    Spacer(minLength: 0)
                                    Text(NotchTimer.preciseReadout(splits[index]))
                                }
                                .font(.system(size: 12, weight: .semibold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.7)
                                .padding(.horizontal, 8).frame(height: 26)
                                .background(index == shown ? Color(hex: 0xFFE39A) : .clear)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Split \(index + 1), \(NotchTimer.preciseReadout(splits[index]))")
                            .accessibilityAddTraits(index == shown ? .isSelected : [])
                        }
                    }
                }
                .scrollIndicators(.never)
                .padding(.top, 3)
            }
        }
        .frame(width: 104, height: 213, alignment: .top)
        .background(Color(hex: 0xFFFBF7))
        .clipShape(.rect(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).stroke(Paper.ink, lineWidth: 1.1) }
        .offset(x: 482, y: 10)
    }
}

/// Where a circuit's windows and digits stand.
private enum Circuit {
    struct Window { let name: String, frame: CGRect, digits: [CGRect] }
    static let colours: [(lit: Color, dark: Color)] = [(Color(hex: 0xFF4A2A), Color(hex: 0x230907)), (Color(hex: 0x3DF53A), Color(hex: 0x071C08)), (Color(hex: 0xFFC21F), Color(hex: 0x221703))]
    static func panel(_ row: Int) -> CGRect { CGRect(x: 198, y: 14 + CGFloat(row) * 57, width: 270, height: 52) }
    static let windows: [[Window]] = (0..<3).map { row in
        let panel = panel(row), step: CGFloat = 17.45
        var x = panel.minX + 10
        return [("split", 2), ("hour", 2), ("min", 2), ("sec", 2), ("1/1000", 3)].map { name, count in
            let frame = CGRect(x: x, y: panel.minY + 14, width: CGFloat(count) * step + 6, height: 28)
            x = frame.maxX + 7
            return Window(name: name, frame: frame, digits: (0..<count).map { CGRect(x: frame.minX + 2.5 + CGFloat($0) * step, y: frame.minY + 2.5, width: 15.2, height: 23) })
        }
    }

    /// The seven strokes of a digit, leaning a little.
    static func strokes(_ frame: CGRect) -> [Character: Path] {
        let w = frame.width, h = frame.height, t = w * 0.17, m = h / 2, g = 0.35
        let shapes: [Character: [(CGFloat, CGFloat)]] = [
            "a": [(t / 2, 0), (w - t / 2, 0), (w - t * 1.3, t), (t * 1.3, t)], "d": [(t * 1.3, h - t), (w - t * 1.3, h - t), (w - t / 2, h), (t / 2, h)],
            "g": [(t * 0.6, m), (t * 1.2, m - t / 2), (w - t * 1.2, m - t / 2), (w - t * 0.6, m), (w - t * 1.2, m + t / 2), (t * 1.2, m + t / 2)],
            "f": [(0, t * 0.6), (t, t * 1.4), (t, m - t * 0.7), (0, m - g)], "b": [(w, t * 0.6), (w - t, t * 1.4), (w - t, m - t * 0.7), (w, m - g)],
            "e": [(0, m + g), (t, m + t * 0.7), (t, h - t * 1.4), (0, h - t * 0.6)], "c": [(w, m + g), (w - t, m + t * 0.7), (w - t, h - t * 1.4), (w, h - t * 0.6)]]
        return shapes.mapValues { points in
            Path { $0.addLines(points.map { CGPoint(x: frame.minX + $0.0 + (h / 2 - $0.1) * 0.105, y: frame.minY + $0.1) }); $0.closeSubpath() }
        }
    }
    static let digits = windows.map { $0.flatMap(\.digits).map(strokes) }
    static let lit: [Character: String] = ["0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc", "5": "afgcd", "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abcdfg"]
}

private extension GraphicsContext {
    func box(_ frame: CGRect, _ corner: CGFloat, _ fill: Shading, _ width: CGFloat = 1.2) {
        let path = Path(roundedRect: frame, cornerRadius: corner)
        self.fill(path, with: fill)
        if width > 0 { stroke(path, with: .color(Paper.ink), lineWidth: width) }
    }
    func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ fill: Shading, _ width: CGFloat = 0) {
        let path = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        self.fill(path, with: fill)
        if width > 0 { stroke(path, with: .color(Paper.ink), lineWidth: width) }
    }
    func screw(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat = 2.6) {
        dot(x, y, radius, .color(Color(hex: 0xD9D6DD)), 0.8)
        rod([CGPoint(x: x - radius * 0.6, y: y - radius * 0.4), CGPoint(x: x + radius * 0.6, y: y + radius * 0.4)], Paper.ink, 0.8)
    }
    /// Red label tape, its letters pressed in.
    func tape(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ words: String) {
        box(CGRect(x: x, y: y, width: width, height: 12), 1, .color(Color(hex: 0xB3261E)), 0.9)
        rod([CGPoint(x: x + 1, y: y + 1.6), CGPoint(x: x + width - 1, y: y + 1.6)], .white.opacity(0.3), 1)
        self.words(Text(words).font(.system(size: 8.6, weight: .bold)).tracking(0.5).foregroundStyle(.white), x + width / 2, y + 9.1)
    }
}

private func down(_ from: Int, _ to: Int, _ start: CGPoint, _ end: CGPoint) -> GraphicsContext.Shading {
    .linearGradient(Gradient(colors: [Color(hex: UInt32(from)), Color(hex: UInt32(to))]), startPoint: start, endPoint: end)
}

/// What never moves: the box, the cables and the circuits' steel. Drawn once, not on every frame.
private struct CircuitPanels: View {
    let last: String

    var body: some View {
        Canvas { context, _ in
            for (from, to) in [(56.0, 44.0), (96, 98)] {
                let path = Path { $0.move(to: CGPoint(x: 176, y: from)); $0.addCurve(to: CGPoint(x: 202, y: to), control1: CGPoint(x: 187, y: from), control2: CGPoint(x: 181, y: to)) }
                for (colour, width) in [(Paper.ink, 8.0), (Color(hex: 0xF3BD2B), 5.4)] { context.stroke(path, with: .color(colour), lineWidth: width) }
            }
            box(context)
            for row in 0..<3 { panel(context, row) }
        }
        .allowsHitTesting(false)
    }

    private func box(_ outer: GraphicsContext) {
        var context = outer
        context.translateBy(x: 12, y: 10)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        context.line([p(0, 13), p(11, 2), p(167, 2), p(156, 13)], Color(hex: 0xDEDBE4), 1.2)
        context.line([p(156, 12), p(167, 2), p(167, 200), p(156, 210)], Color(hex: 0x86818F), 1.2)
        for index in 0..<5 { context.rod([p(159, 70 + CGFloat(index) * 8), p(164.5, 65 + CGFloat(index) * 8)], Paper.ink, 1.6) }
        context.box(CGRect(x: 0, y: 12, width: 156, height: 198), 5, down(0xC9C6CF, 0xA5A1AD, p(0, 12), p(156, 210)), 1.3)
        context.tape(22, 14.5, 112, "do not open while on")
        for (x, y) in [(8.0, 20.0), (148, 20), (8, 202), (148, 202)] { context.screw(x, y) }
        context.box(CGRect(x: 9, y: 28, width: 138, height: 170), 28, .color(Color(hex: 0x303136)), 1.3)
        context.stroke(Path(roundedRect: CGRect(x: 12, y: 30.5, width: 132, height: 164), cornerRadius: 25), with: .color(Color(hex: 0x65676E)), lineWidth: 1.4)
    }

    private func panel(_ context: GraphicsContext, _ row: Int) {
        let frame = Circuit.panel(row), (x, y, w, h) = (frame.minX, frame.minY, frame.width, frame.height), colour = Circuit.colours[row]
        func p(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: x + dx, y: y + dy) }
        context.line([p(0, 0), p(5, -4), p(w + 5, -4), p(w, 0)], Color(hex: 0xD3D1D6), 0.9)
        context.line([p(w, 0), p(w + 5, -4), p(w + 5, h - 4), p(w, h)], Color(hex: 0x77747E), 0.9)
        context.box(frame, 2, .color(Color(hex: 0x98969D)), 1.1)
        for index in 0..<46 {  // cast steel
            let across = CGFloat(index * 73 % 101) / 101, along = CGFloat(index * 37 % 89) / 89, wide = CGFloat(4 + index % 4 * 2)
            context.fill(Path(ellipseIn: CGRect(x: x + 3 + across * (w - wide - 6), y: y + 2 + along * (h - 6), width: wide, height: 2.4)), with: .color((index % 2 == 0 ? Color.black : .white).opacity(0.09)))
        }
        for (dx, dy) in [(4.0, 4.0), (w - 4, 4), (4, h - 4), (w - 4, h - 4)] { context.dot(x + dx, y + dy, 1.5, .color(Color(hex: 0xD9D6DD)), 0.6) }
        for window in Circuit.windows[row] {
            let middle = window.frame.midX, wide = CGFloat(window.name.count) * 4.9 + 9
            context.box(CGRect(x: middle - wide / 2, y: y + 2.2, width: wide, height: 10.4), 1, .color(Color(hex: 0xA92A22)), 0.6)
            context.words(Text(window.name).font(.system(size: 8.6, weight: .bold)).foregroundStyle(.white), middle, y + 10.2)
            context.box(window.frame, 1.5, .color(colour.dark), 1)
            let after = window.frame.maxX + 3.5
            if window.name == "hour" || window.name == "min" { for part in [0.32, 0.68] { context.dot(after, window.frame.minY + 28 * part, 1.9, .color(colour.lit)) } }
            if window.name == "sec" { context.dot(after, window.frame.maxY - 3, 1.9, .color(colour.lit)) }
        }
        for digit in Circuit.digits[row] { for stroke in digit.values { context.fill(stroke, with: .color(colour.lit.opacity(0.13))) } }
        context.box(CGRect(x: frame.midX - 36, y: y + h - 9.4, width: 72, height: 9.4), 1, .color(Color(hex: 0x141416)), 0)
        context.words(Text(["this split", "total time", last][row]).font(.system(size: 8.8, weight: .bold)).foregroundStyle(Color(hex: 0xF1EFE9)), frame.midX, y + h - 2.2)
    }
}

/// What moves: the light in the box's three tubes, and the lit digits.
private struct FluxLights: View, Animatable {
    /// The tubes: 0 dark, 1 glowing.
    var lit: Double
    /// Just split: 1, falling to 0.
    let flare: Double
    /// The time its light runs by; nil holds it still.
    let beat: TimeInterval?
    let rows: [[Character]?]
    nonisolated var animatableData: Double {
        get { lit }
        set { lit = newValue }
    }

    private static let middle = CGPoint(x: 78, y: 98), ends = [CGPoint(x: 38, y: 56), CGPoint(x: 118, y: 56), CGPoint(x: 78, y: 163)]
    /// Each plate's two screws, from its middle.
    private static let screws = [[CGPoint(x: -9, y: -10), CGPoint(x: -13, y: 2)], [CGPoint(x: -8, y: -13), CGPoint(x: 4, y: -14)], [CGPoint(x: 13, y: -9), CGPoint(x: 15, y: 2)]]

    var body: some View {
        Canvas { context, _ in
            for (row, digits) in rows.enumerated() {
                guard let digits else { continue }
                var path = Path()
                for (strokes, digit) in zip(Circuit.digits[row], digits) { for stroke in Circuit.lit[digit] ?? "" { if let stroke = strokes[stroke] { path.addPath(stroke) } } }
                context.fill(path, with: .color(Circuit.colours[row].lit))
            }
            var box = context
            box.translateBy(x: 12, y: 10)
            window(box)
        }
        .allowsHitTesting(false)
    }

    private func window(_ outer: GraphicsContext) {
        let pane = Path(roundedRect: CGRect(x: 17, y: 33, width: 122, height: 154), cornerRadius: 20), middle = Self.middle
        var context = outer
        context.clip(to: pane)
        context.fill(pane, with: down(0x6A5F55, 0x2D2927, CGPoint(x: 78, y: 33), CGPoint(x: 78, y: 187)))
        context.box(CGRect(x: 56, y: 88, width: 44, height: 104), 5, .color(Color(hex: 0x1D1C1E).opacity(0.85)), 0)
        for line in 0..<7 { context.rod([CGPoint(x: 17, y: 44 + CGFloat(line) * 21), CGPoint(x: 139, y: 44 + CGFloat(line) * 21)], .white.opacity(0.04), 1) }
        let glow = min(1, lit * 0.8 + flare * 0.35)
        context.dot(middle.x, middle.y, 74, .radialGradient(
            Gradient(stops: [.init(color: Color(hex: 0xFFF8DC).opacity(glow), location: 0), .init(color: Color(hex: 0xFFDF9A).opacity(0.75 * glow), location: 0.35), .init(color: Color(hex: 0xFFC766).opacity(0), location: 1)]),
            center: middle, startRadius: 0, endRadius: 74))
        for (end, screws) in zip(Self.ends, Self.screws) { plate(context, end, screws) }
        for end in Self.ends { tube(context, end) }
        context.dot(middle.x, middle.y, 4.5, .color(Color(hex: 0x39393E)), 1)
        context.box(CGRect(x: middle.x - 2.3, y: middle.y - 2.3, width: 4.6, height: 4.6), 0, .color(Color(hex: 0xFFF0AD)), 0.6)

        for (index, end) in Self.ends.enumerated() { cable(context, index, end); boot(context, end, across: index == 2) }
        context.tape(17, 133, 122, "mind the bright light")
        context.fill(Path { $0.addLines([CGPoint(x: 104, y: 33), CGPoint(x: 139, y: 33), CGPoint(x: 139, y: 74), CGPoint(x: 62, y: 187), CGPoint(x: 40, y: 187)]); $0.closeSubpath() }, with: .color(.white.opacity(0.055)))
        outer.stroke(pane, with: .color(Paper.ink), lineWidth: 1.2)
    }

    /// Brass, with two screws and the black wire between them.
    private func plate(_ context: GraphicsContext, _ at: CGPoint, _ screws: [CGPoint]) {
        context.dot(at.x, at.y + 1.5, 20, .color(Color(hex: 0x5E3F19)))
        context.dot(at.x, at.y, 20, down(0xE3B25F, 0xA87432, CGPoint(x: at.x - 14, y: at.y - 14), CGPoint(x: at.x + 14, y: at.y + 14)), 1.1)
        context.stroke(Path(ellipseIn: CGRect(x: at.x - 17, y: at.y - 17, width: 34, height: 34)), with: .color(Color(hex: 0x7A5220)), lineWidth: 0.8)
        let spots = screws.map { CGPoint(x: at.x + $0.x, y: at.y + $0.y) }
        let bend = CGPoint(x: at.x + (screws[0].x + screws[1].x) * 0.75, y: at.y + (screws[0].y + screws[1].y) * 0.75)
        context.stroke(Path { $0.move(to: spots[0]); $0.addQuadCurve(to: spots[1], control: bend) }, with: .color(Paper.ink), lineWidth: 2.4)
        for spot in spots { context.screw(spot.x, spot.y, 2.3) }
    }

    /// Glass in glass, a pin, and a strip of three small lights; the light runs to the middle.
    private func tube(_ outer: GraphicsContext, _ end: CGPoint) {
        let dx = Self.middle.x - end.x, dy = Self.middle.y - end.y, long = hypot(dx, dy) - 5, glass = long * 0.6
        var context = outer
        context.translateBy(x: end.x, y: end.y)
        context.rotate(by: .radians(atan2(dy, dx)))
        func bar(_ x: CGFloat, _ half: CGFloat, _ width: CGFloat, _ corner: CGFloat, _ colour: Color, _ line: CGFloat) { context.box(CGRect(x: x, y: -half, width: width, height: half * 2), corner, .color(colour), line) }
        bar(5, 8, 9, 2, Color(hex: 0xC08A45), 0.9)
        bar(4, 11, long, 11, Color(hex: 0xFFD98F).opacity(min(1, lit * 0.35 + flare * 0.35)), 0)
        bar(8, 5.5, glass - 4, 4, Color(hex: 0xDFE6EA).opacity(0.5), 1)
        bar(14, 3, glass - 4, 2, Color(hex: 0xF4F7F8).opacity(0.55), 0.7)
        context.rod([CGPoint(x: 10, y: -3.4), CGPoint(x: glass, y: -3.4)], .white.opacity(0.85), 1.2)
        context.rod([CGPoint(x: glass - 8, y: 0), CGPoint(x: glass + 7, y: 0)], Color(hex: 0xD9A441), 2, cap: .butt)
        context.dot(glass + 3, 0, 2.3, .color(Color(hex: 0xE9C274)), 0.7)
        bar(glass + 6, 5, long - glass - 6, 1.5, Color(hex: 0x232327), 1)
        for light in 0..<3 { bar(glass + 8 + CGFloat(light) * (long - glass - 9) / 3, 2.2, 3.2, 0, Color(hex: 0x8D8468).mix(with: Color(hex: 0xFFF6C9), by: lit), 0) }
        guard lit > 0.02 else { return }
        for bead in 0..<7 {
            var bright = 0.7
            if let beat {
                let wave = (Double(bead) - beat / 0.075).truncatingRemainder(dividingBy: 7)
                bright = max(0, 1 - abs((wave < 0 ? wave + 7 : wave) - 3.5) / 2.2)
            }
            context.dot(10 + CGFloat(bead) * (long - 13) / 6, 0, 2.6 + bright * 2.6 + flare * 2, .color(Color(hex: 0xFFFDF2).opacity(lit * (0.35 + 0.65 * bright))))
        }
    }

    private func cable(_ context: GraphicsContext, _ index: Int, _ end: CGPoint) {
        let path = Path { path in
            if index == 2 {
                path.move(to: CGPoint(x: end.x + 20, y: end.y))
                path.addCurve(to: CGPoint(x: 124, y: 151), control1: CGPoint(x: 112, y: 164), control2: CGPoint(x: 124, y: 163))
            } else {
                let side: CGFloat = index == 0 ? 1 : -1
                path.move(to: CGPoint(x: end.x, y: end.y + 20))
                path.addCurve(to: CGPoint(x: end.x + 11 * side, y: 116), control1: CGPoint(x: end.x - side, y: 96), control2: CGPoint(x: end.x + side, y: 108))
            }
        }
        for (colour, width) in [(Paper.ink, 8.4), (Color(hex: 0xF3BD2B), 6)] { context.stroke(path, with: .color(colour), style: .init(lineWidth: width, lineCap: .round)) }
        context.stroke(path.offsetBy(dx: -1.3, dy: -1), with: .color(Color(hex: 0xFFE08A)), style: .init(lineWidth: 1.3, lineCap: .round))
    }

    /// The red elbow the cable comes out of.
    private func boot(_ context: GraphicsContext, _ at: CGPoint, across: Bool) {
        let sleeve = across ? CGRect(x: at.x, y: at.y - 6, width: 20, height: 12) : CGRect(x: at.x - 6, y: at.y, width: 12, height: 20)
        context.box(sleeve, 2.5, .color(Color(hex: 0xD8312A)), 1.1)
        context.rod(across ? [CGPoint(x: at.x + 16, y: at.y - 5), CGPoint(x: at.x + 16, y: at.y + 5)] : [CGPoint(x: at.x - 5, y: at.y + 16), CGPoint(x: at.x + 5, y: at.y + 16)], Paper.ink, 0.7)
        context.dot(at.x, at.y, 8.5, .color(Color(hex: 0xE5392F)), 1.2)
        context.stroke(Path { $0.addArc(center: at, radius: 5.8, startAngle: .degrees(205), endAngle: .degrees(285), clockwise: false) }, with: .color(Color(hex: 0xFF9D94)), style: .init(lineWidth: 1.6, lineCap: .round))
    }
}
