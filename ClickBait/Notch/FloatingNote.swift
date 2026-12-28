import AppKit
import SwiftUI

/// Inventory's note in a small window over everything, full-screen apps too (a tool in Toolbox;
/// user's ask, 2026-12-25). The same text: either one edits it.
@MainActor @Observable
final class FloatingNote {
    static let shared = FloatingNote()
    private(set) var shown = false
    @ObservationIgnored private var panel: NSPanel?

    func toggle(_ note: NotchController.Note) {
        if shown { return hide() }
        let panel = self.panel ?? Self.makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: FloatingNoteView(note: note) { [weak self] in self?.hide() })
        // Where it was left, unless that display is gone.
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }), let room = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: room.maxX - panel.frame.width - 24, y: room.maxY - panel.frame.height - 24))
        }
        panel.makeKeyAndOrderFront(nil)
        shown = true
    }

    private func hide() {
        panel?.orderOut(nil)
        panel?.contentView = nil  // its text view lets go of the note
        shown = false
    }

    private static func makePanel() -> NSPanel {
        let panel = NotePanel(contentRect: CGRect(x: -10000, y: 0, width: 280, height: 240),
                              styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.sharingType = .none  // never in screenshots or screen sharing, as the notch
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.minSize = CGSize(width: 200, height: 140)
        panel.setFrameAutosaveName("FloatingNote")
        return panel
    }

    private final class NotePanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }
}

struct FloatingNoteView: View {
    let note: NotchController.Note
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "note.text").font(.system(size: 13, weight: .semibold))
                Text("Note").font(.system(size: 13, weight: .bold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .heavy)).frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(PlayerPressStyle())
                .accessibilityLabel("Hide the note")
            }
            .padding(.leading, 12).padding(.trailing, 4)
            .frame(height: 28)
            .background(Color(hex: 0xF3D650))
            NoteTextView(note: note) { _ in }.padding(.top, 4)
        }
        .foregroundStyle(Paper.ink)
        // A Post-it's yellow with the cards' grain, over the strip too (user's ask, 2026-12-29).
        .background(Color(hex: 0xFCEB7C))
        .overlay {
            // Tiled: the note can be made larger than the grain's sheet.
            if let sheet = PaperGrain.sheet { Image(decorative: sheet, scale: 2).resizable(resizingMode: .tile).allowsHitTesting(false) }
        }
        .environment(\.colorScheme, .light)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
