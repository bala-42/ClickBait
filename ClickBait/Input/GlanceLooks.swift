import AppKit
import ApplicationServices
import ClickBaitCore
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// What ⌘ is held over.
enum GlanceTarget: Equatable, Sendable {
    case app(URL)
    case file(URL)

    /// What's under `point` (Quartz) in the Dock or in Finder, and its frame (Quartz). Off the main thread: either may be slow to answer.
    nonisolated static func under(_ point: CGPoint, in pid: pid_t, isDock: Bool) -> (target: GlanceTarget, frame: CGRect)? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success else { return nil }
        // In Finder the address is on the item or a few levels above what's hit; in the Dock on the icon itself.
        for _ in 0..<(isDock ? 1 : 5) {
            guard let element = hit else { return nil }
            func value(_ name: String) -> CFTypeRef? {
                var value: CFTypeRef?
                return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
            }
            // Past the item: its window's own folder isn't what's pointed at.
            if ["AXWindow", "AXScrollArea", "AXOutline", "AXBrowser", "AXApplication"].contains(value(kAXRoleAttribute) as? String ?? "") { return nil }
            if let url = value(kAXURLAttribute) as? URL, url.isFileURL, let position = value(kAXPositionAttribute), let size = value(kAXSizeAttribute) {
                var frame = CGRect.zero
                AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin)  // AXValues, as asked
                AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
                guard frame.contains(point), frame.height < 500 else { return nil }
                guard isDock else { return (.file(url), frame) }
                switch value(kAXSubroleAttribute) as? String {
                case "AXApplicationDockItem": return (.app(url), frame)
                case "AXFolderDockItem", "AXDocumentDockItem": return (.file(url), frame)
                default: return nil
                }
            }
            hit = value(kAXParentAttribute).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
        }
        return nil
    }
}

/// A folder's files, or a zip's, newest first.
struct FolderLook: Equatable, Sendable {
    struct Row: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        /// Nil inside a zip: only looked at.
        let url: URL?
        let isFolder: Bool
        let size: Int64?
        let date: Date?
        /// How many folders down, below the ones listed.
        var depth = 0
        /// Stands for the files left out of a nested folder.
        var isMore = false
    }
    let url: URL
    var rows: [Row] = []
    var total = 0
    var problem: String?
    static let most = 200, each = 8, deepest = 3

    nonisolated static func isFolder(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }

    /// `nested`: with what's in its folders too, under each. A zip always is, as its folders can't be opened from here.
    nonisolated static func read(_ url: URL, nested: Bool = false) async -> FolderLook {
        var look = FolderLook(url: url)
        if ArchiveTree.isArchiveName(url.lastPathComponent) {
            guard let listing = try? await ArchiveReader.list(ArchiveLevel(file: url, inner: [])) else { look.problem = "Couldn't look inside it"; return look }
            let entries = ArchiveListing.entries(listing)
            func rows(in folder: String) -> [Row] {
                ArchiveTree.children(of: folder, in: entries).sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
                    .map { Row(id: $0.id, name: $0.name, url: nil, isFolder: $0.isFolder, size: $0.isFolder ? nil : $0.bytes, date: $0.modified) }
            }
            let top = rows(in: "")
            look.total = top.count
            look.rows = nest(top) { rows(in: $0.id) }
            return look
        }
        do {
            let top = try rows(in: url)
            look.total = top.count
            look.rows = nested ? nest(top) { row in row.url.flatMap { isAway($0) ? nil : try? rows(in: $0) } ?? [] } : Array(top.prefix(most))
        } catch {
            look.problem = "macOS didn't let Deckhand look in here"
        }
        return look
    }

    nonisolated private static func rows(in url: URL) throws -> [Row] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .addedToDirectoryDateKey]
        return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles).map { file -> Row in
            let values = try? file.resourceValues(forKeys: keys), folder = values?.isDirectory == true && values?.isPackage != true
            return Row(id: file.path, name: FileManager.default.displayName(atPath: file.path), url: file, isFolder: folder,
                       size: folder ? nil : values?.fileSize.map(Int64.init), date: values?.addedToDirectoryDate ?? values?.contentModificationDate)
        }.sorted { ($0.date ?? .distantPast, $1.name) > ($1.date ?? .distantPast, $0.name) }
    }

    /// Each folder's newest files under it, a level at a time, so a deep folder never crowds out its neighbours.
    nonisolated static func nest(_ top: [Row], inside: (Row) -> [Row]) -> [Row] {
        var rows = Array(top.prefix(most))
        for depth in 1...deepest {
            var next: [Row] = [], left = most - rows.count
            for row in rows {
                next.append(row)
                guard row.isFolder, row.depth == depth - 1, left > 0 else { continue }
                let all = inside(row), shown = all.prefix(min(each, left))
                left -= shown.count
                next += shown.map { var row = $0; row.depth = depth; return row }
                if all.count > shown.count {
                    next.append(Row(id: row.id + "/more", name: "\(all.count - shown.count) more", url: nil, isFolder: false, size: nil, date: nil, depth: depth, isMore: true))
                }
            }
            rows = next
        }
        return rows
    }

    /// A folder only in a cloud: listing it would fetch it.
    nonisolated static func isAway(_ url: URL) -> Bool {
        var about = stat()
        return lstat(url.path, &about) == 0 && about.st_flags & UInt32(SF_DATALESS) != 0
    }
}

/// A file's content: a picture of it, and Quick Look's own view of it for anything with pages, words or time.
@MainActor
struct FileLook {
    let url: URL
    var image: NSImage?
    /// Shown live, so it can be scrolled or played.
    var live = false
    let about: String
    /// Its content's own size, as big as there's room for.
    var size: CGSize
    /// What's in it, for a folder or a zip beside the list.
    var inside: FolderLook?
    /// A Markdown file, formatted.
    var markdown: MarkdownLook?

    static func read(_ url: URL, most: CGSize) async -> FileLook {
        if FolderLook.isFolder(url) || ArchiveTree.isArchiveName(url.lastPathComponent) {
            let inside = await Task.detached(priority: .userInitiated) { await FolderLook.read(url, nested: true) }.value
            return FileLook(url: url, about: "\(inside.total) items", size: CGSize(width: min(340, most.width), height: most.height), inside: inside)
        }
        let keys: Set<URLResourceKey> = [.contentTypeKey, .fileSizeKey, .contentModificationDateKey]
        let values = try? url.resourceValues(forKeys: keys), type = values?.contentType ?? .data
        let parts = [type.localizedDescription, values?.fileSize.map { Int64($0).formatted(.byteCount(style: .file)) },
                     values?.contentModificationDate.map { $0.formatted(date: .abbreviated, time: .shortened) }]
        var look = FileLook(url: url, about: parts.compactMap(\.self).joined(separator: ", "), size: CGSize(width: 96, height: 96))
        if let markdown = await MarkdownLook.read(url) {
            look.markdown = markdown
            look.size = markdown.size(most: most)
            return look
        }
        if let page = await PageSaver.picture(in: url) {
            look.image = page
            look.size = CopyPreviewCard.size(of: page.size, most: most)
            return look
        }
        guard let image = await picture(of: url, most: most) else {
            look.image = NSWorkspace.shared.icon(forFile: url.path)
            return look
        }
        look.image = image
        let picture = type.conforms(to: .image)
        // A web page or a mail could fetch things from the internet when shown live: only its picture.
        let mayFetch = [.html, .webArchive, .emailMessage, .internetLocation].contains { type.conforms(to: $0) }
        look.live = !picture && !mayFetch && [.pdf, .text, .audiovisualContent, .presentation, .spreadsheet, .compositeContent].contains { type.conforms(to: $0) }
        if picture || type.conforms(to: .audiovisualContent) || !look.live {
            look.size = CopyPreviewCard.size(of: image.size, most: most)
        } else if look.live {
            look.size = CGSize(width: min(520, most.width), height: min(600, most.height))
        }
        return look
    }

    /// Quick Look's picture of it; none for one only in iCloud, which looking would download.
    static func picture(of url: URL, most: CGSize) async -> NSImage? {
        let state = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
        guard state == nil || state == .current || state == .downloaded else { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: most, scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}
