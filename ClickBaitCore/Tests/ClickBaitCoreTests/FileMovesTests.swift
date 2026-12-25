import Foundation
import Testing
@testable import ClickBaitCore

struct FileMovesTests {
    private let now = Date()

    @Test func twoEventsOfOneFileAreAMove() {
        var finder = MoveFinder(home: "/Users/x")
        #expect(finder.add(id: 1, path: "/Users/x/Desktop/a.txt", at: now) == nil)
        let move = finder.add(id: 1, path: "/Users/x/Documents/a.txt", at: now)
        #expect(move == FileMove(from: "/Users/x/Desktop/a.txt", to: "/Users/x/Documents/a.txt"))
        #expect(finder.kind(of: FileMove(from: "/Users/x/Desktop/a", to: "/Users/x/Documents/a")) == .move)
        #expect(finder.kind(of: FileMove(from: "/Users/x/Desktop/a", to: "/Users/x/Desktop/b")) == .rename)
        #expect(finder.kind(of: FileMove(from: "/Users/x/Desktop/a", to: "/Users/x/.Trash/a")) == .trash)
        _ = finder.add(id: 2, path: "/Users/x/.Trash/a.txt", at: now)
        #expect(finder.add(id: 2, path: "/Users/x/Desktop/a.txt", at: now) == nil, "out of the Trash is an undo")
        _ = finder.add(id: 3, path: "/Users/x/Desktop/a.txt", at: now)
        #expect(finder.add(id: 3, path: "/Users/x/Desktop/b.txt", at: now.addingTimeInterval(5)) == nil, "too far apart")
    }

    @Test func onlyThePersonsOwnFilesCount() {
        let finder = MoveFinder(home: "/Users/x")
        for path in ["Desktop/.hidden", "Desktop/~$report.docx", "Downloads/film.mp4.crdownload", "Documents/x/node_modules/y.js",
                     "Desktop/App.app/Contents/z", "Documents/repo/.git/HEAD"] {
            #expect(!finder.isPersonal("/Users/x/" + path), "\(path)")
        }
        #expect(finder.isPersonal("/Users/x/Desktop/App.app") && finder.isPersonal("/Users/x/.Trash/a.txt"))
        #expect(!finder.isPersonal("/tmp/a"))
    }

    @Test func puttingBackNeverReplacesAFile() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: "FileMovesTests-\(UUID())")
        defer { try? files.removeItem(at: root) }
        for folder in ["a", "b"] { try files.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true) }
        func path(_ name: String) -> String { root.appending(path: name).path }
        func write(_ name: String, _ text: String) throws { try text.write(toFile: path(name), atomically: true, encoding: .utf8) }
        try write("b/one.txt", "one")
        #expect(PutBack.run(FileMove(from: path("a/one.txt"), to: path("b/one.txt"))) == nil)
        #expect(files.fileExists(atPath: path("a/one.txt")))
        try write("a/two.txt", "original"); try write("b/two.txt", "moved")
        #expect(PutBack.run(FileMove(from: path("a/two.txt"), to: path("b/two.txt"))) == .taken)
        #expect(try String(contentsOfFile: path("a/two.txt"), encoding: .utf8) == "original")
        #expect(files.fileExists(atPath: path("b/two.txt")))
        #expect(PutBack.run(FileMove(from: path("a/x"), to: path("b/none"))) == .gone)
        #expect(PutBack.run(FileMove(from: path("zz/two.txt"), to: path("b/two.txt"))) == .noFolder)
    }
}
