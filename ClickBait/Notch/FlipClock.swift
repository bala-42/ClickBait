import ClickBaitCore
import SwiftUI

/// The countdown on six flaps that fall each second, and the wheel that sets it, which rolls back to zero as it runs.
struct FlipClock: View {
    let clock: NotchTimerClock
    var interactive = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let flaps: [CGFloat] = [14, 79, 162, 227, 310, 375], high: CGFloat = 112, top: CGFloat = 15

    var body: some View {
        // On the second: each flap falls as its second does.
        TimelineView(.periodic(from: (clock.endsAt ?? .now).addingTimeInterval(0.02 - 86_400), by: 1)) { context in
            let left = clock.ringing ? 0 : clock.shown(at: context.date)
            ZStack(alignment: .topLeading) {
                MachineBody(fill: Color(hex: 0xFFD2AD))
                ForEach(Array(NotchTimer.flaps(left).enumerated()), id: \.offset) { index, digit in
                    Flap(digit: digit).frame(width: 66, height: Self.high).offset(x: Self.flaps[index] - 2, y: Self.top)
                }
                ForEach([(77.5, "hours"), (225.5, "minutes"), (373.5, "seconds")], id: \.1) { x, word in
                    Text(word).font(.system(size: 13, weight: .semibold)).fixedSize().position(x: x, y: 142)
                }
                WheelFace(minutes: max(0, left) / 60)
                    .animation(reduceMotion || !clock.running && !clock.held ? nil : .easeOut(duration: 0.3), value: left)
                    .overlay(alignment: .topLeading) { wheel }
                ClockKeys(clock: clock, main: CGRect(x: 456, y: 32, width: 128, height: 50), reset: CGRect(x: 456, y: 96, width: 128, height: 34))
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Time left, \(NotchTimer.readout(left))")
        }
    }

    private func set(_ minutes: Int) {
        let minutes = min(max(minutes, NotchTimer.minutes.lowerBound), NotchTimer.minutes.upperBound)
        guard minutes != clock.minutes else { return }  // at its end it stops, and is silent
        clock.minutes = minutes
        SoundCues.play(.detent)
    }

    private var wheel: some View {
        ZStack {
            if interactive, !clock.running, !clock.held, !clock.ringing { RulerInput(pitch: WheelFace.pitch) { set(clock.minutes + $0) } }
        }
        .frame(width: 572, height: 56)
        .offset(x: 14, y: 158)
        .accessibilityElement()
        .accessibilityLabel("Timer length")
        .accessibilityValue("\(clock.minutes) minutes")
        .accessibilityAdjustableAction { direction in
            if !clock.running, !clock.held { set(clock.minutes + (direction == .increment ? 1 : -1)) }
        }
    }
}

/// One split flap: the old number's top half falls and the new one's lower half lands.
private struct Flap: View {
    let digit: String
    @State private var shown = ""
    @State private var old = ""
    /// Falls so far; the picture is animated between two of them.
    @State private var falls = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        FlapFace(new: shown.isEmpty ? digit : shown, old: old.isEmpty ? digit : old, falls: falls, target: falls)
            .onAppear { (shown, old) = (digit, digit) }
            .onChange(of: digit) { _, new in
                (old, shown) = (shown, new)
                if reduceMotion { falls += 1 } else { withAnimation(.linear(duration: 0.34)) { falls += 1 } }
            }
            .accessibilityHidden(true)
    }
}

private struct FlapFace: View, Animatable {
    let new: String, old: String
    var falls: Double
    /// Where `falls` is going: it isn't animated.
    let target: Double
    nonisolated var animatableData: Double {
        get { falls }
        set { falls = newValue }
    }

    var body: some View {
        let part = min(1, max(0, 1 - (target - falls)))
        Canvas { context, size in
            half(context, size, new, upper: true)
            half(context, size, part < 1 ? old : new, upper: false)
            if part < 0.5 { leaf(context, size, old, upper: true, open: cos(part * .pi)) }
            else if part < 1 { leaf(context, size, new, upper: false, open: -cos(part * .pi)) }
            let middle = size.height / 2
            context.rod([CGPoint(x: 2, y: middle), CGPoint(x: size.width - 2, y: middle)], Color(hex: 0x0C0D0F), 2.4, cap: .butt)
            for x in [0.7, size.width - 4.7] {
                let pin = Path(roundedRect: CGRect(x: x, y: middle - 8, width: 4, height: 16), cornerRadius: 1.5)
                context.fill(pin, with: .color(Color(hex: 0xFFE9D6)))
                context.stroke(pin, with: .color(Paper.ink), lineWidth: 1)
            }
        }
    }

    private func half(_ context: GraphicsContext, _ size: CGSize, _ digit: String, upper: Bool) {
        var context = context
        let middle = size.height / 2
        context.clip(to: Path(CGRect(x: 0, y: upper ? 0 : middle, width: size.width, height: middle)))
        let card = Path(roundedRect: CGRect(x: 2.7, y: 0.7, width: size.width - 5.4, height: size.height - 1.4), cornerRadius: 7)
        context.fill(card, with: .color(Color(hex: upper ? 0x2B2D33 : 0x22242A)))
        context.stroke(card, with: .color(Paper.ink), lineWidth: 1.3)
        context.words(Text(digit).font(.custom("Helvetica Neue", fixedSize: 84).weight(.bold)).foregroundStyle(.white), size.width / 2, middle + 30)
    }

    private func leaf(_ context: GraphicsContext, _ size: CGSize, _ digit: String, upper: Bool, open: Double) {
        var context = context
        let middle = size.height / 2
        context.translateBy(x: 0, y: middle)
        context.scaleBy(x: 1, y: max(0.01, open))
        context.translateBy(x: 0, y: -middle)
        half(context, size, digit, upper: upper)
        context.fill(Path(CGRect(x: 2.7, y: upper ? 0.7 : middle, width: size.width - 5.4, height: middle - 0.7)), with: .color(.black.opacity((1 - open) * 0.45)))
    }
}

/// The wheel of minutes in its window, the one at the marker the time left.
private struct WheelFace: View, Animatable {
    var minutes: Double
    static let pitch: CGFloat = 13
    nonisolated var animatableData: Double {
        get { minutes }
        set { minutes = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            let window = Path(roundedRect: CGRect(x: 14, y: 158, width: 572, height: 56), cornerRadius: 9)
            context.fill(window, with: .color(Color(hex: 0xFFFBF7)))
            context.rod([CGPoint(x: 20, y: 163), CGPoint(x: 580, y: 163)], Paper.ink.opacity(0.25), 1, cap: .butt)
            for minute in 0...NotchTimer.minutes.upperBound {
                let x = 300 + (CGFloat(minute) - minutes) * Self.pitch
                guard (22...578).contains(x) else { continue }
                let near = 1 - abs(x - 300) / 300 * 0.65, passed = Double(minute) <= minutes + 0.01, fifth = minute % 5 == 0
                context.rod([CGPoint(x: x, y: fifth ? 186 : 191), CGPoint(x: x, y: 208)], Paper.ink.opacity(near * (passed ? 1 : 0.38)), fifth ? 2.6 : 1.6)
                if fifth {
                    context.words(Text(minute == 0 ? "0" : NotchTimer.label(forMinute: minute) ?? "").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Paper.ink.opacity(near * (passed ? 1 : 0.5))), x, 179)
                }
            }
            context.stroke(window, with: .color(Paper.ink), lineWidth: 1.3)
            context.line([CGPoint(x: 293, y: 220), CGPoint(x: 300, y: 209), CGPoint(x: 307, y: 220)], Color(hex: 0xEA6F5A), 1.1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
