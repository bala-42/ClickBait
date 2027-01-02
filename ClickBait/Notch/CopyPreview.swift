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
    /// "copied" with a tick, by the companion (set by the app delegate).
    var say: () -> Void = {}
    private(set) var current: UUID?
    /// How long the companion says so, before it turns into the item again.
    static let saying = Duration.seconds(1.5)
    /// Just copied: not shown again while the companion says so, or it would take the pill's place.
    private var justCopied: UUID?
    private var telling: Task<Void, Never>?
    private var loading: Task<Void, Never>?
    private var leaving: Task<Void, Never>?
    private var folding: Task<Void, Never>?
    /// The companion is the card just now: whatever happens, `finish` brings it back.
    private var away = false
    private var panel: NSPanel?
    private let morph = CopyMorph()
    private var lastPoint = CGPoint.zero

    /// The pointer is on `entry`'s row, called as it moves.
    func point(at entry: ClipboardHistory.Entry) {
        lastPoint = NSEvent.mouseLocation
        guard entry.id != current else { return place() }
        guard entry.id != justCopied else { return }
        justCopied = nil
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
        if id == justCopied { justCopied = nil }
        guard id == current else { return }
        leaving?.cancel()
        leaving = Task {
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { fold() }
        }
    }

    /// A click copied it: the companion turns back from its preview, says so, and is the item again
    /// if the pointer is still on it (user's asks, 2026-12-31).
    func copied(_ entry: ClipboardHistory.Entry) {
        fold()
        justCopied = entry.id
        telling?.cancel()
        telling = Task {
            if away { await folding?.value }
            guard !Task.isCancelled else { return }
            say()
            try? await Task.sleep(for: Self.saying)
            guard !Task.isCancelled, justCopied == entry.id else { return }  // it has left
            justCopied = nil
            point(at: entry)  // a resting pointer doesn't say so itself
        }
    }

    private func show(_ card: CopyPreviewCard) async {
        folding?.cancel()
        let size = NSHostingView(rootView: card).fittingSize
        if morph.isOpen {  // from one item to the next: the same card, changing
            withAnimation(Self.motion(Look.Motion.grow)) { (morph.card, morph.size) = (card, size) }
            return place()
        }
        let panel = self.panel ?? Self.makePanel(morph)
        self.panel = panel
        if !away { panel.setFrame(Self.screen(at: lastPoint), display: false) }
        (morph.card, morph.size) = (card, size)
        place(gliding: away)
        panel.orderFrontRegardless()
        // Drawn once as the companion, so it grows out of it.
        try? await Task.sleep(for: .milliseconds(30))
        guard !Task.isCancelled else { return finish() }
        away = true
        overlay?.setRingOpen(true)
        withAnimation(Self.motion(Look.Motion.grow)) { morph.isOpen = true }
    }

    /// Back into the companion, where it belongs by the pointer now.
    private func fold() {
        loading?.cancel()
        leaving?.cancel()
        current = nil
        guard morph.isOpen else { return }
        lastPoint = NSEvent.mouseLocation
        morph.companion = companionSpot
        let motion = Self.motion(Look.Motion.grow)
        withAnimation(motion) { morph.isOpen = false }
        folding = Task {
            try? await Task.sleep(for: .milliseconds(motion == nil ? 0 : 460))  // until it has settled
            if !Task.isCancelled { finish() }  // else on another one already
        }
    }

    private func finish() {
        panel?.orderOut(nil)
        guard away, let panel else { return }
        away = false
        overlay?.setRingOpen(false, from: CGPoint(x: panel.frame.minX + morph.corner.x + morph.companion.x,
                                                  y: panel.frame.maxY - morph.corner.y - morph.companion.y))
    }

    private static func motion(_ animation: Animation) -> Animation? { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : animation }

    /// Over the whole screen, so the card glides inside it: moving a window can't be animated as smoothly.
    private static func makePanel(_ morph: CopyMorph) -> NSPanel {
        let panel = OverlayController.makePanel(frame: .zero)
        panel.animationBehavior = .none
        let view = NSHostingView(rootView: CopyPreviewStage(morph: morph))
        view.sizingOptions = []
        panel.contentView = view
        return panel
    }

    /// The companion's middle by the pointer, from the card's top left corner.
    private var companionSpot: CGPoint {
        guard let frame = panel?.frame else { return .zero }
        return CGPoint(x: lastPoint.x + 35 - frame.minX - morph.corner.x, y: frame.maxY - lastPoint.y + 25 - morph.corner.y)
    }

    private static func screen(at point: CGPoint) -> CGRect {
        (NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main)?.frame ?? .zero
    }

    /// Below and right of the pointer, gliding after it; at the screen's edge it slides along it.
    private func place(gliding: Bool = true) {
        guard let frame = panel?.frame else { return }
        let card = Self.place(morph.size, at: lastPoint, on: frame)
        withAnimation(gliding ? Self.motion(Look.Motion.reveal) : nil) {
            morph.corner = CGPoint(x: card.minX - frame.minX, y: frame.maxY - card.maxY)
        }
        morph.companion = companionSpot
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
        if let file = ClipboardHistory.shared.file(of: entry) {
            // Read off the main thread: a big screenshot held up the first frames.
            let read = await Task.detached { () -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
                return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
            }.value
            guard let size = ClipboardHistory.shared.image(of: entry)?.size else { return nil }
            return read.map { NSImage(cgImage: $0, size: size) }
        }
        guard let path = entry.files.first else { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: most,
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}

@MainActor @Observable
final class CopyMorph {
    var isOpen = false
    var card: CopyPreviewCard?
    var size = CGSize.zero
    /// The card's top left corner, from the screen's.
    var corner = CGPoint.zero
    /// The companion's middle, from that corner.
    var companion = CGPoint.zero
}

private struct CopyPreviewStage: View {
    let morph: CopyMorph

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let card = morph.card {
                CopyMorphView(card: card, open: morph.isOpen ? 1 : 0, size: morph.size, companion: morph.companion)
                    .offset(x: morph.corner.x, y: morph.corner.y)
            }
        }
        .ignoresSafeArea()
    }
}

/// The companion (`open` 0) turning into the card (1), one outline all the way (user's ask, 2026-12-28: "a lot smoother").
struct CopyMorphView: View, Animatable {
    let card: CopyPreviewCard
    var open: CGFloat
    var size: CGSize
    let companion: CGPoint

    nonisolated var animatableData: AnimatablePair<CGFloat, CGSize.AnimatableData> {
        get { AnimatablePair(open, size.animatableData) }
        set { (open, size.animatableData) = (newValue.first, newValue.second) }
    }

    var body: some View {
        let open = min(max(open, 0), 1), side = CompanionTriangle.size
        let mix = { (from: CGFloat, to: CGFloat) in from + (to - from) * open }
        let rect = CGRect(x: mix(companion.x - side / 2, 0), y: mix(companion.y - side / 2, 0), width: mix(side, size.width), height: mix(side, size.height))
        let outline = CopyOutline(rect: rect, open: open), shown = Self.ramp(open, 0.08, 0.5)
        ZStack(alignment: .topLeading) {
            // Its glow, drawn once: blurring it again each frame would stall.
            CompanionTriangle(tone: .idle, pulsing: false).position(x: rect.midX, y: rect.midY).opacity(1 - Self.ramp(open, 0, 0.2))
            outline.fill(Paper.warm)
            ZStack(alignment: .topLeading) {
                // Tiled: a tall one is taller than the grain's sheet.
                if let sheet = PaperGrain.paleSheet { Image(decorative: sheet, scale: 2).resizable(resizingMode: .tile) }
                ZStack(alignment: .topLeading) { card.id(card.entry.id).transition(.opacity) }
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
                    .scaleEffect(max(rect.width / max(size.width, 1), rect.height / max(size.height, 1)))
                    .position(x: rect.midX, y: rect.midY)
            }
            .clipShape(outline)
            outline.fill(CompanionTone.idle.color).opacity(1 - shown)
            outline.stroke(Color(hex: 0x17181B), lineWidth: 1).opacity(shown)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    nonisolated static func ramp(_ value: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
        let part = min(max((value - from) / (to - from), 0), 1)
        return part * part * (3 - 2 * part)
    }
}

/// The companion's triangle at 0, a rounded card by a third of the way: the same points moving, so nothing is swapped.
struct CopyOutline: Shape {
    let rect: CGRect
    let open: CGFloat
    var corner: CGFloat = 12
    /// Points round each corner; the card's sides are the straight lines between.
    private static let points = 24

    func path(in _: CGRect) -> Path {
        let half = CGSize(width: rect.width / 2, height: rect.height / 2), corner = min(corner, half.width, half.height)
        let card = CopyMorphView.ramp(open, 0, 0.35), tip = CompanionTriangle.size / 3.squareRoot() - EquilateralTriangle.cornerRadius
        var path = Path()
        path.addLines((0..<4 * Self.points).map { index in
            let quarter = index / Self.points
            let angle = (CGFloat(quarter) + CGFloat(index % Self.points) / CGFloat(Self.points - 1)) * .pi / 2, x = cos(angle), y = sin(angle)
            let onCard = CGPoint(x: (quarter == 0 || quarter == 3 ? 1 : -1) * (half.width - corner) + x * corner,
                                 y: (quarter < 2 ? 1 : -1) * (half.height - corner) + y * corner)
            // On the triangle, turned as the companion rests: the way out to its nearest side.
            let turned = (angle + .pi / 2 - CompanionTriangle.restingAngle * .pi / 180).truncatingRemainder(dividingBy: 2 * .pi / 3)
            let out = min(CompanionTriangle.size / (2 * 3.squareRoot()) / cos(turned - .pi / 3), tip)
            return CGPoint(x: rect.midX + x * out + (onCard.x - x * out) * card, y: rect.midY + y * out + (onCard.y - y * out) * card)
        })
        path.closeSubpath()
        return path
    }
}

extension ClipboardHistory.Entry {
    /// A colour copied as its code, by Pick a colour or anything else.
    var colour: ColourCode? { files.isEmpty ? text.flatMap { ColourCode($0) } : nil }

    /// Short words are all in the row already.
    var isWorthPreviewing: Bool {
        picture != nil || colour != nil || !files.isEmpty || (text.map { $0.count > 45 || $0.contains("\n") } ?? false)
    }
}

struct CopyPreviewCard: View {
    let entry: ClipboardHistory.Entry
    let image: NSImage?
    /// The most room for the picture.
    let most: CGSize

    var body: some View {
        Group {
            if let colour = entry.colour { chip(colour) } else { contents.padding(12) }
        }
        .fixedSize()
        .foregroundStyle(Paper.ink)
        .environment(\.colorScheme, .light)
        .accessibilityHidden(true)  // the row says it
    }

    /// A colour as a paint chip (user's ask, 2026-12-28, after Pantone's): plain colour to the edges, its codes under it.
    private func chip(_ colour: ColourCode) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Color(hex: colour.value).frame(width: 240, height: 220)
                .overlay(alignment: .bottom) { Color(hex: 0x17181B).frame(height: 1) }
            VStack(alignment: .leading, spacing: 8) {
                Text(colour.hex).font(.system(size: 20, weight: .bold))
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    ForEach([("RGB", colour.rgb), ("HSL", colour.hsl), ("CMYK", colour.cmyk)], id: \.0) { name, code in
                        GridRow {
                            Text(name).fontWeight(.semibold)
                            Text(code).monospacedDigit()
                        }
                    }
                }
                .font(.system(size: 13))
                Text(entry.at.formatted(.relative(presentation: .named))).font(.system(size: 12)).foregroundStyle(Paper.soft)
            }
            .padding(12)
        }
    }

    private var contents: some View {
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
