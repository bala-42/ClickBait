import AppKit
import SwiftUI
import Testing
@testable import ClickBait

/// Studio's prompter with a sample script, to look at (ClickBaitTests-studio).
@MainActor
struct StudioRenderTests {
    @Test func prompterDraws() throws {
        let studio = StudioModel.shared
        let saved = studio.text
        defer { studio.text = saved }
        studio.text = "# Try ClickBait\nHi, I'm Bala, and this is ClickBait.\nA little triangle that lives by your cursor.\n\n# The notch\nIt runs on this Mac.\n\n# Studio\nA mirror and a prompter.\n\n# Wrap up\nBye for now."
        defer { studio.cuesOpen = false; studio.level = 0 }
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-studio")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, level, cues) in [("prompter-rest", 0.0, false), ("prompter-voice", 0.85, false), ("prompter-cues", 0.3, true)] {
            studio.level = level
            studio.cuesOpen = cues
            studio.shown = true
            let height = studio.size.height + PrompterController.below(studio)
            let view = PrompterView(studio: studio).frame(height: height).padding(30).background(Color(red: 0.35, green: 0.37, blue: 0.75))
            let host = NSHostingView(rootView: view)
            host.frame.size = host.fittingSize
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let rep = try #require(host.sharpRep())
            try rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png"))
        }
    }

    @Test func theDefaultScriptIsAOneMinutePitch() throws {
        let studio = StudioModel.shared, saved = (studio.text, studio.name, studio.mode), (notch, _) = try NotchDeckTests().makeNotch()
        defer { (studio.text, studio.name, studio.mode) = saved }
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-studio")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        studio.mode = .prompter
        studio.text = ""
        try #require(notch.snapshot(.expanded, tab: .mirror, tool: .main)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "script-empty.png"))
        studio.usePitch()
        try #require(notch.snapshot(.expanded, tab: .mirror, tool: .main)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "script-pitch.png"))
        #expect(studio.script.cues.map(\.title) == ["The problem", "Meet Deckhand", "What it does", "For presenting", "Private", "The close"])
        // 2.5 words a second, the prompter's own pace.
        let seconds = Double(studio.script.readable.split(whereSeparator: \.isWhitespace).count) / 2.5
        #expect((50...70).contains(seconds), "\(seconds) s")
    }

    @Test func switchDraws() throws {
        let row = HStack(spacing: 20) {
            StudioSwitch(mode: .constant(.mirror))
            StudioSwitch(mode: .constant(.prompter))
        }.padding(20).background(Color.black)
        let host = NSHostingView(rootView: row)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.sharpRep())
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-studio")
        try rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "switch.png"))
    }
}

/// Studio's own script picker, filled from this Mac, to look at (ClickBaitTests-studio/picker.png).
@MainActor
struct ScriptPickerRenderTests {
    @Test func pickerDraws() async throws {
        let view = ScriptPicker(studio: .shared) {}.frame(width: 420, height: 236).padding(12).background(Color(white: 0.08))
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        try await Task.sleep(for: .seconds(3))  // the Spotlight search
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.sharpRep())
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-studio")
        try rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "picker.png"))
    }
}

/// The floating (unpinned) prompter, to look at its corners (ClickBaitTests-studio/floating.png).
@MainActor
struct FloatingRenderTests {
    @Test func floatingDraws() throws {
        let studio = StudioModel.shared
        let saved = (studio.floating, studio.shown)
        defer { studio.floating = saved.0; studio.shown = saved.1 }
        studio.floating = true
        studio.shown = true
        let view = PrompterView(studio: studio).frame(height: studio.size.height).padding(30).background(Color(red: 0.35, green: 0.37, blue: 0.75))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try #require(renderer.nsImage)
        let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-studio")
        try rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "floating.png"))
    }
}
