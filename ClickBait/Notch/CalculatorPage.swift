import ClickBaitCore
import SwiftUI

/// Calculator in the middle card (user's ask, 2026-12-30): a peach printing calculator in thin lines, seen almost
/// straight on. Smooth itself; only its paper has the grain. Its solids are Hairline's (MIT, see `Isometric`).
struct CalculatorPage: View {
    var model = CalculatorModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 600, height: 269)

    var body: some View {
        ZStack(alignment: .topLeading) {
            shell
            PaperStrip(model: model)
            hint
            display
            keys
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .foregroundStyle(Paper.ink)
        .onAppear { LookupField.takeNotchKeyboard() }
    }

    /// The printer and the keyboard are one piece with one line round it (user's ask).
    private var shell: some View {
        let outline = Path { path in
            path.move(to: CGPoint(x: 300, y: 5))
            for (corner, next, radius) in [((598, 5), (598, 268), 16), ((598, 268), (2, 268), 16), ((2, 268), (2, 189), 12),
                                           ((2, 189), (160, 189), 12), ((160, 189), (160, 5), 6), ((160, 5), (300, 5), 16)] as [((CGFloat, CGFloat), (CGFloat, CGFloat), CGFloat)] {
                path.addArc(tangent1End: CGPoint(x: corner.0, y: corner.1), tangent2End: CGPoint(x: next.0, y: next.1), radius: radius)
            }
            path.closeSubpath()
        }
        let front = Path { path in
            path.move(to: CGPoint(x: 2, y: 247))
            path.addArc(tangent1End: CGPoint(x: 2, y: 260), tangent2End: CGPoint(x: 300, y: 260), radius: 12)
            path.addArc(tangent1End: CGPoint(x: 598, y: 260), tangent2End: CGPoint(x: 598, y: 200), radius: 16)
        }
        return ZStack {
            outline.fill(Color(hex: 0xFFD2AD))
            front.stroke(Paper.ink.opacity(0.4), lineWidth: 0.9)
            outline.stroke(Paper.ink, style: .init(lineWidth: 1.3, lineJoin: .round))
            Path { $0.move(to: CGPoint(x: 20, y: 199)); $0.addLine(to: CGPoint(x: 150, y: 199)) }
                .stroke(Paper.ink, style: .init(lineWidth: 6, lineCap: .round))
        }
        .allowsHitTesting(false)
    }

    private var hint: some View {
        Text("click a line\nto reuse it").font(.system(size: 12, weight: .semibold)).lineSpacing(1).fixedSize()
            .position(x: 50, y: 230)
            .allowsHitTesting(false)
    }

    private var display: some View {
        let calculator = model.calculator
        return Button { model.copy() } label: {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(calculator.degrees ? "deg" : "rad")
                    if calculator.memory != 0 { Text("M") }
                    if calculator.second { Text("2nd") }
                    Spacer(minLength: 8)
                    Text(calculator.note).truncationMode(.head)
                }
                .font(.system(size: 12, design: .monospaced))
                Text(calculator.screen)
                    .font(.system(size: 24, weight: .semibold, design: .monospaced))
                    .minimumScaleFactor(0.4).truncationMode(.head)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.top, 4)
            .frame(width: 412, height: 48)
            .background(Color(hex: 0x17181B), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Click to copy")
        .accessibilityLabel([calculator.screen, calculator.note].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityHint("Copies it")
        .offset(x: 172, y: 12)
    }

    // MARK: Keys

    static let places: [(key: CalcKey, frame: CGRect)] = CalcKey.rows.enumerated().flatMap { row, keys in
        keys.enumerated().map { column, key in
            (key, CGRect(x: 172 + CGFloat(column) * 52.4, y: 72 + CGFloat(row) * 36.9, width: key == .equals ? 98.4 : 46, height: 30.5))
        }
    } + [(.tear, CGRect(x: 101, y: 219, width: 50, height: 31))]

    /// Where it's seen and pressed: its foot and, higher up, its lid.
    private static func seen(_ frame: CGRect) -> CGRect { CGRect(x: frame.minX - 3, y: frame.minY - 7, width: frame.width + 6, height: frame.height + 6.4) }
    static func key(at point: CGPoint) -> CalcKey? { places.first { seen($0.frame).contains(point) }?.key }

    private var keys: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Self.places, id: \.key) { key, frame in
                KeyCap(frame: frame, height: height(key, frame), words: words(key), fill: Self.fill(key))
                    .animation(reduceMotion ? nil : .interpolatingSpring(mass: 1, stiffness: 420, damping: 24), value: height(key, frame))
                    .accessibilityElement()
                    .accessibilityLabel(Self.spoken(key, words(key)))
                    .accessibilityAddTraits(key == .second && model.calculator.second ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { model.press(key) }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .contentShape(Path { path in for place in Self.places { path.addRect(Self.seen(place.frame)) } })
        // It acts as it goes down, like a real key.
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { drag in if drag.translation == .zero, let key = Self.key(at: drag.startLocation) { model.press(key, tap: false) } }
            .onEnded { _ in model.release() })
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keys")
    }

    private static let up = 10.5, down = 2.0

    /// 2nd stays down while it's on; the ones round a pressed key follow it a little.
    private func height(_ key: CalcKey, _ frame: CGRect) -> Double {
        var sunk = model.held == key || key == .second && model.calculator.second ? 1.0 : 0
        if sunk == 0, let held = Self.places.first(where: { $0.key == model.held })?.frame {
            sunk = max(0, 0.3 - hypot(held.midX - frame.midX, held.midY - frame.midY) * 0.0032)
        }
        return Self.up - (Self.up - Self.down) * sunk
    }

    private func words(_ key: CalcKey) -> String {
        if key == .angle { return model.calculator.degrees ? "deg" : "rad" }
        return model.calculator.second ? key.second ?? key.rawValue : key.rawValue
    }

    private static func fill(_ key: CalcKey) -> Color {
        switch key {
        case .equals: Color(hex: 0xEA6F5A)
        case .divide, .times, .minus, .plus: Color(hex: 0xF9A98F)
        case .clear, .delete: Color(hex: 0xF5DC7D)
        case .second: Color(hex: 0xAED4F2)
        case .zero, .one, .two, .three, .four, .five, .six, .seven, .eight, .nine, .point: Color(hex: 0xFFFBF7)
        default: Color(hex: 0xFFF1E4)
        }
    }

    private static func spoken(_ key: CalcKey, _ words: String) -> String {
        switch key {
        case .second: "Second functions"
        case .fraction where words == key.rawValue: "Fraction"
        case .power: "To the power of"
        case .angle: words == "deg" ? "Degrees" : "Radians"
        case .memoryAdd: "Add to memory"
        case .memory: "Memory"
        case .answer: "Last answer"
        case .sign: "Plus or minus"
        case .clear: "Clear"
        case .delete: "Delete"
        case .open: "Open bracket"
        case .close: "Close bracket"
        case .point: "Point"
        case .tear: "Tear off the paper"
        default: words
        }
    }

    private struct KeyCap: View, Animatable {
        let frame: CGRect
        var height: Double
        let words: String
        let fill: Color
        nonisolated var animatableData: Double {
            get { height }
            set { height = newValue }
        }

        var body: some View {
            let rise = height * 0.62
            let foot = Isometric.ring(x: frame.minX...frame.maxX, y: frame.minY...frame.maxY, corner: 6)
            let lid = Isometric.ring(x: frame.minX + 3.4...frame.maxX - 3.4, y: frame.minY + 1.6...frame.maxY - 3.4, corner: 3)
            let outline = path(Isometric.solid(foot: foot, lid: lid, rise: rise))
            ZStack(alignment: .topLeading) {
                outline.fill(fill)
                outline.stroke(Paper.ink, style: .init(lineWidth: 1.3, lineJoin: .round))
                path(Isometric.top(lid, rise: rise)).stroke(Paper.ink.opacity(0.38), lineWidth: 0.9)
                Text(words).font(.system(size: words.count > 4 ? 12 : words.count > 3 ? 14 : 15, weight: .bold)).fixedSize()
                    .position(x: frame.midX, y: frame.midY - 1 - rise)
            }
        }

        private func path(_ line: Isometric.Line) -> Path {
            Path { path in
                path.addLines(line.points)
                path.closeSubpath()
            }
        }
    }
}

/// The printed paper: up out of the slot and curling away at the top. It scrolls, a line on it can be used again, and it tears off.
private struct PaperStrip: View {
    let model: CalculatorModel
    @State private var torn = false
    /// Below the slot, on its way in.
    @State private var under = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let wide: CGFloat = 130, high: CGFloat = 183

    var body: some View {
        ZStack(alignment: .top) {
            curl
            sheet.offset(y: 16)
        }
        .frame(width: Self.wide, height: 199, alignment: .top)
        .rotationEffect(.degrees(torn ? -14 : 0), anchor: .bottom)
        .offset(x: torn ? -26 : 0, y: torn ? -90 : under ? 200 : 0)
        .opacity(torn ? 0 : 1)
        .mask(alignment: .top) { Rectangle().frame(width: torn ? 900 : 140, height: torn ? 900 : 199).offset(y: torn ? -350 : 0) }  // never below the slot
        .offset(x: 20)
        .onChange(of: model.held) { _, key in if key == .tear { tear() } }
    }

    private func tear() {
        guard !torn, !under, !model.calculator.paper.isEmpty else { return }
        SoundCues.play(.takeOut)
        guard !reduceMotion else { model.tornOff(); return }
        withAnimation(.easeIn(duration: 0.42)) { torn = true }
        Task {
            try? await Task.sleep(for: .milliseconds(430))
            model.tornOff()
            (torn, under) = (false, true)
            try? await Task.sleep(for: .milliseconds(40))
            SoundCues.play(.feed)
            withAnimation(.easeOut(duration: 0.62)) { under = false }
        }
    }

    private var curl: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10, style: .continuous)
        return shape.fill(Color(hex: 0xE6D8B8))
            .overlay { shape.strokeBorder(Paper.ink, lineWidth: 1.2) }
            .overlay(alignment: .top) { Rectangle().fill(Paper.ink.opacity(0.3)).frame(height: 0.9).padding(.horizontal, 4).padding(.top, 7) }
            .frame(width: Self.wide, height: 18).offset(y: 1)
    }

    private var sheet: some View {
        let lines = model.calculator.paper
        return ScrollViewReader { scroll in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in row(line) }
                    Color.clear.frame(height: 8).id("end")
                }
                .frame(width: Self.wide)
                .frame(minHeight: Self.high)
                .background { blank }
                .offset(y: reduceMotion ? 0 : model.feed)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.bottom)
            .onChange(of: model.feed) { _, feed in if feed == CalculatorModel.line { scroll.scrollTo("end", anchor: .bottom) } }
        }
        .frame(width: Self.wide, height: Self.high)
        .background { blank }
        .clipped()
        .overlay { SideLines().stroke(Paper.ink, lineWidth: 1.2) }
        .overlay(alignment: .top) { Rectangle().fill(Paper.ink).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Printed sums")
    }

    private func row(_ line: Calculator.Line) -> some View {
        Button { model.reuse(line) } label: {
            VStack(alignment: .trailing, spacing: 0) {
                Text(line.sum).font(.system(size: 12, design: .monospaced)).foregroundStyle(Color(hex: 0x6B5B33)).truncationMode(.head)
                Text(line.answer).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(Paper.ink)
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 12)
            .frame(width: Self.wide, height: CalculatorModel.line, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Use \(line.answer) again")
        .accessibilityLabel("\(line.sum) is \(line.answer)")
        .accessibilityHint("Uses the answer again")
    }

    /// Paper, grain and the holes along both sides: they move with it.
    private var blank: some View {
        ZStack {
            Color(hex: 0xFFFDF6)
            if let grain = PaperGrain.paleSheet { Image(decorative: grain, scale: 2).resizable(resizingMode: .tile) }
            Canvas { context, size in
                for y in stride(from: size.height - 6, to: 0, by: -12) {
                    for x in [5.5, size.width - 5.5] { context.fill(Path(ellipseIn: CGRect(x: x - 1.7, y: y - 1.7, width: 3.4, height: 3.4)), with: .color(Color(hex: 0xD8C9A6))) }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private struct SideLines: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                for x in [rect.minX + 0.6, rect.maxX - 0.6] {
                    path.move(to: CGPoint(x: x, y: rect.minY))
                    path.addLine(to: CGPoint(x: x, y: rect.maxY))
                }
            }
        }
    }
}
