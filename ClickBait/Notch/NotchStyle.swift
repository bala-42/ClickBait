import AppKit
import SwiftUI

/// The app's one palette on paper (`Paper`): ink in three strengths, one blue pen.
/// Problems are `CompanionTone.problem`; what's drawn straight on the notch's black is `Paper.chalk`.
enum NotchPalette {
    static let text = Paper.ink
    static let secondary = Paper.soft
    static let tertiary = Color(light: 0x44474E, dark: 0xBFC3CB)
    /// A field, a pill's inside, and on a note what's written on pen.
    static let well = Color(light: 0xFFFFFF, dark: 0x303137)
    static let highlight = Paper.pen
}

extension Color {
    /// One colour on the light notes, the other on the dark sheets.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { look in
            NSColor(Color(hex: look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light))
        })
    }

    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension Shape {
    /// The edge of a sheet of paper, barely there: a drawn outline took away from the paper (user's ask, 2027-01-02).
    func paperEdge() -> some View { stroke(Paper.ink.opacity(0.16), lineWidth: 0.5) }
}

/// A box on a card: a hair of an edge, the card's colour showing, and an optional faint wash.
struct NotchCard: ViewModifier {
    var wash: Color?
    var corner: CGFloat = Look.Corner.card

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content.background {
            shape.fill(Paper.ink.opacity(0.06))
                .overlay(shape.fill((wash ?? .clear).opacity(0.25)))
                .overlay(shape.paperEdge())
        }
    }
}

extension View {
    func notchCard(wash: Color? = nil, corner: CGFloat = Look.Corner.card) -> some View {
        modifier(NotchCard(wash: wash, corner: corner))
    }
}

// MARK: - Header

extension EnvironmentValues {
    /// What a card's strip is drawn in, when not black (Lookup's chat: its blue).
    @Entry var stripInk: Color?
}

/// A plain header icon: grey, white on hover or when on.
struct NotchHeaderIcon: View {
    let symbol: String
    let label: String
    var on = false
    /// One small word in the companion's pill while the pointer is on it, in place of the tooltip.
    var hint: String?
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.stripInk) private var ink

    var body: some View {
        Button {
            if let hint { Log.app.info("Pad: pressed \(hint, privacy: .public)") }
            action()
        } label: {
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: 14))
                .frame(width: 20, height: 20)  // their symbols differ, their gaps shouldn't
                .foregroundStyle(ink ?? (on || hovering ? NotchPalette.text : NotchPalette.secondary))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(hint == nil ? label : "")
        .modifier(HoverHint(word: hint))
        .accessibilityLabel(label)
    }
}

/// What an icon does, in one small word by the pointer (user's ask, 2026-12-31).
struct HoverHint: ViewModifier {
    let word: String?
    @State private var id = UUID()
    /// The one speaking: moving to the next icon, that one's word comes before this one's end.
    @MainActor private static var speaking: UUID?

    func body(content: Content) -> some View {
        content
            .onHover { $0 ? start() : end() }
            .onDisappear { end() }
    }

    private func start() {
        guard let word else { return }
        TakeMeThere.say?(nil)
        Self.speaking = id
        TakeMeThere.say?(word)
    }
    private func end() {
        guard Self.speaking == id else { return }
        Self.speaking = nil
        TakeMeThere.say?(nil)
    }
}

// MARK: - Player

/// A thin slider: grey track, light fill; on hover or drag it thickens, takes the accent and
/// grows a knob. Click or drag anywhere on it.
struct PlayerBar: View {
    let fraction: Double
    let accent: Color
    let enabled: Bool
    let onChange: (Double) -> Void
    let onCommit: (Double) -> Void
    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let filled = min(1, max(0, fraction))
            let active = enabled && (hovering || dragging)
            ZStack(alignment: .leading) {
                Capsule().fill(Paper.ink.opacity(0.12)).frame(height: active ? 4 : 3)
                Capsule().fill(active ? accent : NotchPalette.text).frame(width: width * filled, height: active ? 4 : 3)
                if active {
                    Circle().fill(NotchPalette.text).frame(width: 9, height: 9)
                        .shadow(color: .black.opacity(0.4), radius: 2)
                        .offset(x: min(width - 9, max(0, width * filled - 4.5)))
                }
            }
            .frame(width: width, height: geo.size.height)
            .contentShape(Rectangle())
            .onHover { hover in withAnimation(.easeOut(duration: 0.12)) { hovering = hover } }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    guard enabled else { return }
                    dragging = true
                    onChange(min(1, max(0, drag.location.x / width)))
                }
                .onEnded { drag in
                    guard enabled else { return }
                    dragging = false
                    onCommit(min(1, max(0, drag.location.x / width)))
                })
        }
    }
}

/// Elapsed time, the bar, time left; dragging shows where it will land before it seeks.
struct PlayerProgress: View {
    let position: Double
    let duration: Double
    let accent: Color
    var text: CGFloat = 11
    let onSeek: (Double) -> Void
    @State private var dragFraction: Double?

    private var fraction: Double {
        if let dragFraction { return dragFraction }
        return duration > 0 ? min(1, max(0, position / duration)) : 0
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(Self.format(fraction * duration)).frame(minWidth: 26, alignment: .trailing)
            PlayerBar(fraction: fraction, accent: accent, enabled: duration > 0,
                      onChange: { dragFraction = $0 },
                      onCommit: { onSeek($0 * duration); dragFraction = nil })
                .frame(height: 10)
                .accessibilityElement()
                .accessibilityLabel("Position")
                .accessibilityValue("\(Self.format(fraction * duration)) of \(Self.format(duration))")
            Text(duration > 0 ? "-" + Self.format(max(0, duration - fraction * duration)) : "")
                .frame(minWidth: 28, alignment: .leading)
        }
        .font(.system(size: text).monospacedDigit())
        .foregroundStyle(text > 10 ? NotchPalette.secondary : NotchPalette.tertiary)
    }

    static func format(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// How loud what's playing is: a speaker that shows the level (a click mutes), sixteen blocks as on the
/// old Mac's volume display (user's ask, 2026-12-25: not another line like the song's) and the level.
struct PlayerVolume: View {
    let volume: Int
    private static let blocks = 16
    let onChange: (Int) -> Void
    @State private var unmuted = 50

    var body: some View {
        let symbol = volume == 0 ? "speaker.slash.fill" : volume < 34 ? "speaker.wave.1.fill"
            : volume < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        HStack(spacing: 8) {
            PlayerIconButton(symbol: symbol, size: 14, tint: NotchPalette.text, label: volume == 0 ? "Unmute" : "Mute") {
                if volume > 0 { unmuted = volume }
                onChange(volume > 0 ? 0 : unmuted)
            }
            .frame(width: 28)
            GeometryReader { geometry in
                HStack(spacing: 4) {
                    ForEach(0..<Self.blocks, id: \.self) { block in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(volume * Self.blocks > block * 100 ? NotchPalette.text : Paper.ink.opacity(0.14))
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    onChange(Int((min(1, max(0, drag.location.x / max(1, geometry.size.width))) * 100).rounded()))
                })
            }
                .frame(height: 16)
                .accessibilityElement()
                .accessibilityLabel("Volume of what's playing")
                .accessibilityValue("\(volume) percent")
                .accessibilityAdjustableAction { direction in
                    onChange(min(100, max(0, volume + (direction == .increment ? 10 : -10))))
                }
            Text("\(volume)%").font(.system(size: 12).monospacedDigit()).foregroundStyle(NotchPalette.secondary)
                .frame(width: 36, alignment: .trailing).accessibilityHidden(true)
        }
    }
}

struct PlayerIconButton: View {
    let symbol: String
    let size: CGFloat
    let tint: Color
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(hovering ? NotchPalette.text : tint)
                .frame(width: max(16, size * 1.5), height: max(18, size * 1.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .onHover { hover in withAnimation(.easeOut(duration: 0.12)) { hovering = hover } }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct PlayerPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(Look.Motion.press, value: configuration.isPressed)
    }
}

extension NSImage {
    /// Its real size, whatever its points say.
    var pixelsWide: Int { representations.map(\.pixelsWide).max() ?? 0 }
    var pixelsHigh: Int { representations.map(\.pixelsHigh).max() ?? 0 }
}
