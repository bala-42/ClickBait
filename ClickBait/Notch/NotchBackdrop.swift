import AppKit
import ClickBaitCore
import SwiftUI

/// Behind the open notch (user's ask, 2026-12-25): the top of the screen goes dark (`BackdropView`)
/// and the cards and pages float on it. A click-through window just behind the notch's, as `NotchGlow`.
@MainActor
final class NotchBackdrop {
    /// Below what's open.
    static let reach: CGFloat = 90
    private var panel: NSPanel?
    private var shown = false

    func update(shown: Bool, behind notch: NSWindow?, under height: CGFloat) {
        if shown, let notch, let screen = notch.screen?.frame {
            let panel = self.panel ?? Self.makePanel()
            self.panel = panel
            let depth = height + Self.reach
            let frame = CGRect(x: screen.minX, y: screen.maxY - depth, width: screen.width, height: depth)
            if panel.frame != frame {
                panel.contentView = NSHostingView(rootView: BackdropView(depth: depth).frame(width: screen.width, height: depth).clipped())
                panel.setFrame(frame, display: true)
            }
            if !panel.isVisible { panel.orderFrontRegardless() }
            panel.order(.below, relativeTo: notch.windowNumber)
        }
        let shown = shown && notch != nil
        guard shown != self.shown else { return }
        self.shown = shown
        // Faded out, left on screen, as the bubbles.
        NSAnimationContext.runAnimationGroup { context in
            // With the panel and its cards, in and out.
            context.duration = NotchPanel.foldTime
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel?.animator().alphaValue = shown ? 1 : 0
        }
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.level = WindowLayers.notch
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.sharingType = .none  // never in screenshots, as the notch
        return panel
    }
}

/// Half an ellipse hanging from the screen's top edge: black there, thinning along the curve, the
/// screen still showing through so the notch's own panel stands out. The look is HeyClicky's
/// (user's ask, 2026-12-25); drawn afresh.
struct BackdropView: View {
    /// How far down it reaches in the middle.
    let depth: CGFloat
    static let width: CGFloat = 1900

    var body: some View {
        fall([(0.85, 0), (0.82, 0.4), (0.7, 0.64), (0.4, 0.82), (0.12, 0.93), (0, 1)])
        .frame(width: Self.width, height: depth)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Black by how far out along the ellipse, whose middle is on the top edge.
    private func fall(_ stops: [(opacity: Double, at: Double)]) -> some View {
        EllipticalGradient(stops: stops.map { .init(color: .black.opacity($0.opacity), location: $0.at) },
                           center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: Self.width, height: depth * 2)
            .offset(y: -depth / 2)
            .frame(width: Self.width, height: depth)
            .clipped()
    }
}
