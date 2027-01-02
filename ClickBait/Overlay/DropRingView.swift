import ClickBaitCore
import SwiftUI

/// The ring's look (user's choice, 2026-12-26, after Outpost): bubbles round an open middle, each the
/// teleprompter's cream paper (user's ask, 2026-12-27) with only a symbol, and a thin line round it in the
/// symbol's shade, no shadow (user's ask, 2026-12-28). The one under the pointer fills
/// with its action's colour, Shamrock for files and orange for Ask; the pill in the middle names it.
struct DropRingView: View {
    let model: DropRingController.Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tone: CompanionTone { model.target.map { tone($0.option) } ?? .idle }
    /// Ask is the orange of the thinking it starts (user's ask, 2026-12-26).
    private func tone(_ option: DropRing.Option) -> CompanionTone { option == .ask ? .processing : .action }
    private static let grown: CGFloat = 1.08
    private func choiceName(_ index: Int) -> String { model.choices.indices.contains(index) ? model.choices[index].lowercased() : "" }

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
        let on = model.target?.option == option, ink = on || model.target == nil ? 1 : 0.6
        return bubble(60, on: on, aimed: model.target == .option(option), fill: tone(option).color, ink: ink) {
            Image(systemName: symbol(option)).font(.system(size: 25, weight: .semibold))
                .foregroundStyle(.black)
                .opacity(ink)
                .accessibilityLabel(name(option))
        }
        .scaleEffect(model.open ? 1 : 0.08)
        .opacity(model.open ? 1 : 0)
        .offset(model.open ? offset(DropRing.degrees(option, in: model.options), DropRing.bubbles(model.options.count)) : model.origin)
    }

    private func choice(_ index: Int, _ name: String) -> some View {
        let option = model.target?.option ?? .convert, on = model.target == .choice(option, index)
        return bubble(72, on: on, aimed: on, fill: CompanionTone.action.color) {
            // The pill's size and small letters (user's ask, 2026-12-27), whatever its bubble does.
            Text(name.lowercased()).font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
                .lineLimit(2).multilineTextAlignment(.center).padding(.horizontal, 1)
                .scaleEffect(on ? 1 / Self.grown : 1)
        }
        .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
        .offset(offset(DropRing.degrees(option, in: model.options, choice: index, of: model.choices.count), DropRing.choices(model.options.count)))
    }

    /// `aimed`: letting go does this one. It grows inside a solid ring, and pulses once dropped on.
    private func bubble(_ size: CGFloat, on: Bool, aimed: Bool, fill: Color, ink: Double = 1, @ViewBuilder label: () -> some View) -> some View {
        ZStack {
            Circle().fill(MoodyLook.cream)
            Circle().fill(fill).opacity(on ? 1 : 0)
            Circle().strokeBorder(.black, lineWidth: 1.5).opacity(aimed ? 0 : ink)
            label()
            if aimed {
                Circle().stroke(fill, lineWidth: 2).padding(-5)
                Circle().stroke(fill, lineWidth: 3)
                    .scaleEffect(model.dropped && !reduceMotion ? 1.4 : 1)
                    .opacity(model.dropped ? 0 : 1)
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(aimed ? Self.grown : 1)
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
        case .choice(.shrink, let index): return "Shrink to \(choiceName(index))"
        // A format is named once it's moved onto (user's ask, 2027-01-02), or when there's only the one.
        case .option(.convert): return "Convert\(what) to" + (model.choices.count == 1 ? " \(choiceName(0))" : "…")
        case .option(let option): return name(option) + what
        case .choice(.moveTo, let index): return index < model.places.count ? "To \(choiceName(index))" : "Choose a folder"
        case .choice(let option, let index): return "\(name(option)) to \(choiceName(index))"
        }
    }

    private var isArchive: Bool { !model.drag.kinds.isEmpty && model.drag.kinds.allSatisfy { $0 == .archive } }

    private func name(_ option: DropRing.Option) -> String { option.title(archives: isArchive) }
    private func symbol(_ option: DropRing.Option) -> String { option.symbol(archives: isArchive) }

    private func offset(_ degrees: Double, _ reach: Double) -> CGSize {
        CGSize(width: sin(degrees * .pi / 180) * reach, height: -cos(degrees * .pi / 180) * reach)
    }
}

/// The same words and symbols in the ring and on Inventory's Shelf.
extension DropRing.Option {
    func title(archives: Bool) -> String {
        switch self {
        case .shelf: "Shelf"
        case .airDrop: "AirDrop"
        case .copy: "Copy"
        case .moveTo: "Move to"
        case .peek: "Peek"
        case .zip: archives ? "Extract" : "Zip"
        case .shrink: "Shrink"
        case .convert: "Convert"
        case .copyText: "Copy text"
        case .savePage: "Save page"
        case .openLink: "Open link"
        case .openPage: "Open page"
        case .ask: "Ask"
        }
    }

    func symbol(archives: Bool) -> String {
        switch self {
        case .shelf: "tray.and.arrow.down"
        case .airDrop: "dot.radiowaves.left.and.right"
        case .copy: "doc.on.doc"
        case .moveTo: "folder"
        case .peek: "eye"
        case .zip: archives ? "shippingbox" : "archivebox"
        case .shrink: "arrow.down.right.and.arrow.up.left"
        case .convert: "arrow.triangle.2.circlepath"
        case .copyText: "text.viewfinder"
        case .savePage: "arrow.down.doc"
        case .openLink, .openPage: "safari"
        case .ask: "bubble.left"
        }
    }
}
