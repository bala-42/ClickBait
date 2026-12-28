import AppKit
import ClickBaitCore
import SwiftUI
import Testing
@testable import ClickBait

@MainActor
struct MarkupCleanerTests {
    /// 400×300: white, the left half in thin black and white stripes, as text would be.
    private func picture() throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        context.setFillColor(.black)
        for x in stride(from: 0, to: 200, by: 4) { context.fill(CGRect(x: x, y: 0, width: 2, height: 300)) }
        return try #require(context.makeImage())
    }

    private func colour(_ image: CGImage, _ x: Int, _ y: Int) throws -> NSColor { try #require(NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)) }

    @Test func marksGoWhereTheyWereDrawnAndTheBlurHides() throws {
        var markup = Markup(image: try picture())
        #expect(markup.mark(.arrow, from: .zero, to: CGPoint(x: 3, y: 3)) == nil && markup.mark(.box, from: .zero, to: CGPoint(x: 100, y: 2)) == nil)
        // Near the top left, y down, the way it's dragged.
        let blur = try #require(markup.mark(.blur, from: CGPoint(x: 120, y: 90), to: CGPoint(x: 20, y: 10)))
        #expect(blur == .blur(CGRect(x: 20, y: 10, width: 100, height: 80)))
        markup.marks = [blur, .box(CGRect(x: 250, y: 20, width: 100, height: 60))]
        let drawn = try #require(markup.picture())
        let line = try (30..<110).map { try colour(drawn, $0, 50).redComponent }
        #expect(try #require(line.max()) - #require(line.min()) < 0.2)  // no stripe left to read
        let below = try (30..<110).map { try colour(drawn, $0, 250).redComponent }
        #expect(try #require(below.max()) - #require(below.min()) > 0.9)
        let edge = try colour(drawn, 300, 20)
        #expect(edge.redComponent > 0.7 && edge.greenComponent < 0.5)
        #expect(try colour(drawn, 300, 280).greenComponent > 0.9)
    }

    @Test func aCropKeepsThatPartAndUndoBringsTheRestBack() throws {
        var markup = Markup(image: try picture())
        markup.marks = [.crop(CGRect(x: 200, y: 0, width: 200, height: 100))]
        let cropped = try #require(markup.picture())
        #expect(cropped.width == 200 && cropped.height == 100)
        #expect(try colour(cropped, 5, 50).redComponent > 0.9)
        // The next mark stays in what's left.
        #expect(markup.mark(.box, from: CGPoint(x: 0, y: 0), to: CGPoint(x: 300, y: 300)) == .box(CGRect(x: 200, y: 0, width: 100, height: 100)))
        markup.marks = []
        #expect(markup.picture()?.width == 400)
    }

    @Test func savingMakesANewFileAndKeepsTheOriginal() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Markup-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "Screenshot.png")
        try Markup.write(picture(), to: file, dpi: 144)
        let before = try Data(contentsOf: file), model = try #require(MarkupModel(file: file))
        model.add(.arrow(CGPoint(x: 350, y: 250), CGPoint(x: 260, y: 120)))
        model.add(.blur(CGRect(x: 20, y: 40, width: 150, height: 90)))
        #expect(model.unsaved && model.save() && !model.unsaved && model.save())
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["Screenshot marked 2.png", "Screenshot marked.png", "Screenshot.png"])
        #expect(try Data(contentsOf: file) == before)
        #expect(NSImage(contentsOf: folder.appending(path: "Screenshot marked.png"))?.size == CGSize(width: 200, height: 150))
        try draw(MarkupView(model: model) {}, CGSize(width: 760, height: 520), "markup")
    }

    @Test func theCleanerFindsOnlyWhatItMayInAMadeUpLibrary() throws {
        let library = FileManager.default.temporaryDirectory.appending(path: "Library-\(UUID())")
        defer { try? FileManager.default.removeItem(at: library) }
        for path in ["Caches/com.example.app/a", "Caches/com.apple.Safari/a", "Caches/ClickBait/Inventory/a", "Caches/Mystery/a", "Caches/com.open.app/a",
                     "Caches/com.editor.ide/v1/LocalHistory/a", "Caches/com.tiny.app/small", "Logs/com.example.app/a",
                     "Preferences/org.gone.app.plist", "Application Support/org.gone.app/a", "Preferences/com.example.helper.plist", "Preferences/org.elsewhere.app.plist"] {
            let url = library.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(count: path.hasSuffix("small") ? 10 : 2_000_000).write(to: url)
        }
        try FileManager.default.createSymbolicLink(at: library.appending(path: "Caches/com.linked.app"), withDestinationURL: library.appending(path: "Caches/com.apple.Safari"))
        let rules = CleanerRules(installed: [.init(id: "com.example.app", name: "Example")], running: [.init(id: "com.open.app", name: "Open")], helpers: [])
        let found = MacCleaner.find(in: library, rules: rules) { $0 == "org.elsewhere.app" }
        #expect(Set(found.map(\.id)) == ["caches/com.example.app", "caches/com.open.app", "logs/com.example.app", "leftovers/org.gone.app"])
        #expect(found.first { $0.id == "caches/com.example.app" }?.name == "Example")
        #expect(found.filter(\.inUse).map(\.key) == ["com.open.app"])
        let gone = try #require(found.first { $0.kind == .leftovers })
        #expect(gone.places.count == 2 && gone.bytes >= 4_000_000)
        try card(CleanerPage(items: found, ticked: ["caches/com.example.app"]), "cleaner")
        try card(CleanerPage(items: found, kind: .leftovers), "cleaner-leftovers")
    }

    @Test func storageOffersBigFilesButNotAppsOrPhotos() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "Home-\(UUID())").resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: home) }
        for path in ["Movies/film.mov", "Downloads/small.zip", "Documents/Notes.rtfd/a", "Documents/Notes.rtfd/b", "Desktop/after.dmg", "Downloads/Tool.app/Contents/a",
                     "Pictures/Photos.photoslibrary/a", "Library/a", ".hidden/a"] {
            let url = home.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 1, count: path.contains("small") ? 10 : path.contains("rtfd") ? 1_500_000 : 2_000_000).write(to: url)
        }
        try FileManager.default.createSymbolicLink(at: home.appending(path: "link.mov"), withDestinationURL: home.appending(path: "Movies/film.mov"))
        let found = MacCleaner.survey([home], skipping: ["Library"], least: 1_900_000)
        #expect(found.big.first?.name == "Notes.rtfd")  // one file, both its parts counted
        #expect(Set(found.big.map(\.name)) == ["film.mov", "Notes.rtfd", "after.dmg"])
        #expect(found.bytes >= 9_000_000 && found.bytes < 10_000_000)  // the app counts; the photos, Library and hidden don't
        #expect(MacCleaner.size(802_920_000_000) == "803 GB" && MacCleaner.size(3_200_000_000) == "3.2 GB")
        let made = [("Holiday film.mov", "Movies", 8_400_000_000), ("Windows 11.utm", "Documents/Virtual machines", 6_100_000_000),
                    ("Xcode_27.xip", "Downloads", 3_200_000_000), ("interview take 2.wav", "Desktop", 640_000_000)].map { name, folder, bytes in
            MacCleaner.Item(kind: .big, key: name, name: name, places: [URL(filePath: NSHomeDirectory()).appending(path: "\(folder)/\(name)")], bytes: Int64(bytes), inUse: false)
        }
        try card(CleanerPage(whole: true, items: [], files: .init(bytes: 96_000_000_000, big: made), apps: 41_000_000_000, disk: (803_000_000_000, 994_660_000_000), ticked: ["big files/Xcode_27.xip"]), "storage")
        try card(CleanerPage(whole: true, items: [], apps: 41_000_000_000, disk: (803_000_000_000, 994_660_000_000)), "storage-first")
    }

    @Test func aMonitorIsAlwaysTheBiggerPicture() {
        let room = CGSize(width: 580, height: 260), mac = (builtIn: true, shape: CGFloat(1.54))
        for shape in [CGFloat(1.78), 3.56, 0.5625, 1.25] {
            let sets: [[(builtIn: Bool, shape: CGFloat)]] = [[mac, (false, shape)], [(false, shape), mac], [(false, shape), mac, (false, 1.78)]]
            for screens in sets {
                let widths = WindowsPage.widths(screens, in: room), areas = zip(screens, widths).map { $1 * $1 / $0.shape }
                let own = areas[screens.firstIndex { $0.builtIn }!]
                #expect(zip(screens, areas).allSatisfy { $0.builtIn || $1 > own * 1.5 }, "\(shape)")
                #expect(widths.reduce(0, +) + WindowsPage.gap * CGFloat(screens.count - 1) <= room.width + 0.5)
                #expect(zip(screens, widths).allSatisfy { $1 / $0.shape <= room.height + 0.5 })
            }
        }
        #expect(WindowsPage.widths([mac], in: room)[0] > 390)  // alone, it has all the room
    }

    private func card(_ page: some View, _ name: String) throws {
        let size = CGSize(width: DeckLayout.card.width, height: DeckLayout.card.height - 59)
        try draw(page.padding(20).frame(width: size.width, height: size.height).background(NotchController.Model.Tab.toolbox.note), size, name)
    }

    private func draw(_ page: some View, _ size: CGSize, _ name: String) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let view = NSHostingView(rootView: page)
        view.appearance = NSAppearance(named: .aqua)
        view.frame = CGRect(origin: .zero, size: size)
        view.layoutSubtreeIfNeeded()
        try view.sharpRep()?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "batch-\(name).png"))
    }
}
