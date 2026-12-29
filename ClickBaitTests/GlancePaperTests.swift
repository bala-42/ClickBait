import AppKit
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
        // No taller than its three files.
        #expect(model.size == CGSize(width: 272, height: 36 + 3 * 40 + 4))
        // Resting on a file: its content beside the list, at its own shape.
        model.rest(on: look.rows.first { $0.name == "Garden.png" })
        for _ in 0..<40 where model.pane == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.pane?.live == false && model.pane?.size == CGSize(width: 300, height: 200) && model.size == CGSize(width: 580, height: 216))
        try draw(model, "folder-pane")
        model.flipped = true
        try draw(model, "folder-flipped")
        // Into a folder, and back.
        model.open(try #require(look.rows.first { $0.isFolder }))
        for _ in 0..<40 where model.trail.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        guard case .folder(let inside) = model.content else { Issue.record("not a folder"); return }
        #expect(inside.rows.map(\.name) == ["March.txt"] && model.pane == nil)
        model.back()
        for _ in 0..<40 where !model.trail.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.trail.isEmpty)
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

    @Test func aZipShowsWhatIsInIt() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let zip = folder.appending(path: "All.zip"), process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", folder.appending(path: "Invoices").path, zip.path]
        try process.run()
        process.waitUntilExit()
        let look = await FolderLook.read(zip)
        #expect(look.problem == nil && look.rows.map(\.name) == ["March.txt"] && look.rows.first?.url == nil)
    }

    @Test func anAppShowsItsWindows() throws {
        let picture = NSImage(size: NSSize(width: 360, height: 225), flipped: false) { NSColor.white.setFill(); $0.fill(); NSColor.systemBlue.setFill(); NSRect(x: 0, y: 190, width: 360, height: 35).fill(); return true }
        let icon = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")
        let windows = ["Downloads", "A rather long title for a window, cut in its middle", "Garden plans"].enumerated().map { index, title in
            SwitcherModel.Item(id: UInt32(index + 1), pid: 1, title: title, appName: "Finder", icon: icon, frame: CGRect(x: 0, y: 0, width: 1440, height: 900), thumbnail: index == 2 ? nil : picture)
        }
        let model = GlanceModel(app: SwitcherModel(windows: windows))
        model.set(.windows(name: "Finder", icon: icon, note: nil))
        #expect(model.rows.map(\.count) == [3] && model.size == CGSize(width: 3 * (218 + 8) + 8, height: 36 + 136 + 24 + 8))
        try draw(model, "windows")
        model.set(.windows(name: "Finder", icon: icon, note: "No windows open"))
        try draw(model, "no-windows")
    }
}
