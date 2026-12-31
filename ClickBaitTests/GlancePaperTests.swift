import AppKit
import QuickLookUI
import SwiftUI
import Testing
@testable import ClickBait
@testable import ClickBaitCore

/// ⌘ held over a thing: what the paper shows, and pictures of it in `$TMPDIR/ClickBaitTests-notch`.
@MainActor
struct GlancePaperTests {
    private func draw(_ model: GlanceModel, _ name: String, open: [CGFloat] = [1]) throws {
        let size = model.size, paper = CGRect(x: 40, y: 40, width: size.width, height: size.height)
        let views = HStack(spacing: 0) {
            ForEach(open, id: \.self) { step in
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [.teal, .indigo, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                    GlancePaper(model: model, open: step, paper: paper, companion: CGPoint(x: 60, y: size.height + 60))
                }
                .frame(width: size.width + 80, height: size.height + 80)
            }
        }
        let host = NSHostingView(rootView: views.foregroundStyle(Paper.ink).environment(\.colorScheme, .light))
        host.appearance = NSAppearance(named: .aqua)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.4)  // the rows' little pictures
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(host.sharpRep(scale: open.count == 1 ? 2 : 1)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "glance-\(name).png"))
    }

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Glance-\(UUID())")
        try FileManager.default.createDirectory(at: folder.appending(path: "Invoices"), withIntermediateDirectories: true)
        try Data("inside".utf8).write(to: folder.appending(path: "Invoices/March.txt"))
        try FileManager.default.createDirectory(at: folder.appending(path: "Invoices/2025/Paid"), withIntermediateDirectories: true)
        for index in 0..<10 { try Data("old".utf8).write(to: folder.appending(path: "Invoices/2025/Paid/Bill \(index).txt")) }
        try Data("hidden".utf8).write(to: folder.appending(path: ".secret"))
        try Data(String(repeating: "Eggs, flour, butter and a little salt.\n", count: 40).utf8).write(to: folder.appending(path: "Shopping list.txt"))
        let drawn = NSImage(size: NSSize(width: 900, height: 600), flipped: false) { NSColor.systemTeal.setFill(); $0.fill(); NSColor.systemOrange.setFill(); NSRect(x: 300, y: 150, width: 300, height: 300).fill(); return true }
        let tiff = try #require(drawn.tiffRepresentation)
        try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])).write(to: folder.appending(path: "Garden.png"))
        return folder
    }

    @Test func aFolderShowsItsFilesAndAFileItsContent() async throws {
        let folder = try folder(), screen = try #require(NSScreen.main)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = GlanceModel()
        let read = await model.read(.file(folder), on: screen)
        guard case .folder(let look) = read else { Issue.record("not a folder"); return }
        #expect(look.total == 3 && Set(look.rows.map(\.name)) == ["Invoices", "Shopping list.txt", "Garden.png"])
        #expect(look.rows.map(\.date) == look.rows.map(\.date).sorted { ($0 ?? .distantPast) > ($1 ?? .distantPast) })
        model.set(read)
        try draw(model, "folder")
        // As wide as the file beside the list makes it, from the start.
        func fits() -> Bool { model.size == CGSize(width: 292 + min(max(model.pane?.size.width ?? 0, 160), 380) + 10, height: 220) }
        #expect(fits() && model.listHeight == 190)
        let newest = look.rows.first { !$0.isFolder }?.name
        #expect(model.pane?.url.lastPathComponent == newest)  // unasked
        // Resting on a file: its content beside the list, at its own shape.
        model.rest(on: look.rows.first { $0.name == "Garden.png" })
        for _ in 0..<40 where model.pane?.live != false { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.pane?.live == false && model.pane?.size == CGSize(width: 300, height: 200) && model.size == CGSize(width: 602, height: 220))
        try draw(model, "folder-pane")
        // Another file, another width, the same height.
        model.rest(on: look.rows.first { $0.name == "Shopping list.txt" })
        for _ in 0..<40 where model.pane?.live != true { try await Task.sleep(for: .milliseconds(50)) }
        #expect(fits() && model.size.width == 682)
        try draw(model, "folder-words")
        model.flipped = true
        try draw(model, "folder-flipped")
        // Resting on a folder: what's in it, beside the list (it did nothing before).
        model.flipped = false
        model.rest(on: look.rows.first { $0.isFolder })
        for _ in 0..<40 where model.pane?.inside == nil { try await Task.sleep(for: .milliseconds(50)) }
        let nested = try #require(model.pane?.inside)
        #expect(nested.total == 2 && nested.rows.count { $0.depth == 0 } == 2 && nested.rows.contains { $0.name == "March.txt" } && model.trail.isEmpty && fits())
        // Its folders' files too, under them: eight, and how many more.
        let deep = try #require(nested.rows.firstIndex { $0.name == "2025" })
        #expect(nested.rows[deep + 1].name == "Paid" && nested.rows[deep + 1].depth == 1)
        #expect(nested.rows[(deep + 2)...(deep + 10)].map(\.depth) == Array(repeating: 2, count: 9) && nested.rows[deep + 10].name == "2 more")
        try draw(model, "folder-in-folder")
        // Resting on one of those goes into it, all of its files, with no click; a pointer that hasn't moved since goes no further.
        var pointer = CGPoint(x: 10, y: 10)
        model.pointer = { pointer }
        model.enter(nested.rows[deep])
        for _ in 0..<60 where model.above.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.pane?.url.lastPathComponent == "2025" && model.above.count == 1 && fits())
        let paid = try #require(model.pane?.inside?.rows.first)
        model.enter(paid)
        try await Task.sleep(for: .milliseconds(700))
        #expect(model.above.count == 1)
        pointer.x += 20
        for _ in 0..<60 where model.above.count == 1 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.pane?.url.lastPathComponent == "Paid" && model.pane?.inside?.rows.count == 10 && model.trail.isEmpty)
        try draw(model, "folder-rested-into")
        // Leaving in time stops it; resting on the strip above goes back out.
        pointer.x += 20
        model.enter(nil)
        model.leave()
        try await Task.sleep(for: .milliseconds(500))
        #expect(model.above.count == 2)
        model.enter(nil)
        for _ in 0..<60 where model.above.count == 2 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.pane?.url.lastPathComponent == "2025" && model.above.count == 1)
        // Into a folder, and back.
        let before = model.listHeight
        model.open(try #require(look.rows.first { $0.isFolder }))
        for _ in 0..<40 where model.trail.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        guard case .folder(let inside) = model.content else { Issue.record("not a folder"); return }
        #expect(Set(inside.rows.map(\.name)) == ["March.txt", "2025"] && model.pane?.url.lastPathComponent == "March.txt" && model.above.isEmpty)
        #expect(model.listHeight == before)  // one file, and still under the pointer
        model.back()
        for _ in 0..<40 where !model.trail.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.trail.isEmpty)
        // An empty folder says so, in the list and beside one.
        let empty = folder.appending(path: "Empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        model.set(await model.read(.file(empty), on: screen))
        try draw(model, "folder-empty")
        model.set(await model.read(.file(folder), on: screen))
        guard case .folder(let whole) = model.content else { Issue.record("not a folder"); return }
        model.rest(on: try #require(whole.rows.first { $0.name == "Empty" }))
        for _ in 0..<60 where model.pane?.url.lastPathComponent != "Empty" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.pane?.inside.flatMap(GlanceModel.words) == "Nothing in here")
        try draw(model, "folder-empty-beside")
        // Files by themselves: a picture at its size, words to scroll.
        for (name, live) in [("Garden.png", false), ("Shopping list.txt", true)] {
            let read = await model.read(.file(folder.appending(path: name)), on: screen)
            guard case .file(let file) = read else { Issue.record("not a file"); return }
            #expect(file.live == live && file.image != nil)
            model.set(read)
            try draw(model, live ? "words" : "picture", open: live ? [1] : [0, 0.1, 0.3, 0.6, 1])
        }
        #expect((await FolderLook.read(folder.appending(path: "gone"))).problem != nil)
    }

    /// Quick Look aborts the app when it's closed out of its window; SwiftUI often takes it out first.
    /// Markdown is formatted, with the picture beside it; as tall as what it says.
    @Test func markdownIsFormatted() async throws {
        let folder = try folder(), screen = try #require(NSScreen.main)
        defer { try? FileManager.default.removeItem(at: folder) }
        let long = folder.appending(path: "Trip.md"), short = folder.appending(path: "Short.md")
        try Data("""
        ---
        title: Garden plan
        tags: [spring, beds]
        ---
        # Garden plan
        What goes **where**, and *when*. See [the guide](https://example.com) or `plan.swift`.[^1]

        - [x] Dig the beds
        - [ ] Plant
          1. Tomatoes
          2. Beans

        > [!TIP]
        > Water in the morning.
        >
        > Never at noon.

        ## Costs
        | Thing | Where | Price |
        |:--|:--|--:|
        | Seeds | Market | 12.50 |
        | Soil, four large bags of the dark kind | Garden centre | 40 |

        ```swift
        let beds = 4 // each 2 m
        ```

        ![The garden](Garden.png)

        > As my aunt says.

        [^1]: Not written yet.
        """.utf8).write(to: long)
        try Data("# Hi\n\nShort.".utf8).write(to: short)
        for (file, name) in [(long, "markdown"), (short, "markdown-short")] {
            let model = GlanceModel(), read = await model.read(.file(file), on: screen)
            guard case .file(let look) = read else { Issue.record("not a file"); return }
            let page = try #require(look.markdown)
            #expect(look.image == nil && !look.live && page.pictures.count == (file == long ? 1 : 0))
            #expect(file == long ? look.size.height > 400 : (50...130).contains(look.size.height))
            model.set(read)
            try draw(model, name)
        }
        try Data().write(to: short)
        let empty = await FileLook.read(short, most: CGSize(width: 500, height: 500))
        #expect(empty.markdown == nil)
    }

    @Test func aPreviewAlreadyGoneIsNotClosed() throws {
        let view = try #require(QLPreviewView(frame: CGRect(x: 0, y: 0, width: 200, height: 200), style: .compact))
        GlanceQuickLook.dismantleNSView(view, coordinator: ())
    }

    @Test func aZipShowsWhatIsInIt() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let zip = folder.appending(path: "All.zip"), process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", folder.appending(path: "Invoices").path, zip.path]
        try process.run()
        process.waitUntilExit()
        let look = await FolderLook.read(zip)
        #expect(look.problem == nil && look.total == 2 && look.rows.allSatisfy { $0.url == nil })
        // Its folders can't be opened from here, so their files are always listed under them.
        #expect(look.rows.first { $0.name == "Paid" }?.depth == 1 && look.rows.count { $0.depth == 2 } == 9 && look.rows.contains { $0.name == "2 more" })
    }

    @Test func anAppShowsItsWindows() throws {
        let picture = NSImage(size: NSSize(width: 360, height: 225), flipped: false) { NSColor.white.setFill(); $0.fill(); NSColor.systemBlue.setFill(); NSRect(x: 0, y: 190, width: 360, height: 35).fill(); return true }
        let icon = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")
        let windows = ["Downloads", "A rather long title for a window, cut in its middle", "Garden plans"].enumerated().map { index, title in
            SwitcherModel.Item(id: UInt32(index + 1), pid: 1, title: title, appName: "Finder", icon: icon, frame: CGRect(x: 0, y: 0, width: 1440, height: 900), thumbnail: index == 2 ? nil : picture)
        }
        let model = GlanceModel(app: SwitcherModel(windows: windows))
        model.set(.windows(name: "Finder", icon: icon, note: nil))
        #expect(model.rows.map(\.count) == [3] && model.size == CGSize(width: 3 * (360 + 10) + 10, height: 52 + 225 + 28 + 10))
        try draw(model, "windows")
        let many = GlanceModel(app: SwitcherModel(windows: (0..<9).map { SwitcherModel.Item(id: UInt32($0 + 1), pid: 1, title: "Window \($0)", appName: "Finder", icon: icon, frame: CGRect(x: 0, y: 0, width: 1440, height: 900)) }))
        many.set(.windows(name: "Finder", icon: icon, note: nil))
        #expect(many.rows.map(\.count) == [4, 4, 1])  // smaller, so they still fit
        model.set(.windows(name: "Finder", icon: icon, note: "No windows open"))
        try draw(model, "no-windows")
        // A longer message gets a second line's room.
        let short = model.size.height
        model.set(.windows(name: "Finder", icon: icon, note: "Allow Screen Recording in Settings to see its windows"))
        #expect(model.size.height > short + 10)
        try draw(model, "not-allowed")
    }
}
