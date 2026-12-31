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
            // What's behind comes through once the paper is out, a little of it sharp, as under tracing paper: blurring under a moving outline would stall.
            if open > 0.7 { frost.frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY).opacity(0.7 * clear) }
            outline.fill(Paper.warm).opacity(1 - 0.8 * clear)
            ZStack(alignment: .topLeading) {
                VellumGrain().opacity(1 - 0.4 * clear)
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
        if #available(macOS 26, *) { Color.clear.glassEffect(.clear, in: shape) } else { shape.fill(.ultraThinMaterial) }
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
            .frame(width: model.size.width)
        case nil: EmptyView()
        }
    }

    /// One line: what it is, and quietly how many or how big.
    private func header(_ title: String, _ about: String?, icon: NSImage?, back: (() -> Void)? = nil) -> some View {
        HStack(spacing: 8) {
            if let back {
                Button(action: back) { Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).frame(width: GlanceModel.slot, height: GlanceModel.strip).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("Back")
            } else if let icon { Image(nsImage: icon).resizable().frame(width: 22, height: 22).frame(width: GlanceModel.slot) }
            Text(title).font(.system(size: 13, weight: .semibold)).truncationMode(.middle)
            Spacer(minLength: 4)
            if let about { Text(about).font(.system(size: 11, weight: .medium)).fixedSize() }
        }
        .lineLimit(1)
        .padding(.horizontal, GlanceModel.inset)
        .frame(height: GlanceModel.strip)
        .background(RoundedRectangle(cornerRadius: Look.Corner.tile).fill(Paper.warm.opacity(0.45)))
        .padding(GlanceModel.pad)
    }

    /// Instead of files or windows: bold, in the middle of their place (user's ask, 2026-12-31).
    private func message(_ words: String) -> some View {
        Text(words).font(.system(size: 13, weight: .bold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, GlanceModel.pad + GlanceModel.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func windows(_ name: String, _ icon: NSImage?, _ note: String?) -> some View {
        let rows = model.rows, count = model.app.windows.count
        return VStack(alignment: .leading, spacing: 0) {
            header(name, note == nil ? model.note ?? "\(count) window\(count == 1 ? "" : "s")" : nil, icon: icon)
            if let note { message(note).padding(.bottom, GlanceModel.pad) } else {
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
        let shown = look.rows.count { $0.depth == 0 }
        let count = look.total > shown ? "newest \(shown) of \(look.total)" : "\(look.total) item\(look.total == 1 ? "" : "s")"
        return HStack(alignment: .top, spacing: 0) {
            if model.flipped { pane }
            VStack(alignment: .leading, spacing: 0) {
                header(FileManager.default.displayName(atPath: look.url.path), count, icon: NSWorkspace.shared.icon(forFile: look.url.path), back: back)
                if let words = GlanceModel.words(look) {
                    message(words).padding(.bottom, GlanceModel.pad)  // as much as over it, under the title
                } else {
                    ScrollView {
                        LazyVStack(spacing: GlanceModel.between) { ForEach(look.rows) { GlanceRow(row: $0, model: model) } }.padding([.horizontal, .bottom], GlanceModel.pad)
                    }
                    .scrollIndicators(.never)
                    .id(look.url)
                }
            }
            .frame(width: GlanceModel.listWidth, height: model.listHeight, alignment: .top)
            if !model.flipped { pane }
        }
    }

    /// A folder's or a zip's files, beside the list it's in.
    private func contents(_ inside: FolderLook) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.above.isEmpty { GlanceUp(name: FileManager.default.displayName(atPath: inside.url.path), model: model) }
            files(inside)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .clipShape(.rect(cornerRadius: Look.Corner.tile))
    }

    @ViewBuilder private func files(_ inside: FolderLook) -> some View {
        if let words = GlanceModel.words(inside) { message(words) } else {
            ScrollView {
                LazyVStack(spacing: GlanceModel.between) { ForEach(inside.rows) { GlanceRow(row: $0, model: model, rests: false) } }.padding(GlanceModel.between)
            }
            .scrollIndicators(.never)
            .id(inside.url)
        }
    }

    @ViewBuilder private var pane: some View {
        if let look = model.pane {
            RoundedRectangle(cornerRadius: Look.Corner.tile).fill(Paper.warm.opacity(0.45))
                .overlay { if let inside = look.inside { contents(inside) } else { GlanceFile(look: look, isStill: model.isOpen) } }
                .frame(width: model.paneSize.width, height: model.paneSize.height)
                .padding(.vertical, GlanceModel.pad)
                .padding(model.flipped ? .leading : .trailing, GlanceModel.pad)
        }
    }
}

/// Over the files of a folder gone into: back to the one it's in, by resting on it or a click.
private struct GlanceUp: View {
    let name: String
    let model: GlanceModel
    @State private var isOver = false

    var body: some View {
        Button { model.up() } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).frame(width: GlanceModel.slot)
                Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, GlanceModel.inset)
            .frame(height: GlanceModel.strip)
            .background(RoundedRectangle(cornerRadius: Look.Corner.tile).fill(Paper.warm.opacity(isOver ? 0.85 : 0.45)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { over in
            isOver = over
            if over { model.enter(nil) } else { model.leave() }
        }
        .padding([.horizontal, .top], GlanceModel.between)
        .accessibilityLabel("Back from \(name)")
    }
}

private struct GlanceRow: View {
    let row: FolderLook.Row
    let model: GlanceModel
    /// Shows itself beside the list; when it's already beside it, only a folder does something, and takes that place.
    var rests = true
    @State private var picture: NSImage?
    @State private var isOver = false

    var body: some View {
        if let url = row.url {
            Button { model.open(row) } label: { line }
                .buttonStyle(.plain)
                .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                .onHover { over in
                    isOver = over
                    if rests { model.rest(on: over ? row : nil) } else if row.isFolder { over ? model.enter(row) : model.leave() }
                }
                .task { if !row.isFolder { picture = await FileLook.picture(of: url, most: CGSize(width: 28, height: 28)) } }
                .accessibilityHint(row.isFolder ? "Shows what's in it" : "Opens it")
        } else { line }
    }

    private var line: some View {
        HStack(spacing: 8) {
            Group {
                if let picture { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit) } else if let url = row.url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable() } else { Image(systemName: row.isMore ? "ellipsis" : row.isFolder ? "folder" : "doc") }
            }
            .frame(width: GlanceModel.slot, height: GlanceModel.slot)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name).font(.system(size: 13)).truncationMode(.middle)
                if !row.isMore { Text(about).font(.system(size: 11)) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if row.isFolder, row.url != nil { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)) }
        }
        .padding(.horizontal, GlanceModel.inset)
        .frame(height: GlanceModel.row)
        // A strip of the paper laid double, so its name reads over anything behind.
        .background(RoundedRectangle(cornerRadius: Look.Corner.tile).fill(Paper.warm.opacity(isOver ? 0.85 : 0.45)))
        .contentShape(.rect)
        .padding(.leading, CGFloat(row.depth) * 16)
    }

    private var about: String {
        [row.size.map { $0.formatted(.byteCount(style: .file)) }, row.date.map { $0.formatted(.relative(presentation: .named)) }].compactMap(\.self).joined(separator: ", ")
    }
}

private struct GlanceWindow: View {
    let window: SwitcherModel.Item
    let model: GlanceModel
    @State private var isOver = false
    private var width: CGFloat { model.width(of: window) }

    var body: some View {
        Button {
            model.fold()
            WindowSwitcher.bringForward(window)
        } label: {
            VStack(spacing: 0) {
                Group {
                    if let picture = window.thumbnail { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill) } else if let icon = window.icon { Image(nsImage: icon).resizable().frame(width: 64, height: 64) }
                }
                .frame(width: width, height: model.pictured)
                .clipped()
                Text(window.title).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle).padding(.horizontal, GlanceModel.inset)
                    .frame(width: width, height: GlanceModel.title)
            }
            .background(Paper.warm.opacity(isOver ? 0.85 : 0.45))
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
            if let markdown = look.markdown { MarkdownView(look: markdown).id(look.url) }
            if let image = look.image { Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: look.live ? .fill : .fit) }
            if isLive { GlanceQuickLook(url: look.url) }
        }
        .frame(width: look.size.width, height: look.size.height, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: Look.Corner.tile))
        .task(id: look.url) {
            isLive = false
            guard look.live, isStill else { return }
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { isLive = true }
        }
        .accessibilityLabel(look.url.lastPathComponent)
    }
}

struct GlanceQuickLook: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSView {
        guard let view = QLPreviewView(frame: .zero, style: .compact) else { return NSView() }
        view.autostarts = false
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
    /// Quick Look aborts the whole app when a preview is closed after it has left its window, where it shuts down by itself (crash, 2026-12-30).
    static func dismantleNSView(_ view: NSView, coordinator: ()) {
        if view.window != nil { (view as? QLPreviewView)?.close() }
    }
}
