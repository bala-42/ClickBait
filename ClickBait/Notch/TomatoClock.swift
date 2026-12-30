import ClickBaitCore
import SwiftUI

/// Pomodoro on a pixel clock: a tomato that ripens from the bottom up as you work, a cup that empties on a break, and the whole set below.
struct TomatoClock: View {
    let clock: NotchTimerClock

    private static let set = (0..<8).map { NotchTimer.pomodoroPhase(after: $0) }

    var body: some View {
        TimelineView(.periodic(from: (clock.endsAt ?? .now).addingTimeInterval(0.02 - 86_400), by: 1)) { context in
            let left = clock.shown(at: context.date), turn = clock.pomodorosDone % 8
            ZStack(alignment: .topLeading) {
                MachineBody(fill: Color(hex: 0xF5DC7D))
                Canvas { context, _ in draw(context, left: left, turn: turn) }.accessibilityHidden(true)
                VStack(spacing: 2) {
                    Text(clock.phase == .work ? "work" : clock.phase == .shortBreak ? "break" : "long break").font(.system(size: 18, weight: .bold))
                    Text("\(turn / 2 + 1) of 4").font(.system(size: 13, weight: .semibold))
                }
                .fixedSize().position(x: 528, y: 187)
                ClockKeys(clock: clock, main: CGRect(x: 472, y: 34, width: 112, height: 56), reset: CGRect(x: 472, y: 106, width: 112, height: 38))
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Time left, \(NotchTimer.readout(left))")
        }
    }

    private func draw(_ context: GraphicsContext, left: TimeInterval, turn: Int) {
        let length = NotchTimer.length(of: Self.set[turn]), part = min(1, max(0, 1 - left / length)), second = max(0, Int(left.rounded(.up)))
        context.fill(Path(roundedRect: CGRect(x: 14, y: 15, width: 444, height: 134), cornerRadius: 9), with: .color(Color(hex: 0x17181B)))
        let work = Self.set[turn] == .work
        art(context, work ? Self.tomato : Self.cup, CGPoint(x: 30, y: 30), 8.6, part)
        let pitch: CGFloat = 11.2
        func dot(_ x: CGFloat, _ y: CGFloat, _ high: CGFloat, _ colour: Color) {
            context.fill(Path(roundedRect: CGRect(x: x, y: y, width: pitch - 1.5, height: high), cornerRadius: 1), with: .color(colour))
        }
        var x: CGFloat = 164
        for sign in String(format: "%02d:%02d", second / 60, second % 60) {
            let rows = sign.wholeNumberValue.map { Self.digits[$0] }
            for row in 0..<7 {
                for column in 0..<(rows == nil ? 1 : 5) {
                    let on = rows.map { Array($0[row])[column] == "1" } ?? ((row == 2 || row == 4) && (!clock.running || second % 2 == 0))
                    dot(x + CGFloat(column) * pitch, 34 + CGFloat(row) * pitch, pitch - 1.5, .white.opacity(on ? 1 : 0.07))
                }
            }
            x += (rows == nil ? 2 : 6) * pitch
        }
        for step in 0..<25 { dot(164 + CGFloat(step) * pitch, 127, 8, (work ? Color(hex: 0xEE5A47) : .white).opacity(Double(step) / 25 < part ? 1 : 0.14)) }
        for (index, phase) in Self.set.enumerated() {
            let x = 14 + CGFloat(index) * 56.4, now = index == turn
            let tile = Path(roundedRect: CGRect(x: x, y: 158, width: 49.2, height: 56), cornerRadius: 7)
            context.fill(tile, with: .color(Color(hex: now ? 0xFFFBF7 : 0xFBEEB8)))
            context.stroke(tile, with: .color(Paper.ink.opacity(now ? 1 : 0.55)), lineWidth: now ? 2.2 : 1.2)
            art(context, phase == .work ? Self.tomato : Self.cup, CGPoint(x: x + 8.5, y: 163), 2.5, index < turn ? 1 : part,
                all: index > turn ? Paper.ink.opacity(0.19) : phase == .work ? nil : Paper.ink)
            context.words(Text("\(Int(NotchTimer.length(of: phase)) / 60)").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Paper.ink), x + 24.6, 208)
        }
    }

    /// `part`: how much of it is done. `all`: every pixel in one colour.
    private func art(_ context: GraphicsContext, _ rows: [String], _ at: CGPoint, _ pitch: CGFloat, _ part: Double, all: Color? = nil) {
        for (y, row) in rows.enumerated() {
            for (x, kind) in row.enumerated() where kind != "." {
                let ripe = Double(12 - y) / 9 <= part, empty = Double(12 - y) / 8 > part
                let colour = switch kind {
                case "g": Color(hex: 0x4F9D5C)
                case "h": Color(hex: ripe ? 0xFFB3A4 : 0xDCEBB0)
                case "r": Color(hex: ripe ? 0xEE5A47 : 0xA9C96C)
                case "s": Color(hex: 0xC9CCD4)
                default: Color(hex: empty ? 0xFFFFFF : 0x8A8D96)
                }
                context.fill(Path(CGRect(x: at.x + CGFloat(x) * pitch, y: at.y + CGFloat(y) * pitch, width: pitch * 0.9, height: pitch * 0.9)), with: .color(all ?? colour))
            }
        }
    }

    private static let digits = [
        "01110 10001 10011 10101 11001 10001 01110", "00100 01100 00100 00100 00100 00100 01110", "01110 10001 00001 00110 01000 10000 11111",
        "01110 10001 00001 00110 00001 10001 01110", "00010 00110 01010 10010 11111 00010 00010", "11111 10000 11110 00001 00001 10001 01110",
        "00110 01000 10000 11110 10001 10001 01110", "11111 00001 00010 00100 01000 01000 01000", "01110 10001 10001 01110 10001 10001 01110",
        "01110 10001 10001 01111 00001 00010 01100",
    ].map { $0.split(separator: " ").map(String.init) }
    private static let tomato = ["......g......", "..gg.ggg.gg..", "...ggggggg...", "..rrrgggrrr..", ".rrhrrgrrrrr.", "rrhhrrrrrrrrr", "rrhrrrrrrrrrr",
                                 "rrrrrrrrrrrrr", "rrrrrrrrrrrrr", ".rrrrrrrrrrr.", "..rrrrrrrrr..", "....rrrrr...."]
    private static let cup = ["....s..s.....", ".....s..s....", "....s..s.....", ".............", ".ccccccccc...", ".cccccccccccc", ".ccccccccc..c",
                              ".ccccccccc..c", ".cccccccccccc", ".ccccccccc...", "..ccccccc....", "ccccccccccc.."]
}
