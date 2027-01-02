import AppKit
import ClickBaitCore
import SwiftUI
import Testing
@testable import ClickBait

/// One at a time: a ring closes when another takes the keyboard.
@MainActor @Suite(.serialized)
struct LauncherTests {
    private func make(_ items: [String]) throws -> (LauncherController, UserDefaults, String) {
        let suite = "launcher-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set(items, forKey: "launcherItems")
        return (LauncherController(overlay: OverlayController(), defaults: defaults), defaults, suite)
    }

    @Test func whatsAddedIsKept() throws {
        let (launcher, defaults, suite) = try make(["/System/Applications/Notes.app"])
        defer { defaults.removePersistentDomain(forName: suite) }
        launcher.model.add([URL(filePath: "/Applications/", directoryHint: .isDirectory), URL(filePath: "/System/Applications/Notes.app"), try #require(URL(string: "https://www.example.com/a")), try #require(URL(string: "javascript:alert(1)"))])
        #expect(launcher.model.items == ["/System/Applications/Notes.app", "/Applications", "https://www.example.com/a"] && defaults.stringArray(forKey: "launcherItems") == launcher.model.items)
        #expect(launcher.model.name(0) == "customise" && launcher.model.name(1) == "Notes" && launcher.model.name(3) == "example.com")
    }

    /// A folder is a ring of its own, one deep, kept with the rest.
    @Test func foldersHoldTheirOwnRing() throws {
        let (launcher, defaults, suite) = try make(["/System/Applications/Notes.app"])
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = launcher.model, id = try #require(model.makeFolder())
        model.folders[id]?.name = "work"
        model.toggle("/System/Applications/Mail.app", in: id)
        model.add([URL(filePath: "/System/Applications/Maps.app")], in: id)
        #expect(model.items == ["/System/Applications/Notes.app", id] && model.name(2) == "work" && model.count == 3 && model.most == 3)
        model.inside = id
        #expect(model.count == 3 && model.name(0) == "back" && model.name(1) == "Mail")
        let again = LauncherController(overlay: OverlayController(), defaults: defaults).model
        #expect(again.items == model.items && again.folders == model.folders)
        model.remove(id, in: nil)
        #expect(model.items.count == 1 && model.folders.isEmpty)
    }

    /// Into a folder and back by the keys, as by a click; Esc comes back before it closes.
    @Test func aFolderOpensAndComesBack() async throws {
        let (launcher, defaults, suite) = try make(["/System/Applications/Notes.app"])
        // Its ring goes with it: left up, the next test took it for its own.
        defer { launcher.close(); NSApp.windows.filter { $0.level == WindowLayers.dropRing && $0.canBecomeKey }.forEach { $0.orderOut(nil) }; defaults.removePersistentDomain(forName: suite) }
        let model = launcher.model, id = try #require(model.makeFolder())
        model.add([URL(filePath: "/System/Applications/Mail.app")], in: id)
        func key(_ code: UInt16) throws {
            let ring = try #require(NSApp.windows.first { $0.level == WindowLayers.dropRing && $0.isVisible && $0.canBecomeKey })
            ring.sendEvent(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: ring.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)))
        }
        launcher.handle(.launchPressed)
        launcher.handle(.launchReleased)
        try await Task.sleep(for: .milliseconds(500))
        try key(19)  // 2: the folder
        #expect(model.inside == id && model.open)
        try key(53)
        #expect(model.inside == nil && model.open)
        try key(53)
        #expect(!model.open)
    }

    /// Every icon exists on this macOS, once, and a folder keeps the one it's given; one saved before there were any still opens.
    @Test func foldersWearIcons() throws {
        for icon in LauncherIcons.all { #expect(NSImage(systemSymbolName: icon.symbol, accessibilityDescription: nil) != nil, "\(icon.symbol)") }
        #expect(Set(LauncherIcons.all.map(\.symbol)).count == LauncherIcons.all.count && Set(LauncherIcons.all.map { LauncherIcons.word($0.words) }).count == LauncherIcons.all.count)
        let old = try JSONDecoder().decode(LauncherController.Model.Folder.self, from: Data(#"{"name":"work","items":["/a"]}"#.utf8))
        #expect(old.symbol == nil && old.items == ["/a"])
        let (launcher, defaults, suite) = try make([])
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = try #require(launcher.model.makeFolder())
        launcher.model.folders[id]?.symbol = "briefcase"
        #expect(LauncherController(overlay: OverlayController(), defaults: defaults).model.folders[id]?.symbol == "briefcase")
    }

    /// One on its own is the whole circle: no gap at the bottom, and the middle still clear (user's ask, 2027-01-01).
    @Test func oneAloneIsAWholeCircle() throws {
        let (launcher, defaults, suite) = try make([])
        defer { defaults.removePersistentDomain(forName: suite) }
        launcher.model.open = true
        let view = NSHostingView(rootView: LauncherView(model: launcher.model).background(.black))
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 300)
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.sharpRep(scale: 1)), reach = LauncherRing.inner(1) + LauncherRing.thickness / 2
        try rep.representation(using: .png, properties: [:])?.write(to: FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch/launcher-one.png"))
        func light(_ degrees: Double, _ reach: Double) -> Double {
            let turn = degrees * .pi / 180
            return Double(rep.colorAt(x: Int(150 + sin(turn) * reach), y: Int(150 - cos(turn) * reach))?.usingColorSpace(.sRGB)?.redComponent ?? 0)
        }
        #expect(launcher.model.count == 1 && stride(from: 60.0, through: 300, by: 4).allSatisfy { light($0, reach) > 0.4 })
        #expect(light(180, LauncherRing.inner(1) - 10) < 0.2)
    }

    @Test func aLongNameStaysInTheMiddle() {
        #expect(LauncherController.Model.short("notes", within: 90) == "notes")
        let short = LauncherController.Model.short("bluetooth file exchange", within: 90)
        #expect(LauncherController.Model().pill("/Applications/Visual Studio Code.app", back: false, of: 8) == "vsc")
        #expect(short.hasPrefix("bluetooth") && short.hasSuffix("…") && short.count < 20)
    }

    /// Pictures to look at: few and many, one pointed at, and what changes them.
    @Test func asItLooks() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let apps = ["Notes", "Calendar", "Mail", "Maps", "Music", "Photos", "Reminders", "Calculator", "Weather", "Clock", "Books"].map { "/System/Applications/\($0).app" }
        for (name, count, target) in [("few", 3, 0), ("some", 7, 2), ("many", 11, 9), ("long", 5, 1), ("close", 5, -1), ("folders", 5, 5), ("inside", 5, 0)] {
            let (launcher, defaults, suite) = try make(count == 7 ? Array(apps.prefix(6)) + ["https://www.example.com"] : Array(apps.prefix(count)))
            defer { defaults.removePersistentDomain(forName: suite) }
            launcher.model.open = true
            launcher.model.running = [apps[0], apps[1]]
            launcher.model.stays = true
            if name == "long" { launcher.model.items[0] = "/Applications/Visual Studio Code.app" }
            if name == "folders" || name == "inside" {
                let id = try #require(launcher.model.makeFolder())
                launcher.model.folders[id]?.name = "work"
                launcher.model.folders[id]?.symbol = "briefcase"
                launcher.model.add(apps[5...9].map { URL(filePath: $0) }, in: id)
                if name == "inside" { launcher.model.inside = id } else { launcher.model.items.swapAt(4, 5) }
            }
            launcher.model.aim(target < 0 ? nil : target)
            for (view, size, file) in [(NSHostingView(rootView: AnyView(LauncherView(model: launcher.model).background(Color(white: 0.45)))), CGSize(width: 360, height: 360), "launcher-\(name)"),
                                       (NSHostingView(rootView: AnyView(LauncherEditor(model: launcher.model, files: { _ in }, close: {}, folder: launcher.model.inside, icons: name == "inside"))), LauncherEditor.size, "launcher-edit-\(name)")] {
                let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(file.hasPrefix("launcher-edit") ? 1200 : 200))
                try view.sharpRep()?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(file).png"))
            }
        }
    }

    /// Opened, closed and changed by the clicks macOS would give it (user's report, 2026-12-31: "i cannot customise or close").
    @Test func itOpensClosesAndChanges() async throws {
        let (launcher, defaults, suite) = try make(["/System/Applications/Notes.app", "/System/Applications/Mail.app", "/System/Applications/Maps.app"])
        defer { launcher.close(); editor()?.orderOut(nil); defaults.removePersistentDomain(forName: suite) }
        let model = launcher.model
        func ring() -> NSWindow? { NSApp.windows.first { $0.level == WindowLayers.dropRing && $0.isVisible && $0.canBecomeKey } }
        func editor() -> NSWindow? { NSApp.windows.first { $0.frame.size == LauncherEditor.size && $0.isVisible } }
        func pause(_ time: Int = 700) async throws { try await Task.sleep(for: .milliseconds(time)) }
        func click(_ window: NSWindow, _ x: CGFloat, _ y: CGFloat) async throws {
            let point = CGPoint(x: window.frame.minX + x, y: window.frame.maxY - y)
            // Along to whichever desktop is in front, and asked again while one slides in: the Mac may be in use.
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            var number = 0
            for _ in 0..<20 where number != window.windowNumber {
                var tries = 0
                number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
                while number > 0, number != window.windowNumber, tries < 30 { number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: number); tries += 1 }
                if number != window.windowNumber { try await pause(150) }
            }
            #expect(number == window.windowNumber, "a click at \(x), \(y) falls through")
            func event(_ type: NSEvent.EventType) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            }
            // Let go a moment later, as a hand does: a list waits for that inside the press.
            nonisolated(unsafe) let up = try event(.leftMouseUp)
            RunLoop.main.add(Timer(timeInterval: 0.08, repeats: false) { _ in MainActor.assumeIsolated { NSApp.postEvent(up, atStart: false) } }, forMode: .common)
            NSApp.sendEvent(try event(.leftMouseDown))
            try await pause(400)
        }
        func tap() async throws { launcher.handle(.launchPressed); launcher.handle(.launchReleased); try await pause() }

        try await tap()
        #expect(model.open && model.stays && ring()?.isKeyWindow == true)
        try await tap()
        #expect(!model.open)
        launcher.handle(.launchPressed)
        try await pause()
        #expect(model.open)
        #expect(!model.stays)
        launcher.handle(.launchCancelled)  // another shortcut
        #expect(!model.open)

        launcher.customise()
        try await pause(1200)
        let window = try #require(editor())
        try await click(window, 528, 60)  // the first one's ✕
        #expect(model.items.count == 2 && !model.items.contains { $0.hasSuffix("Notes.app") })
        try await click(window, 680, 100)  // the first of the Mac's apps
        #expect(model.items.count == 3 && defaults.stringArray(forKey: "launcherItems") == model.items)
        try await click(window, 680, 100)
        #expect(model.items.count == 2)
        // In the ring's picture: into a folder, where the same click adds to it, and back.
        let id = try #require(model.makeFolder())
        try await pause()
        // Another app was clicked in between: the first click back counts all the same
        let other = NSPanel(contentRect: CGRect(x: 40, y: 40, width: 80, height: 40), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        other.makeKeyAndOrderFront(nil)
        #expect(!window.isKeyWindow)
        try await click(window, 53, 227)
        other.orderOut(nil)
        #expect(model.folders[id]?.items.isEmpty == true && model.items.count == 3)
        // Its icons, by the one beside its name: the second is "work". Then the apps again.
        try await click(window, 57, 22)
        try await click(window, 673, 110)
        #expect(model.folders[id]?.symbol == "briefcase" && model.folders[id]?.items.isEmpty == true)
        try await click(window, 57, 22)
        try await click(window, 680, 100)
        #expect(model.folders[id]?.items.count == 1 && model.items.count == 3)
        try await click(window, 150, 130)
        try await click(window, 680, 100)
        #expect(model.folders[id]?.items.count == 1 && model.items.count == 4)
        // The first of five, dragged round the ring past two others.
        let before = model.items
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws {
            NSApp.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
        }
        let frame = window.frame
        try mouse(.leftMouseDown, 242, 197)
        for (x, y) in [(244, 215), (238, 260), (207, 305), (150, 325), (93, 305)] as [(CGFloat, CGFloat)] {
            try mouse(.leftMouseDragged, x, y)
            try await pause(40)
            if x == 238 {
                try window.contentView?.sharpRep()?.representation(using: .png, properties: [:])?
                    .write(to: FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch/launcher-drag.png"))
            }
        }
        try mouse(.leftMouseUp, 93, 305)
        try await pause()
        #expect(model.items == [before[1], before[2], before[0], before[3]] && defaults.stringArray(forKey: "launcherItems") == model.items && window.frame == frame)
        try await click(window, 430, 330)  // nothing there, but not the app behind either
        try await click(window, 705, 436)  // files: its own sheet, nothing frozen
        try await pause()
        let sheet = try #require(window.attachedSheet)
        #expect(NSApp.modalWindow == nil)
        window.endSheet(sheet, returnCode: .cancel)
        try await pause()
        try await click(window, 809, 22)
        #expect(editor() == nil)
        launcher.customise()
        try await pause()
        try await click(try #require(editor()), 791, 436)  // Done
        #expect(editor() == nil)
    }
}
