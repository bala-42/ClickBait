import ClickBaitCore
import QuickLookUI
import SwiftUI

struct GlanceStage: View {
    let model: GlanceModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if model.content != nil {
                GlancePaper(model: model, open: model.isOpen ? 1 : 0, paper: model.paper, companion: model.companion)
            }
        }
        .ignoresSafeArea()
        .foregroundStyle(Paper.ink)
        .environment(\.colorScheme, .light)
    }
}

/// The companion (`open` 0) turning into the paper (1), by the outline Clipboard's preview has.
struct GlancePaper: View, Animatable {
    let model: GlanceModel
    var open: CGFloat
    var paper: CGRect
    let companion: CGPoint

    nonisolated var animatableData: AnimatablePair<CGFloat, CGRect.AnimatableData> {
        get { AnimatablePair(open, paper.animatableData) }
        set { (open, paper.animatableData) = (newValue.first, newValue.second) }
    }

    var body: some View {
        let open = min(max(open, 0), 1), side = CompanionTriangle.size
        let mix = { (from: CGFloat, to: CGFloat) in from + (to - from) * open }
        let rect = CGRect(x: mix(companion.x - side / 2, paper.minX), y: mix(companion.y - side / 2, paper.minY),
                          width: mix(side, paper.width), height: mix(side, paper.height))
        let outline = CopyOutline(rect: rect, open: open), shown = CopyMorphView.ramp(open, 0.08, 0.5), clear = CopyMorphView.ramp(open, 0.7, 1)
        ZStack(alignment: .topLeading) {
            CompanionTriangle(tone: .idle, pulsing: false).position(x: rect.midX, y: rect.midY).opacity(1 - CopyMorphView.ramp(open, 0, 0.2))
            // What's behind, blurred, comes through once the paper is out: blurring under a moving outline would stall.
            if open > 0.7 { frost.frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY).opacity(clear) }
            outline.fill(Paper.warm).opacity(1 - 0.52 * clear)
            ZStack(alignment: .topLeading) {
                VellumGrain()
                GlanceContent(model: model)
                    .frame(width: paper.width, height: paper.height, alignment: model.flipped ? .topTrailing : .topLeading)
                    .scaleEffect(mix(side / max(paper.width, paper.height, 1), 1))
                    .position(x: rect.midX, y: rect.midY)
            }
            .clipShape(outline)
            outline.fill(CompanionTone.idle.color).opacity(1 - shown).allowsHitTesting(false)
            outline.stroke(Color(hex: 0x17181B), lineWidth: 1).opacity(shown).allowsHitTesting(false)
        }
    }

    @ViewBuilder private var frost: some View {
        let shape = RoundedRectangle(cornerRadius: Look.Corner.card)
        if #available(macOS 26, *) { Color.clear.glassEffect(.regular, in: shape) } else { shape.fill(.ultraThinMaterial) }
    }
}

private struct GlanceContent: View {
    let model: GlanceModel

    var body: some View {
        switch model.content {
        case .windows(let name, let icon, let note): windows(name, icon, note)
        case .folder(let look): folder(look)
        case .file(let look):
            VStack(alignment: .leading, spacing: 0) {
                header(look.url.lastPathComponent, look.about, icon: nil)
                GlanceFile(look: look, isStill: model.isOpen).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, GlanceModel.pad)
            .frame(width: model.size.width)
        case nil: EmptyView()
        }
    }

    /// One line: what it is, and quietly how many or how big.
    private func header(_ title: String, _ about: String?, icon: NSImage?, back: (() -> Void)? = nil) -> some View {
        HStack(spacing: 6) {
            if let back {
                Button(action: back) { Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).frame(width: 24, height: 28).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("Back")
            } else if let icon { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
            Text(title).font(.system(size: 13, weight: .semibold)).truncationMode(.middle)
            Spacer(minLength: 4)
            if let about { Text(about).font(.system(size: 11, weight: .medium)).fixedSize() }
        }
        .lineLimit(1)
        .frame(height: GlanceModel.header)
    }

    private func windows(_ name: String, _ icon: NSImage?, _ note: String?) -> some View {
        let rows = model.rows, count = model.app.windows.count
        return VStack(alignment: .leading, spacing: 0) {
            header(name, note == nil ? model.note ?? "\(count) window\(count == 1 ? "" : "s")" : nil, icon: icon).padding(.horizontal, GlanceModel.pad)
            if let note { Text(note).font(.system(size: 13)).padding(.horizontal, GlanceModel.pad) } else {
                ScrollView {
                    VStack(spacing: GlanceModel.pad) {
                        ForEach(rows.indices, id: \.self) { row in
                            HStack(spacing: GlanceModel.pad) { ForEach(rows[row]) { GlanceWindow(window: $0, model: model) } }
                        }
                    }
                    .padding(.bottom, GlanceModel.pad)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.never)
            }
        }
        .frame(width: model.size.width, height: model.size.height, alignment: .topLeading)
    }

    private func folder(_ look: FolderLook) -> some View {
        let back: (() -> Void)? = model.trail.isEmpty ? nil : { model.back() }
        let count = look.total > look.rows.count ? "newest \(look.rows.count) of \(look.total)" : "\(look.total) item\(look.total == 1 ? "" : "s")"
        return HStack(alignment: model.edge, spacing: 0) {
            if model.flipped { pane }
            VStack(alignment: .leading, spacing: 0) {
                header(FileManager.default.displayName(atPath: look.url.path), count, icon: NSWorkspace.shared.icon(forFile: look.url.path), back: back)
                    .padding(.horizontal, GlanceModel.pad)
                if let words = look.problem ?? (look.rows.isEmpty ? "Nothing in here" : nil) {
                    Text(words).font(.system(size: 13)).padding(.horizontal, GlanceModel.pad)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) { ForEach(look.rows) { GlanceRow(row: $0, model: model) } }
                    }
                    .scrollIndicators(.never)
                    .id(look.url)
                }
            }
            .frame(width: GlanceModel.listWidth, height: model.listHeight, alignment: .top)
            if !model.flipped { pane }
        }
        .frame(height: model.size.height, alignment: Alignment(horizontal: .center, vertical: model.edge))
    }

    @ViewBuilder private var pane: some View {
        if let look = model.pane {
            GlanceFile(look: look, isStill: model.isOpen)
                .padding(.vertical, GlanceModel.pad)
                .padding(model.flipped ? .leading : .trailing, GlanceModel.pad)
                .transition(.opacity)
        }
    }
}

private struct GlanceRow: View {
    let row: FolderLook.Row
    let model: GlanceModel
    @State private var picture: NSImage?
    @State private var isOver = false

    var body: some View {
        if let url = row.url {
            Button { model.open(row) } label: { line }
                .buttonStyle(.plain)
                .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                .onHover { over in
                    isOver = over
                    model.rest(on: over ? row : nil)
                }
                .task { if !row.isFolder { picture = await FileLook.picture(of: url, most: CGSize(width: 28, height: 28)) } }
                .accessibilityHint(row.isFolder ? "Shows what's in it" : "Opens it")
        } else { line }
    }

    private var line: some View {
        HStack(spacing: 8) {
            Group {
                if let picture { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit) } else if let url = row.url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable() } else { Image(systemName: row.isFolder ? "folder" : "doc") }
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).font(.system(size: 13)).truncationMode(.middle)
                Text(about).font(.system(size: 11))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if row.isFolder, row.url != nil { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)) }
        }
        .padding(.horizontal, 6)
        .frame(height: GlanceModel.row - 4)
        // A strip of the paper laid double, so its name reads over anything behind.
        .background(RoundedRectangle(cornerRadius: Look.Corner.tile).fill(Paper.warm.opacity(isOver ? 0.85 : 0.35)))
        .padding(.horizontal, GlanceModel.pad)
        .padding(.bottom, 4)
        .contentShape(.rect)
    }

    private var about: String {
        [row.size.map { $0.formatted(.byteCount(style: .file)) }, row.date.map { $0.formatted(.relative(presentation: .named)) }].compactMap(\.self).joined(separator: ", ")
    }
}

private struct GlanceWindow: View {
    let window: SwitcherModel.Item
    let model: GlanceModel
    @State private var isOver = false
    private var width: CGFloat { GlanceModel.width(of: window) }

    var body: some View {
        Button {
            model.fold()
            WindowSwitcher.bringForward(window)
        } label: {
            VStack(spacing: 0) {
                Group {
                    if let picture = window.thumbnail { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill) } else if let icon = window.icon { Image(nsImage: icon).resizable().frame(width: 64, height: 64) }
                }
                .frame(width: width, height: GlanceModel.pictured)
                .clipped()
                Text(window.title).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle).padding(.horizontal, 8)
                    .frame(width: width, height: GlanceModel.title)
            }
            .background(Paper.warm.opacity(isOver ? 0.85 : 0.35))
            .clipShape(.rect(cornerRadius: Look.Corner.tile))
            .overlay(RoundedRectangle(cornerRadius: Look.Corner.tile).stroke(CompanionTone.idle.color, lineWidth: 2).opacity(isOver ? 1 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 4) {
                ForEach(GlanceModel.Act.allCases, id: \.self) { act in
                    Button { model.act(act, on: window) } label: {
                        Image(systemName: symbol(act)).font(.system(size: 11, weight: .bold)).foregroundStyle(Paper.warm)
                            .frame(width: 24, height: 24).background(Circle().fill(Color(hex: 0x17181B)))
                    }
                    .buttonStyle(.plain).help(act.rawValue).accessibilityLabel("\(act.rawValue) \(window.title)")
                }
            }
            .padding(6)
            .opacity(isOver ? 1 : 0)
        }
        .onHover { isOver = $0 }
        .animation(Look.Motion.press, value: isOver)
    }

    private func symbol(_ act: GlanceModel.Act) -> String {
        switch act {
        case .minimise: "minus"
        case .fullScreen: "arrow.up.left.and.arrow.down.right"
        case .close: "xmark"
        }
    }
}

/// A file's picture, then Quick Look's own view of it, to scroll or play, once the paper is still.
private struct GlanceFile: View {
    let look: FileLook
    let isStill: Bool
    @State private var isLive = false

    var body: some View {
        ZStack {
            if let image = look.image { Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: look.live ? .fill : .fit) }
            if isLive { GlanceQuickLook(url: look.url) }
        }
        .frame(width: look.size.width, height: look.size.height, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: 6))
        .task(id: look.url) {
            isLive = false
            guard look.live, isStill else { return }
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { isLive = true }
        }
        .accessibilityLabel(look.url.lastPathComponent)
    }
}

private struct GlanceQuickLook: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSView {
        guard let view = QLPreviewView(frame: .zero, style: .compact) else { return NSView() }
        view.autostarts = false
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
    static func dismantleNSView(_ view: NSView, coordinator: ()) { (view as? QLPreviewView)?.close() }
}
