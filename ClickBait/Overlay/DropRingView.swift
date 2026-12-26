import ClickBaitCore
import SwiftUI

/// The ring's look (user's choice, 2026-12-26, after Outpost): bubbles round an open middle, each the
/// notch's flat dark grey dots with an azure rim and only a symbol. The one under the pointer fills
/// with its action's colour, Shamrock for files and orange for Ask; the pill in the middle names it.
struct DropRingView: View {
    let model: DropRingController.Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tone: CompanionTone { model.target.map { tone($0.option) } ?? .idle }
    /// Ask is the orange of the thinking it starts (user's ask, 2026-12-26).
    private func tone(_ option: DropRing.Option) -> CompanionTone { option == .ask ? .processing : .action }
    private var azure: Color { CompanionTone.idle.color }

    var body: some View {
        ZStack {
            ForEach(Array(model.options.enumerated()), id: \.element) { index, option in
                segment(option)
                    // One after another out of the companion; all together back into it.
                    .animation(reduceMotion ? nil : Look.Motion.open.delay(model.open ? Double(index) * 0.025 : 0), value: model.open)
            }
            ForEach(Array(model.choices.enumerated()), id: \.offset) { index, name in choice(index, name) }
            middle
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : Look.Motion.open, value: model.options)
    }

    private func segment(_ option: DropRing.Option) -> some View {
        let on = model.target?.option == option
        return bubble(60, on: on, aimed: model.target == .option(option), fill: tone(option).color) {
            Image(systemName: symbol(option)).font(.system(size: 25, weight: .semibold))
                .foregroundStyle(on ? .black : azure)
                .opacity(on || model.target == nil ? 1 : 0.6)
                .accessibilityLabel(name(option))
        }
        .scaleEffect(model.open ? 1 : 0.08)
        .opacity(model.open ? 1 : 0)
        .offset(model.open ? offset(DropRing.degrees(option, in: model.options), DropRing.bubbles) : model.origin)
    }

    private func choice(_ index: Int, _ name: String) -> some View {
        let option = model.target?.option ?? .convert, on = model.target == .choice(option, index)
        return bubble(68, on: on, aimed: on, fill: CompanionTone.action.color) {
            Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? .black : .white)
                .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 3)
        }
        .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
        .offset(offset(DropRing.degrees(option, in: model.options, choice: index, of: model.choices.count), (DropRing.choicesFrom + DropRing.choicesTo) / 2))
    }

    /// `aimed`: letting go does this one. It grows inside a turning dashed ring, and pulses once dropped on.
    private func bubble(_ size: CGFloat, on: Bool, aimed: Bool, fill: Color, @ViewBuilder label: () -> some View) -> some View {
        ZStack {
            ZStack { Color(hex: 0x1B1C1F); DotGrid(color: .white.opacity(0.3)).frame(width: size * 2, height: size * 2).scaleEffect(0.5) }
                .frame(width: size, height: size)
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
            Circle().fill(fill).opacity(on ? 1 : 0)
            Circle().strokeBorder(on ? fill : azure.opacity(0.7), lineWidth: 1.5)
            label()
            if aimed {
                // By the clock, so the ring and its see-through copy turn as one.
                TimelineView(.animation(paused: reduceMotion)) { time in
                    Circle().stroke(fill, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                        .rotationEffect(.degrees(reduceMotion ? 0 : (time.date.timeIntervalSinceReferenceDate * 30).truncatingRemainder(dividingBy: 360)))
                }
                .padding(-5)
                Circle().stroke(fill, lineWidth: 3)
                    .scaleEffect(model.dropped && !reduceMotion ? 1.4 : 1)
                    .opacity(model.dropped ? 0 : 1)
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(aimed ? 1.08 : 1)
    }

    /// The companion itself, gliding here from where it was, and its own pill under it. Closing, the real
    /// one takes over on the spot and flies home (`OverlayController.setRingOpen`).
    private var middle: some View {
        CompanionTriangle(tone: tone, pulsing: false)
            .overlay {
                TinyPill(text: words, tone: tone, singleLine: true).fixedSize().offset(y: 27)
                    .scaleEffect(model.open ? 1 : 0.3)
                    .opacity(model.open ? 1 : 0)
            }
            .animation(nil) { $0.opacity(model.open ? 1 : 0) }
            .offset(model.open ? .zero : model.origin)
    }

    /// "Zip 3 files": what letting go here does.
    private var words: String {
        let what = model.count == 1 ? "" : " \(model.count) files"
        switch model.target {
        case nil: return "Let go to cancel"  // outside the ring
        case .option(.shelf): return model.count == 1 ? "Inventory" : "\(model.count) files to Inventory"
        case .option(.ask): return "Ask in Lookup"
        case .option(.moveTo): return "Move\(what) to…"
        case .choice(.shrink, let index): return "Shrink to \(model.choices.indices.contains(index) ? model.choices[index] : "")"
        case .option(.convert): return "Convert to \(model.choices.first ?? "")"
        case .option(let option): return name(option) + what
        case .choice(.moveTo, let index): return index < model.places.count ? "To \(model.choices[index])" : "Choose a folder"
        case .choice(let option, let index): return "\(name(option)) to \(model.choices.indices.contains(index) ? model.choices[index] : "")"
        }
    }

    private var isArchive: Bool { !model.drag.kinds.isEmpty && model.drag.kinds.allSatisfy { $0 == .archive } }

    private func name(_ option: DropRing.Option) -> String {
        switch option {
        case .shelf: "Shelf"
        case .airDrop: "AirDrop"
        case .copy: "Copy"
        case .moveTo: "Move to"
        case .zip: isArchive ? "Extract" : "Zip"
        case .shrink: "Shrink"
        case .convert: "Convert"
        case .copyText: "Copy text"
        case .ask: "Ask"
        }
    }

    private func symbol(_ option: DropRing.Option) -> String {
        switch option {
        case .shelf: "tray.and.arrow.down"
        case .airDrop: "dot.radiowaves.left.and.right"
        case .copy: "doc.on.doc"
        case .moveTo: "folder"
        case .zip: isArchive ? "shippingbox" : "archivebox"
        case .shrink: "arrow.down.right.and.arrow.up.left"
        case .convert: "arrow.triangle.2.circlepath"
        case .copyText: "text.viewfinder"
        case .ask: "bubble.left"
        }
    }

    private func offset(_ degrees: Double, _ reach: Double) -> CGSize {
        CGSize(width: sin(degrees * .pi / 180) * reach, height: -cos(degrees * .pi / 180) * reach)
    }
}
