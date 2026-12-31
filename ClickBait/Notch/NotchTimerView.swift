import ClickBaitCore
import SwiftUI

/// Clocks in the middle card (user's asks, 2026-12-30): Timer, a flip clock; Pomodoro, a pixel clock with a tomato; Stopwatch, a flux
/// box wired to time circuits. Each a machine in thin lines, like the calculator.
struct NotchTimerView: View {
    var clock = NotchTimerClock.shared
    /// False only to draw it to an image (AppKit input can't be drawn there).
    var interactive = true

    /// A machine's, under the tabs.
    static let size = CGSize(width: 600, height: 236)

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 20) {
                ForEach(NotchTimer.Mode.allCases, id: \.self) { mode in
                    Button { clock.choose(mode) } label: {
                        VStack(spacing: 4) {
                            Text(mode.rawValue.capitalized)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(clock.mode == mode ? NotchPalette.text : NotchPalette.secondary)
                            Capsule().fill(clock.mode == mode ? Paper.pen : .clear).frame(height: 2)
                        }
                        .fixedSize()
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(clock.mode == mode ? .isSelected : [])
                }
            }
            .frame(height: 24)
            Group {
                switch clock.mode {
                case .timer: FlipClock(clock: clock, interactive: interactive)
                case .pomodoro: TomatoClock(clock: clock)
                case .stopwatch: FluxStopwatch(clock: clock)
                }
            }
            .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
            .foregroundStyle(Paper.ink)
        }
        // Esc stops the alarm, whichever machine is up.
        .background {
            if clock.ringing { Button("Stop alarm") { clock.onStopAlarm?() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        }
    }
}

extension NotchTimerClock {
    /// Stopped part way.
    var held: Bool { !running && (leftWhenPaused != nil || elapsedBefore > 0) }

    /// The big key: start, pause or resume; stops the alarm while it rings.
    func press() {
        if ringing { onStopAlarm?(); return }
        SoundCues.play(running ? .pauseBeep : .startBeep)
        startOrPause()
    }

    func pressSplit() {
        SoundCues.play(.startBeep)
        split()
    }

    func pressReset() {
        SoundCues.play(.resetBeep)
        reset()
    }
}

/// A machine's body: one rounded piece with one line round it, and none inside (user's ask).
struct MachineBody: View {
    let fill: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 16).fill(fill)
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(Paper.ink, lineWidth: 1.3) }
            .frame(width: 596, height: 231)
            .offset(x: 2, y: 3)
            .allowsHitTesting(false)
    }
}

/// Start (or pause, resume, stop) and reset, and the stopwatch's split.
struct ClockKeys: View {
    let clock: NotchTimerClock
    let main: CGRect, reset: CGRect
    var split: CGRect?

    var body: some View {
        ZStack(alignment: .topLeading) {
            key(clock.ringing ? "stop alarm" : clock.running ? "pause" : clock.held ? "resume" : "start", main,
                clock.ringing ? Color(hex: 0xE0115F) : Color(hex: 0xEA6F5A), clock.ringing ? .white : Paper.ink) { clock.press() }
            if let split {
                key("split", split, Color(hex: 0xFFFBF7), Paper.ink.opacity(clock.running ? 1 : 0.4)) { clock.pressSplit() }.disabled(!clock.running)
            }
            key("reset", reset, Color(hex: 0xFFFBF7), Paper.ink) { clock.pressReset() }
        }
    }

    private func key(_ words: String, _ frame: CGRect, _ fill: Color, _ ink: Color, act: @escaping () -> Void) -> some View {
        DownButton(name: words.capitalized, act: act) { down in
            KeyCap(frame: CGRect(x: 0, y: 8, width: frame.width, height: frame.height), height: down ? 2 : 10.5, words: words, fill: fill, ink: ink, size: 16)
                .animation(.interpolatingSpring(mass: 1, stiffness: 420, damping: 24), value: down)
                .frame(width: frame.width, height: frame.height + 8, alignment: .topLeading)
        }
        .offset(x: frame.minX, y: frame.minY - 8)
    }
}

/// Acts as it goes down, like a real key; from the keyboard or VoiceOver too, and once each time.
struct DownButton<Face: View>: View {
    let name: String
    let act: () -> Void
    @ViewBuilder let face: (Bool) -> Face
    @State private var acted = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(name) { if !acted { act() } }
            .buttonStyle(Style(face: face) { down in
                if down { acted = true; act() } else { Task { acted = false } }
            })
            .focusEffectDisabled()
            .focused($focused)
            // A thin line for someone moving about with the keyboard, never the blue ring (user's ask).
            .overlay { if focused { RoundedRectangle(cornerRadius: 8).stroke(Paper.ink, lineWidth: 2).padding(-3) } }
            .accessibilityLabel(name)
    }

    private struct Style: ButtonStyle {
        let face: (Bool) -> Face
        let onPress: (Bool) -> Void
        func makeBody(configuration: Configuration) -> some View {
            face(configuration.isPressed)
                .contentShape(Rectangle())
                .onChange(of: configuration.isPressed) { _, down in onPress(down) }
        }
    }
}

extension GraphicsContext {
    /// A shape with the machines' line round it.
    func line(_ points: [CGPoint], _ fill: Color, _ width: CGFloat = 1.3, _ strength: Double = 1) {
        let path = Path { $0.addLines(points); $0.closeSubpath() }
        self.fill(path, with: .color(fill))
        stroke(path, with: .color(Paper.ink.opacity(strength)), style: .init(lineWidth: width, lineJoin: .round))
    }

    func rod(_ points: [CGPoint], _ colour: Color, _ width: CGFloat, cap: CGLineCap = .round) {
        stroke(Path { $0.addLines(points) }, with: .color(colour), style: .init(lineWidth: width, lineCap: cap, lineJoin: .round))
    }

    /// Words centred on `x`, standing on `y`.
    func words(_ text: Text, _ x: CGFloat, _ y: CGFloat) {
        let words = resolve(text), room = CGSize(width: 1000, height: 1000)
        draw(words, at: CGPoint(x: x, y: y - words.firstBaseline(in: room)), anchor: .top)
    }
}

/// The ruler's input: dragged sideways (left adds minutes) or scrolled, one minute per `pitch`.
struct RulerInput: NSViewRepresentable {
    let pitch: CGFloat
    let onStep: (Int) -> Void
    func makeNSView(context: Context) -> NSView { InputView(pitch: pitch, onStep: onStep) }
    func updateNSView(_ view: NSView, context: Context) { (view as? InputView)?.onStep = onStep }

    final class InputView: NSView {
        let pitch: CGFloat
        var onStep: (Int) -> Void
        private var pending: CGFloat = 0
        init(pitch: CGFloat, onStep: @escaping (Int) -> Void) { (self.pitch, self.onStep) = (pitch, onStep); super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDragged(with event: NSEvent) { add(-event.deltaX) }
        override func scrollWheel(with event: NSEvent) {
            add(event.scrollingDeltaX != 0 ? -event.scrollingDeltaX : -event.scrollingDeltaY)
        }
        private func add(_ points: CGFloat) {
            pending += points
            while abs(pending) >= pitch {
                onStep(pending > 0 ? 1 : -1)
                pending -= pending > 0 ? pitch : -pitch
            }
        }
    }
}
