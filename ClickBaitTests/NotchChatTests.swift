import AppKit
import AVFoundation
import ClickBaitCore
import Foundation
import Testing
@testable import ClickBait

/// The notch's own chat against the real local model (opt-in: `TEST_RUNNER_CLICKBAIT_NOTCH_CHAT=<brain>`):
/// it answers, and a follow-up remembers the turn before.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] != nil))
struct NotchChatTests {
    @Test func remembersItsOwnTurns() async throws {
        let chat = NotchChat(folder: try temporaryFolder())
        chat.brain = { ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] ?? "" }
        func ask(_ text: String) async throws -> String {
            chat.send(text)
            let deadline = Date().addingTimeInterval(90)
            while chat.model.isBusy, Date() < deadline { try await Task.sleep(for: .milliseconds(200)) }
            return chat.model.messages.last?.text ?? ""
        }
        let first = try await ask("My cat is called Biscuit. Say hello to her in one short sentence.")
        let second = try await ask("What is my cat called? Answer with just the name.")
        print("NOTCH first: \(first)\nNOTCH second: \(second)")
        #expect(second.localizedCaseInsensitiveContains("biscuit"))
        chat.startNew()
        #expect(chat.model.messages.isEmpty)
    }

    @Test func searchesThisMac() async throws {
        let chat = NotchChat(folder: try temporaryFolder())
        chat.brain = { ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] ?? "" }
        let settings = AppSettings()
        chat.searchSettings = { (settings.notchNote, settings.visionOptions, nil) }
        chat.send("find shampoo videos")
        let deadline = Date().addingTimeInterval(90)
        while chat.model.isBusy, Date() < deadline { try await Task.sleep(for: .milliseconds(200)) }
        let reply = chat.model.messages.last
        print("NOTCH search: \(reply?.text ?? "-") [\(reply?.results.count ?? 0) results]")
        #expect((reply?.results.count ?? 0) > 0)
    }
}

/// Never the user's own chats.
private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "NotchChats-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

@MainActor
struct NotchChatsTests {
    private static let old = #"{"messages":[{"role":"user","text":"what's a monad?","results":[]},{"role":"assistant","text":"A pattern.","results":[]}],"turns":[{"role":"user","text":"what's a monad?"},{"role":"assistant","text":"A pattern."}]}"#

    @Test func severalChatsAreKeptPickedAndDeleted() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let single = folder.appending(path: "lookup-chat.json")
        try Self.old.write(to: single, atomically: true, encoding: .utf8)
        // The one chat from before is the first of them.
        let chat = NotchChat(folder: folder), model = chat.model
        #expect(model.messages.count == 2 && model.chats.map(\.title) == ["what's a monad?"])
        let first = try #require(model.chat)
        chat.startNew()
        #expect(model.messages.isEmpty && model.chats.count == 1 && model.chat != first)
        #expect(!FileManager.default.fileExists(atPath: single.path))
        model.addUser("plan a week in Lisbon")
        model.setAssistant("Day one: Alfama.")
        let second = try #require(model.chat)
        #expect(model.chatList.map(\.id) == [second, first])  // there before its answer is kept
        chat.pick(first)
        #expect(model.messages.map(\.text) == ["what's a monad?", "A pattern."] && model.chats.count == 2)
        chat.pick(second)
        #expect(model.messages.last?.text == "Day one: Alfama.")
        chat.rename(first, to: "  Monads ")
        #expect(NotchChat(folder: folder).model.chats.contains { $0.title == "Monads" })
        chat.pick(first)
        chat.pick(second)
        #expect(model.chats.contains { $0.title == "Monads" })  // its name outlives another look
        chat.rename(first, to: " ")
        #expect(model.chats.contains { $0.title == "what's a monad?" })
        // All there after a restart.
        #expect(Set(NotchChat(folder: folder).model.chats.map(\.id)) == [first, second])
        chat.delete(first)
        #expect(model.chats.map(\.id) == [second] && model.messages.count == 2)
        chat.delete(second)
        #expect(model.messages.isEmpty && NotchChat(folder: folder).model.chats.isEmpty)
    }

    /// "who dat" about a picture got a made-up name: the rule goes with every question while one is in the chat.
    @Test func questionsAboutAPictureCarryTheRule() {
        let shown = NotchChat.Turn(role: "user", text: "look", image: Data([1]))
        let said = NotchChat.Turn(role: "assistant", text: "Two footballers.", image: nil)
        let asked = NotchChat.Turn(role: "user", text: "who dat", image: nil)
        let seen = NotchChat.messages([shown, said, asked]).compactMap { $0["content"] as? String }
        #expect(seen[1].hasSuffix(NotchChat.pictureRule) && seen[3].hasSuffix(NotchChat.pictureRule))
        #expect(seen[2] == "Two footballers.")
        #expect(NotchChat.messages([asked]).last?["content"] as? String == "who dat")
    }

    @Test func unreadableChatsAreSetAsideNotWrittenOver() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try "not json".write(to: folder.appending(path: "lookup-chats.json"), atomically: true, encoding: .utf8)
        #expect(NotchChat(folder: folder).model.chats.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("lookup-chats-unreadable") })
    }
}

struct SoundFileTests {
    @Test func everyRecordingIsInTheApp() throws {
        for effect in SoundEffect.allCases {
            #expect(effect.recordings.isEmpty == (effect.kind == .bubble))
            for name in effect.recordings {
                let url = try #require(Bundle.main.url(forResource: name, withExtension: "wav"), "\(name)")
                let length = try AVAudioPlayer(contentsOf: url).duration
                #expect(length > 0.04 && length < 0.8, "\(name)")
            }
        }
    }
}
