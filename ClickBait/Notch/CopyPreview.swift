import ClickBaitCore
import QuickLookThumbnailing
import SwiftUI

/// Clipboard's items, larger: the companion itself turns into the one the pointer rests on, and back
/// (user's asks, 2026-12-28). Clicks go through it, and it's never in screenshots.
@MainActor
final class CopyPreview {
    static let shared = CopyPreview()
    /// Set by the app delegate.
    weak var overlay: OverlayController?
    private var current: UUID?
    private var loading: Task<Void, Never>?
    private var leaving: Task<Void, Never>?
    private var folding: Task<Void, Never>?
    /// The companion is the card just now: whatever happens, `finish` brings it back.
    private var away = false
    private var panel: NSPanel?
    private let morph = CopyMorph()
    private var lastPoint = CGPoint.zero
    /// Round the card, for the spring's last bit.
    private static let margin: CGFloat = 16

    /// The pointer is on `entry`'s row, called as it moves.
    func point(at entry: ClipboardHistory.Entry) {
        lastPoint = NSEvent.mouseLocation
        guard entry.id != current else { return place() }
        guard entry.isWorthPreviewing, overlay?.looksBusy == false else { return fold() }
        leaving?.cancel()
        loading?.cancel()
        current = entry.id
        loading = Task {
            try? await Task.sleep(for: .milliseconds(morph.isOpen ? 60 : 300))  // not in passing
            guard !Task.isCancelled else { return }
            let most = Self.most(on: Self.screen(at: lastPoint))
            let image = await Self.image(of: entry, most: most)
            guard !Task.isCancelled else { return }
            await show(CopyPreviewCard(entry: entry, image: image, most: most))
            // Nothing says so when the notch folds up under the pointer, or a question is asked.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                let mouse = NSEvent.mouseLocation
                if !Task.isCancelled, hypot(mouse.x - lastPoint.x, mouse.y - lastPoint.y) > 40 || overlay?.looksBusy == true { return fold() }
            }
        }
    }

    /// Off that row, or the row is gone. A moment's grace: the next row may be a few points away.
    func leave(_ id: UUID) {
        guard id == current else { return }
        leaving?.cancel()
        leaving = Task {
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { fold() }
        }
    }

    private func show(_ card: CopyPreviewCard) async {
        folding?.cancel()
        let view = NSHostingView(rootView: CopyMorphView(card: card, morph: morph).padding(Self.margin))
        let panel = self.panel ?? OverlayController.makePanel(frame: .zero)
        self.panel = panel
        panel.animationBehavior = .none
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        place()
        panel.orderFrontRegardless()
        guard !morph.isOpen else { return }
        // Drawn once at the companion's size, so it grows out of it.
        try? await Task.sleep(for: .milliseconds(30))
        guard !Task.isCancelled else { return finish() }
        away = true
        overlay?.setRingOpen(true)
        withAnimation(Self.motion) { morph.isOpen = true }
    }

    /// Back into the companion, which flies to the pointer from there.
    private func fold() {
        loading?.cancel()
        leaving?.cancel()
        current = nil
        guard morph.isOpen else { return }
        withAnimation(Self.motion) { morph.isOpen = false }
        folding = Task {
            try? await Task.sleep(for: .milliseconds(Self.motion == nil ? 0 : 260))
            if !Task.isCancelled { finish() }  // else on another one already
        }
    }

    private func finish() {
        panel?.orderOut(nil)
        guard away else { return }
        away = false
        overlay?.setRingOpen(false, from: middle)
    }

    private static var motion: Animation? { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Look.Motion.reveal }

    /// The triangle's middle in the card, on the screen.
    private var middle: CGPoint? {
        guard let card = panel?.frame.insetBy(dx: Self.margin, dy: Self.margin) else { return nil }
        return CGPoint(x: card.minX + morph.origin.x * card.width, y: card.maxY - morph.origin.y * card.height)
    }

    private static func screen(at point: CGPoint) -> CGRect {
        (NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main)?.frame ?? .zero
    }

    /// Where the companion is, below and right of the pointer; at the screen's edge it slides along it.
    private func place() {
        guard let panel else { return }
        let mouse = lastPoint, size = panel.frame.insetBy(dx: Self.margin, dy: Self.margin).size
        let card = Self.place(size, at: mouse, on: Self.screen(at: mouse))
        let companion = CGPoint(x: mouse.x + 35, y: mouse.y - 25)
        morph.origin = UnitPoint(x: min(max((companion.x - card.minX) / max(size.width, 1), 0), 1),
                                 y: min(max((card.maxY - companion.y) / max(size.height, 1), 0), 1))
        panel.setFrameOrigin(CGPoint(x: card.minX - Self.margin, y: card.minY - Self.margin))
    }

    static func place(_ size: CGSize, at mouse: CGPoint, on screen: CGRect) -> CGRect {
        let x = max(min(mouse.x + 24, screen.maxX - 8 - size.width), screen.minX + 8)
        let top = min(max(mouse.y - 14, screen.minY + 8 + size.height), screen.maxY - 8)
        return CGRect(x: x, y: top - size.height, width: size.width, height: size.height)
    }

    /// The most room a picture gets: not far off half the screen each way.
    static func most(on screen: CGRect) -> CGSize { CGSize(width: screen.width * 0.45, height: screen.height * 0.5) }

    /// The copied picture, or what Quick Look shows of a copied file.
    private static func image(of entry: ClipboardHistory.Entry, most: CGSize) async -> NSImage? {
        if entry.picture != nil { return ClipboardHistory.shared.image(of: entry) }
        guard let path = entry.files.first else { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: most,
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}

@MainActor @Observable
final class CopyMorph {
    var isOpen = false
    /// Where in the card the companion is.
    var origin = UnitPoint.topLeading
}

/// The card, or the companion's size and colour where the companion is.
private struct CopyMorphView: View {
    let card: CopyPreviewCard
    let morph: CopyMorph

    var body: some View {
        card
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CompanionTone.idle.color).opacity(morph.isOpen ? 0 : 1) }
            .scaleEffect(morph.isOpen ? 1 : 0.03, anchor: morph.origin)
    }
}

extension ClipboardHistory.Entry {
    /// Short words are all in the row already.
    var isWorthPreviewing: Bool {
        picture != nil || !files.isEmpty || (text.map { $0.count > 45 || $0.contains("\n") } ?? false)
    }
}

struct CopyPreviewCard: View {
    let entry: ClipboardHistory.Entry
    let image: NSImage?
    /// The most room for the picture.
    let most: CGSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            if let image {
                let size = Self.size(of: image.size, most: most)
                Image(nsImage: image).resizable().interpolation(.high).frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            if !entry.files.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(entry.files.prefix(8), id: \.self) { path in
                        Text((path as NSString).lastPathComponent).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 480, alignment: .leading)
                    }
                }
            } else if image == nil, let text = entry.text {
                Text(text).font(.system(size: 13)).lineLimit(16).frame(width: 360, alignment: .leading)
            }
            Text(about).font(.system(size: 12)).foregroundStyle(Paper.soft).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: 480, alignment: .leading)
        }
        .fixedSize()
        .foregroundStyle(Paper.ink)
        .padding(12)
        .background {
            Paper.warm
            // Tiled: a tall one is taller than the grain's sheet.
            if let sheet = PaperGrain.paleSheet { Image(decorative: sheet, scale: 2).resizable(resizingMode: .tile) }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color(hex: 0x17181B), lineWidth: 1))
        .environment(\.colorScheme, .light)
        .accessibilityHidden(true)  // the row says it
    }

    private var about: String {
        let when = entry.at.formatted(.relative(presentation: .named))
        if let path = entry.files.first {
            let folder = ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
            return entry.files.count > 8 ? "and \(entry.files.count - 8) more, \(when)" : "\(folder), \(when)"
        }
        if let pixels = image?.representations.first { return "\(pixels.pixelsWide) × \(pixels.pixelsHigh), \(when)" }
        return "\((entry.text ?? "").count >= 2000 ? "the first 2,000" : (entry.text ?? "").count.formatted()) characters, \(when)"
    }

    /// Its own size on the screen, or as large as fits: a small one looks small, a screenshot can be read.
    static func size(of picture: CGSize, most: CGSize) -> CGSize {
        guard picture.width > 0, picture.height > 0 else { return .zero }
        let scale = min(1, most.width / picture.width, most.height / picture.height)
        return CGSize(width: max(1, (picture.width * scale).rounded()), height: max(1, (picture.height * scale).rounded()))
    }
}
