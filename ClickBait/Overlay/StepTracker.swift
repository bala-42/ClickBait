import AppKit
import ClickBaitCore
import SwiftUI

/// A walkthrough's steps on a small lavender cutting mat just under the notch's handle (user's ask,
/// 2026-12-25; the idea of a quiet step row is from Narayan's Clicky study, the design and code are
/// Deckhand's own). Ticks as steps are done, a red cross and a shake for a wrong click; the pointer
/// on it shows the step in words and Stop. Out of the way while the notch is open or it would cover
/// what the companion points at.
@MainActor @Observable
final class StepTracker {
    struct Steps: Equatable {
        var titles: [String]
        /// The step they're on; past the last: all done.
        var index: Int
        var missed = false
        /// What the companion points at (Quartz).
        var target: Rect?
        var done: Bool { index >= titles.count }
    }

    private(set) var steps: Steps?
    @ObservationIgnored private let ring = TargetRing()
    /// Over the thing to click: hidden for that step.
    private(set) var inTheWay = false
    @ObservationIgnored var onStop: () -> Void = {}
    /// The notch is open (set by the app delegate).
    @ObservationIgnored var notchOpen: () -> Bool = { false }
    @ObservationIgnored private var panel: NSPanel?
    static let size = CGSize(width: 420, height: 150)
    static let row: CGFloat = 30

    func close() {
        steps = nil
        ring.show(nil)
        panel?.close()
        panel = nil
    }

    func show(_ now: Steps?) {
        ring.show(now.flatMap { $0.done ? nil : $0.target })
        guard let now else {
            steps = nil  // it goes back up, then its window goes
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.6))
                if self?.steps == nil { self?.panel?.orderOut(nil) }
            }
            return
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        let primary = NSScreen.screens.first?.frame.height ?? 0
        let target = now.target.map { CGRect(x: $0.x, y: primary - $0.y - $0.height, width: $0.width, height: $0.height) }
        let spot = target.map { CGPoint(x: $0.midX, y: $0.midY) } ?? NSEvent.mouseLocation
        if steps == nil || target != nil, let screen = NSScreen.screens.first(where: { NSMouseInRect(spot, $0.frame, false) }) {
            let top = screen.frame.maxY - max(screen.safeAreaInsets.top, NotchPanel.handleSize.height) - 4
            let frame = CGRect(x: screen.frame.midX - Self.size.width / 2, y: top - Self.size.height, width: Self.size.width, height: Self.size.height)
            if panel.frame != frame { panel.setFrame(frame, display: true) }
        }
        let width = StepTrackerView.width(now.titles.count)
        let row = CGRect(x: panel.frame.midX - width / 2, y: panel.frame.maxY - Self.row, width: width, height: Self.row)
        inTheWay = target?.intersects(row.insetBy(dx: -6, dy: -6)) ?? false
        steps = now
        panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let panel = OverlayController.makePanel(frame: CGRect(origin: .zero, size: Self.size))
        panel.ignoresMouseEvents = false
        panel.level = WindowLayers.dock
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = FirstClickView(rootView: StepTrackerView(tracker: self))
        return panel
    }

    private final class FirstClickView: NSHostingView<StepTrackerView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

/// A lavender ring round exactly what to click, so it's never a guess which item the companion
/// means (user's report, 2026-12-26: "not at all precise enough"). Clicks go through it.
@MainActor
final class TargetRing {
    static let gap: CGFloat = 3, glow: CGFloat = 8
    private var panel: NSPanel?
    private(set) var frame: CGRect?

    /// `target` in Quartz points; nil takes the ring away.
    func show(_ target: Rect?) {
        guard let target, target.width > 1, target.height > 1, let primary = NSScreen.screens.first?.frame.height else {
            panel?.orderOut(nil)
            frame = nil
            return
        }
        let edge = -(Self.gap + Self.glow)
        let now = CGRect(x: target.x, y: primary - target.y - target.height, width: target.width, height: target.height).insetBy(dx: edge, dy: edge)
        guard now != frame else { return }
        frame = now
        let panel = panel ?? OverlayController.makePanel(frame: now)
        if self.panel == nil { panel.contentView = NSHostingView(rootView: TargetRingView()) }
        self.panel = panel
        panel.setFrame(now, display: true)
        panel.orderFrontRegardless()
    }
}

struct TargetRingView: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous), tone = CompanionTone.tutorial.color
        shape.strokeBorder(tone, lineWidth: 2.5)
            .shadow(color: tone.opacity(0.9), radius: 4)
            .padding(TargetRing.glow)
            .accessibilityHidden(true)
    }
}

struct StepTrackerView: View {
    let tracker: StepTracker
    /// Drawn with its words out (pictures).
    var opened = false
    @State private var hovering = false
    @State private var shakes = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let mark: CGFloat = 20
    private static let gap: CGFloat = 14
    private static let tone = CompanionTone.tutorial.color

    static func width(_ count: Int) -> CGFloat { max(CGFloat(count) * mark + CGFloat(max(count - 1, 0)) * gap + 24, 96) }

    var body: some View {
        let steps = tracker.steps, shown = steps != nil && !tracker.inTheWay && !tracker.notchOpen()
        ZStack(alignment: .top) {
            if shown, let steps {
                mat(steps)
                    .keyframeAnimator(initialValue: 0.0, trigger: shakes) { view, x in view.offset(x: x) } keyframes: { _ in
                        for x in [-6.0, 6, -4, 4, 0] { LinearKeyframe(x, duration: 0.07) }
                    }
                    .onHover { hovering = $0 }
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(width: StepTracker.size.width, height: StepTracker.size.height, alignment: .top)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.82), value: shown)
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.85), value: hovering)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: steps)
        .onChange(of: steps?.missed) { _, now in if now == true, !reduceMotion { shakes += 1 } }
        .onChange(of: shown) { _, now in if !now { hovering = false } }
        .environment(\.colorScheme, .dark)
    }

    private func mat(_ steps: StepTracker.Steps) -> some View {
        let words = (hovering || opened) && !steps.done
        let shape = RoundedRectangle(cornerRadius: words ? 16 : StepTracker.row / 2, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            Group {
                if steps.done { Text("all done!").font(Paper.hand(17)).foregroundStyle(Self.tone) } else { row(steps) }
            }
            .frame(maxWidth: .infinity).frame(height: StepTracker.row)
            if words {
                Text("Step \(steps.index + 1) of \(steps.titles.count)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Paper.soft)
                HStack(alignment: .bottom, spacing: 12) {
                    Text(steps.titles[steps.index]).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Stop", action: tracker.onStop).buttonStyle(PaperButtonStyle())
                }
            }
        }
        .foregroundStyle(Paper.ink)
        .padding(.horizontal, 12)
        .padding(.bottom, words ? 12 : 0)
        .frame(width: words ? max(300, Self.width(steps.titles.count)) : Self.width(steps.titles.count))
        .background { CuttingMat(tone: Self.tone, ruled: false).clipShape(shape) }
        .overlay(shape.strokeBorder(Self.tone.opacity(0.7), lineWidth: 1))
        .contentShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(steps.done ? "Walkthrough done" : "Step \(steps.index + 1) of \(steps.titles.count): \(steps.titles[steps.index])")
    }

    /// The numbered marks, the cut between them made as each step is done.
    private func row(_ steps: StepTracker.Steps) -> some View {
        HStack(spacing: 0) {
            ForEach(steps.titles.indices, id: \.self) { place in
                if place > 0 {
                    Path { $0.move(to: CGPoint(x: 1, y: 1)); $0.addLine(to: CGPoint(x: Self.gap - 1, y: 1)) }
                        .stroke(Self.tone.opacity(place <= steps.index ? 1 : 0.45), style: StrokeStyle(lineWidth: 1.5, dash: place <= steps.index ? [] : [3, 3]))
                        .frame(width: Self.gap, height: 2)
                }
                mark(place, steps).frame(width: Self.mark, height: Self.mark)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func mark(_ place: Int, _ steps: StepTracker.Steps) -> some View {
        if place < steps.index {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Self.tone)
        } else if place > steps.index {
            Text("\(place + 1)").font(Paper.hand(15)).foregroundStyle(Paper.soft)
        } else if steps.missed {
            Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                .frame(width: Self.mark, height: Self.mark).background(CompanionTone.capture.color, in: Circle())
        } else {
            Text("\(place + 1)").font(Paper.hand(15)).foregroundStyle(Color(hex: 0x141518))
                .frame(width: Self.mark, height: Self.mark).background(Self.tone, in: Circle())
        }
    }
}
