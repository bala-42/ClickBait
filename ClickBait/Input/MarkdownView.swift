import AppKit
import ClickBaitCore
import SwiftUI

/// A Markdown file read and ready to draw, with the pictures it shows.
struct MarkdownLook {
    let page: MarkdownPage
    var pictures: [String: NSImage] = [:]
    static let most = 400_000, mostPictures = 12

    /// Nil when it isn't Markdown, can't be read or is empty: then it's shown like any other file.
    static func read(_ url: URL) async -> MarkdownLook? {
        guard MarkdownPage.extensions.contains(url.pathExtension.lowercased()), !FolderLook.isAway(url) else { return nil }
        let page = await Task.detached(priority: .userInitiated) { () -> MarkdownPage? in
            guard let file = try? FileHandle(forReadingFrom: url), let data = try? file.read(upToCount: most) else { return nil }
            try? file.close()
            // Cut in the middle of a letter, a long file still reads up to it.
            return (0...3).lazy.compactMap { String(data: data.dropLast($0), encoding: .utf8) }.first.map(MarkdownPage.init)
        }.value
        guard let page, !page.blocks.isEmpty else { return nil }
        var look = MarkdownLook(page: page)
        for case .picture(let address) in page.blocks.map(\.kind) where look.pictures[address] == nil && look.pictures.count < mostPictures {
            let file = url.deletingLastPathComponent().appending(path: address.removingPercentEncoding ?? address).standardizedFileURL
            guard !FolderLook.isAway(file), FileManager.default.isReadableFile(atPath: file.path), !FolderLook.isFolder(file) else { continue }
            look.pictures[address] = await FileLook.picture(of: file, most: CGSize(width: 520, height: 360))
        }
        return look
    }

    /// As tall as its words, up to `most`.
    @MainActor func size(most: CGSize) -> CGSize {
        let width = min(520, most.width)
        guard page.blocks.count < 40 else { return CGSize(width: width, height: min(600, most.height)) }
        let tall = NSHostingController(rootView: MarkdownBlocks(look: self).frame(width: width)).sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: min(tall, 600, most.height))
    }
}

/// The page, to scroll (user's ask, 2026-12-31: Markdown formatted, not as typed). Drawn here, not as a web page, so nothing in it can load or run.
struct MarkdownView: View {
    let look: MarkdownLook

    static func opens(_ link: URL) -> Bool { ["http", "https", "mailto"].contains(link.scheme?.lowercased()) }

    var body: some View {
        ScrollView { MarkdownBlocks(look: look) }
            .scrollIndicators(.never)
            // Words to read: nearly solid, unlike the paper round it.
            .background(Paper.warm.opacity(0.88))
            // Its links open on a click; only web and mail ones.
            .environment(\.openURL, OpenURLAction { Self.opens($0) ? .systemAction : .discarded })
    }
}

private struct MarkdownBlocks: View {
    let look: MarkdownLook

    var body: some View {
        let blocks = look.page.blocks
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(blocks) { block in
                let before = block.id == 0 ? nil : blocks[block.id - 1]
                quoted(block, before) { row(block) }
                    .padding(.top, before == nil || (block.quote != nil && block.quote == before?.quote) ? 0 : gap(block, before))
            }
        }
        .padding(14)
    }

    private func gap(_ block: MarkdownPage.Block, _ before: MarkdownPage.Block?) -> CGFloat {
        if case .heading(let level) = block.kind { return level < 3 ? 18 : 14 }
        return block.indent > 0 && before?.indent ?? 0 > 0 ? 5 : 10
    }

    /// A quote's bar down its side, unbroken through all its blocks; an alert's name over the first.
    @ViewBuilder private func quoted(_ block: MarkdownPage.Block, _ before: MarkdownPage.Block?, @ViewBuilder _ row: () -> some View) -> some View {
        if let quote = block.quote {
            let tone = block.alert.map(Self.tone) ?? Paper.soft
            let first = before?.quote != quote
            VStack(alignment: .leading, spacing: 4) {
                if first, let alert = block.alert {
                    Label(alert.rawValue.capitalized, systemImage: Self.symbol(alert)).font(.system(size: 13, weight: .bold)).foregroundStyle(tone)
                }
                row()
            }
            .padding(.top, first ? 0 : gap(block, before))
            .padding(.leading, 13)
            .overlay(alignment: .leading) { tone.opacity(block.alert == nil ? 0.45 : 1).frame(width: 3) }
        } else { row() }
    }

    private func row(_ block: MarkdownPage.Block) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if block.indent > 0 {
                Text(block.marker ?? "").font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Paper.soft)
                    .frame(minWidth: 18, alignment: .trailing)
                    .accessibilityLabel(block.marker == "☑" ? "Done" : block.marker == "☐" ? "To do" : block.marker ?? "")
            }
            content(block)
        }
        .padding(.leading, CGFloat(max(block.indent - 1, 0)) * 22)
    }

    @ViewBuilder private func content(_ block: MarkdownPage.Block) -> some View {
        switch block.kind {
        case .heading(let level):
            VStack(alignment: .leading, spacing: 5) {
                Text(Self.inked(block.text)).font(.system(size: [24, 20, 17, 15][min(level, 4) - 1], weight: .bold)).fixedSize(horizontal: false, vertical: true)
                if level < 3 { Paper.soft.opacity(0.3).frame(height: 1) }
            }
            .accessibilityAddTraits(.isHeader)
        case .paragraph: prose(block.text)
        case .rule: Paper.soft.opacity(0.4).frame(height: 1).padding(.vertical, 4)
        case .code(let language): CodeBlock(language: language, code: String(block.text.characters))
        case .table(let rows, let hasHeading, let right): table(rows, hasHeading, right)
        case .picture(let address):
            if let picture = look.pictures[address] {
                Image(nsImage: picture).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .frame(maxWidth: picture.size.width, maxHeight: 300, alignment: .leading)
                    .clipShape(.rect(cornerRadius: Look.Corner.pill / 2))
                    .accessibilityLabel(String(block.text.characters))
            } else { Label { prose(block.text) } icon: { Image(systemName: "photo") }.foregroundStyle(Paper.soft) }
        }
    }

    private func prose(_ text: AttributedString) -> some View {
        Text(Self.inked(text)).font(.system(size: 14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }

    /// Up to four columns share the width; more scroll sideways.
    @ViewBuilder private func table(_ rows: [[AttributedString]], _ hasHeading: Bool, _ right: Set<Int>) -> some View {
        let columns = rows.first?.count ?? 0, wide = columns > 4
        let grid = Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(rows.indices, id: \.self) { row in
                let heads = hasHeading && row == 0
                GridRow {
                    ForEach(rows[row].indices, id: \.self) { column in
                        Text(Self.inked(rows[row][column])).font(.system(size: 13, weight: heads || (!hasHeading && column == 0) ? .semibold : .regular))
                            .multilineTextAlignment(right.contains(column) ? .trailing : .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .frame(minWidth: wide ? 120 : nil, maxWidth: wide ? 120 : !hasHeading && column == 0 ? nil : .infinity, maxHeight: .infinity,
                                   alignment: right.contains(column) ? .topTrailing : .topLeading)
                    }
                }
                .background(Paper.ink.opacity(heads ? 0.1 : hasHeading && row.isMultiple(of: 2) ? 0.04 : 0))
            }
        }
        .fixedSize(horizontal: wide, vertical: true)
        .clipShape(.rect(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Paper.soft.opacity(0.35)) }
        if wide { ScrollView(.horizontal) { grid }.scrollIndicators(.never) } else { grid }
    }

    /// `code` on a tint, links in the pen's blue, a footnote's number raised.
    private static func inked(_ text: AttributedString) -> AttributedString {
        var text = text
        for run in text.runs {
            if run.inlinePresentationIntent?.contains(.code) == true { text[run.range].backgroundColor = Paper.ink.opacity(0.09) }
            guard let link = run.link else { continue }
            if link.scheme == MarkdownPage.noteScheme {
                text[run.range].link = nil
                text[run.range].baselineOffset = 4
                text[run.range].font = .system(size: 10, weight: .semibold)
            } else if !MarkdownView.opens(link) {
                text[run.range].link = nil  // to another file or part of the page: it can't open from here
            } else {
                text[run.range].foregroundColor = Color(hex: NoteTextBox.answerHex)
                text[run.range].underlineStyle = .single
            }
        }
        return text
    }

    private static func tone(_ alert: MarkdownPage.Alert) -> Color {
        switch alert {
        case .note: Color(hex: 0x1F5FA8)
        case .tip: Color(hex: 0x1E7A45)
        case .important: Color(hex: 0x6F42B5)
        case .warning: Color(hex: 0x9A5B00)
        case .caution: Color(hex: 0xB3261E)
        }
    }

    private static func symbol(_ alert: MarkdownPage.Alert) -> String {
        switch alert {
        case .note: "info.circle"
        case .tip: "lightbulb"
        case .important: "exclamationmark.bubble"
        case .warning: "exclamationmark.triangle"
        case .caution: "exclamationmark.octagon"
        }
    }
}
