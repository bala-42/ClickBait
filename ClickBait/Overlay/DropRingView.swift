import ClickBaitCore
import SwiftUI

/// The ring's look (user's choice, 2026-12-26): the notch's dotted panel bent into a circle, one
/// flat dark grey (no gradient), azure as the companion is; the option under the pointer fills with its action's
/// colour, Shamrock for files, and the companion in the middle turns with it.
struct DropRingView: View {
    let model: DropRingController.Model

    private var tone: CompanionTone { model.target == nil || model.target?.option == .ask ? .idle : .action }
    /// Degrees each option has.
    private var span: Double { 360 / Double(model.options.count) }
    private var azure: Color { CompanionTone.idle.color }

    var body: some View {
        let edge = DropRing.edge
        ZStack {
            ZStack { Color(hex: 0x1B1C1F); DotGrid(color: .white.opacity(0.22)) }
                .frame(width: edge * 2, height: edge * 2)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(azure.opacity(0.7), lineWidth: 1.5))
                .shadow(color: tone.color.opacity(0.55), radius: 12)
            Path { path in
                for index in model.options.indices {
                    let angle = Angle.degrees((Double(index) + 0.5) * span - 90).radians
                    path.move(to: spot(angle, DropRing.centre))
                    path.addLine(to: spot(angle, edge))
                }
            }
            .stroke(azure.opacity(0.35), lineWidth: 1)
            ForEach(model.options, id: \.rawValue, content: segment)
            ForEach(Array(model.choices.enumerated()), id: \.offset) { index, name in choice(index, name) }
            middle
            Circle().trim(from: 0, to: model.dropped ? 1 : 0)
                .stroke(tone.color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: edge * 2, height: edge * 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scaleEffect(model.open ? 1 : 0.08)
        .opacity(model.open ? 1 : 0)
    }

    private func segment(_ option: DropRing.Option) -> some View {
        let on = model.target?.option == option, degrees = DropRing.degrees(option, in: model.options)
        let fill = option == .ask ? azure : CompanionTone.action.color
        let ink: Color = on ? .black : azure
        return ZStack {
            Wedge(middle: degrees, span: span, from: DropRing.centre, to: DropRing.edge).fill(fill).opacity(on ? 1 : 0)
            VStack(spacing: 4) {
                Image(systemName: symbol(option)).font(.system(size: 21, weight: .semibold)).frame(height: 24)
                Text(name(option)).font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? .black : .white)
            }
            .foregroundStyle(ink)
            .offset(offset(degrees, 95))
        }
        .offset(on ? offset(degrees, 4) : .zero)
    }

    private func choice(_ index: Int, _ name: String) -> some View {
        let option = model.target?.option ?? .convert
        let degrees = DropRing.degrees(option, in: model.options, choice: index, of: model.choices.count)
        let on = model.target == .choice(option, index)
        return ZStack {
            Wedge(middle: degrees, span: DropRing.choiceSpan - 1, from: DropRing.choicesFrom, to: DropRing.choicesTo)
                .fill(on ? CompanionTone.action.color : Color(hex: 0x1C1D20))
                .overlay(Wedge(middle: degrees, span: DropRing.choiceSpan - 1, from: DropRing.choicesFrom, to: DropRing.choicesTo).stroke(azure.opacity(0.6), lineWidth: 1))
            Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? .black : .white)
                .offset(offset(degrees, (DropRing.choicesFrom + DropRing.choicesTo) / 2))
        }
        .transition(.opacity)
    }

    private var middle: some View {
        ZStack {
            Circle().fill(Color(hex: 0x0B0B0D))
            Circle().fill(CompanionTone.action.color).opacity(model.target?.option == .shelf ? 0.28 : 0)
            Circle().strokeBorder(tone.color.opacity(0.8), lineWidth: 1.5)
            VStack(spacing: 5) {
                CompanionTriangle(tone: tone, pulsing: false, glowRadius: 5).frame(width: 20, height: 20)
                Text(words).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 7)
        }
        .frame(width: DropRing.centre * 2 - 6, height: DropRing.centre * 2 - 6)
    }

    /// "Zip 3 files": what letting go here does.
    private var words: String {
        let what = model.count == 1 ? "" : " \(model.count) files"
        switch model.target {
        case nil: return "Pick one"
        case .option(.shelf): return model.count == 1 ? "Inventory" : "\(model.count) files to Inventory"
        case .option(.moveTo): return "Move\(what) to…"
        case .choice(.shrink, let index): return "Shrink to \(model.choices.indices.contains(index) ? model.choices[index] : "")"
        case .option(.convert): return "Convert to \(model.choices.first ?? "")"
        case .option(let option): return name(option) + what
        case .choice(.moveTo, let index): return index < DropRingController.places.count ? "Move to \(model.choices[index])" : "Choose a folder"
        case .choice(let option, let index): return "\(name(option)) to \(model.choices.indices.contains(index) ? model.choices[index] : "")"
        }
    }

    private var isArchive: Bool { !model.kinds.isEmpty && model.kinds.allSatisfy { $0 == .archive } }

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

    private func spot(_ angle: Double, _ reach: Double) -> CGPoint {
        let middle = DropRing.choicesTo + 15
        return CGPoint(x: middle + cos(angle) * reach, y: middle + sin(angle) * reach)
    }
}

/// A piece of a ring, `middle` degrees clockwise from the top.
private struct Wedge: Shape {
    let middle: Double, span: Double, from: Double, to: Double

    func path(in rect: CGRect) -> Path {
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        let start = Angle.degrees(middle - 90 - span / 2), end = Angle.degrees(middle - 90 + span / 2)
        var path = Path()
        path.addArc(center: centre, radius: to, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: centre, radius: from, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}
