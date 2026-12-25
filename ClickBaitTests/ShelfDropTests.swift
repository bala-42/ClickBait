import AppKit
import Testing
import UniformTypeIdentifiers
@testable import ClickBait

/// What other apps drag, that isn't a file (user's report, 2026-12-25: "why only Finder files").
@MainActor
@Suite(.serialized)
struct ShelfDropTests {
    init() { _ = ShelfDrop.folder }

    /// A drag between apps carries bytes, not objects.
    private func dragged(_ parts: [(UTType, Data)]) -> NSItemProvider {
        let provider = NSItemProvider()
        for (type, data) in parts {
            provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { done in done(data, nil); return nil }
        }
        return provider
    }

    @Test func selectedTextFromAnyApp() async throws {
        for provider in [dragged([(.utf8PlainText, Data("Buy oat milk\nand bread".utf8))]), NSItemProvider(object: "Buy oat milk\nand bread" as NSString)] {
            let url = try await ShelfDrop.file(from: provider)
            #expect(url.pathExtension == "txt" && url.lastPathComponent.hasPrefix("Buy oat milk"))
            #expect(try String(contentsOf: url, encoding: .utf8) == "Buy oat milk\nand bread")
        }
    }

    @Test func textFromSafariIsTextNotAWebArchive() async throws {
        let url = try await ShelfDrop.file(from: dragged([(.webArchive, Data("archive".utf8)), (.utf8PlainText, Data("A quote".utf8))]))
        #expect(url.pathExtension == "txt")
    }

    @Test func aLinkIsKeptAsALinkWithoutGoingOnline() async throws {
        #expect(!ShelfDrop.internetOn())
        let link = "https://example.com/recipes/soup"
        for provider in [dragged([(.url, Data(link.utf8)), (.utf8PlainText, Data("Soup".utf8))]), NSItemProvider(object: URL(string: link)! as NSURL)] {
            let url = try await ShelfDrop.file(from: provider)
            #expect(url.pathExtension == "webloc")
            let saved = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: String]
            #expect(saved?["URL"] == link)
        }
    }

    @Test func aContactOrRichTextIsKeptAsItIs() async throws {
        let card = try await ShelfDrop.file(from: dragged([(.vCard, Data("BEGIN:VCARD\nEND:VCARD".utf8))]))
        #expect(card.pathExtension == "vcf")
        let rich = try await ShelfDrop.file(from: dragged([(.html, Data("<b>hi</b>".utf8))]))
        #expect(rich.pathExtension == "html")
    }

    @Test func aPictureStillComesBeforeItsLink() async throws {
        let png = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:]))
        let url = try await ShelfDrop.file(from: dragged([(.url, Data("https://example.com/a.png".utf8)), (.png, png)]))
        #expect(url.pathExtension == "png")
    }

    private func dropped(_ board: NSPasteboard) async throws -> [URL] {
        let shelf = ShelfStore()
        #expect(ShelfDrop.drop(board, into: shelf, asks: false))
        let deadline = Date.now.addingTimeInterval(8)
        while shelf.files.isEmpty, Date.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        return shelf.files
    }

    /// A promise is only given inside a real drop, so here: that it's noticed, and the drop area is there for one.
    @Test func aPromisedFileIsNoticed() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let maker = PromiseMaker()
        board.writeObjects([NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: maker)])
        #expect(ShelfDrop.hasFiles(board))
        let taken = Set(DropCatcherView().registeredDraggedTypes.map(\.rawValue))
        #expect(try #require(board.types).contains { taken.contains($0.rawValue) })
    }

    /// The other app takes its drag back straight after: it was read in time.
    @Test func aDragIsReadBeforeItGoes() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setData(Data("not really a picture".utf8), forType: .png)
        let shelf = ShelfStore()
        #expect(ShelfDrop.drop(board, into: shelf, asks: false))
        board.clearContents()
        for _ in 0..<100 where shelf.files.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(shelf.files.first?.pathExtension == "png")
    }

    @Test func filesOfAnyKindAndFoldersStayWhereTheyAre() async throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "Drops-\(UUID())")
        try FileManager.default.createDirectory(at: place.appending(path: "A folder"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        let odd = place.appending(path: "thing.weirdkind")
        try Data("x".utf8).write(to: odd)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.writeObjects([odd as NSURL, place.appending(path: "A folder") as NSURL])
        #expect(try await dropped(board).map(\.lastPathComponent) == ["thing.weirdkind", "A folder"])
    }
}

private final class PromiseMaker: NSObject, NSFilePromiseProviderDelegate {
    func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType type: String) -> String { "Holiday.png" }
    func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler done: @escaping (Error?) -> Void) {
        do { try Data("picture".utf8).write(to: url); done(nil) } catch { done(error) }
    }
}
