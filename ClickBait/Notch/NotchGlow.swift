import AppKit
import SwiftUI

/// A light from behind the folded notch (user's asks, 2026-11-04: "coming from behind the notch", not
/// filling it): a click-through window just behind the notch's, a little larger, where a soft
/// blurred shape the notch's size glows and pulses — the black notch in front, the colour spilling
/// out around it onto the screen. Ruby while the timer's alarm rings; sea-glass teal for a moment
/// when a Pomodoro phase ends. Open, the light is behind the card instead (`Backlight` in `OpenNotch`).
@MainActor
final class NotchGlow {
    static let ruby = Color(hex: 0xE0115F)
    static let calm = Color(hex: 0x5FC9B8)

    private var panel: NSPanel?
    private var lit: (color: Color, shape: CGRect)?

    /// Behind `notch`, around its black `shape` (its window can be larger, ready to open).
    func light(_ color: Color, behind notch: NSWindow, at shape: CGRect) {
        let reach = Backlight.reach, panel = self.panel ?? Self.makePanel()
        self.panel = panel
        if lit?.color != color || lit?.shape != shape {
            lit = (color, shape)
            let view = Backlight(color: color, size: shape.size, corner: 14).padding([.horizontal, .bottom], reach)
            panel.contentView = NSHostingView(rootView: view)
            panel.setFrame(CGRect(x: shape.minX - reach, y: shape.minY - reach, width: shape.width + 2 * reach, height: shape.height + reach), display: true)
        }
        guard !AppDelegate.isHostingTests else { return }
        panel.alphaValue = 1
        if !panel.isVisible { panel.orderFrontRegardless() }
        panel.order(.below, relativeTo: notch.windowNumber)
    }

    /// Faded out, left on screen (as the notch's bubbles: one brought back over a full-screen
    /// app stayed hidden there).
    func dim() {
        lit = nil
        panel?.alphaValue = 0
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = WindowLayers.notch
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.sharingType = .none  // never in screenshots, as the notch
        return panel
    }
}

/// Light round a shape `size` big, pulsing; steady with Reduce Motion. A shadow, not a blur: renders leave blurs out.
struct Backlight: View {
    let color: Color
    let size: CGSize
    let corner: CGFloat
    /// How far the light reaches past the shape.
    static let reach: CGFloat = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = false

    var body: some View {
        RoundedRectangle(cornerRadius: corner)
            .fill(color)
            .frame(width: size.width, height: size.height)
            // Bright at the edge, then fading as far as it reaches.
            .shadow(color: color, radius: Self.reach / 4)
            .shadow(color: color, radius: Self.reach / 2)
            .opacity(bright ? 0.95 : 0.55)
            .allowsHitTesting(false)
            .onAppear {
                guard !reduceMotion else { bright = true; return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { bright = true }
            }
    }
}
