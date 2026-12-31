import ClickBaitCore
import Foundation

/// `WritingMemory` on disk: `~/Library/Application Support/ClickBait/writing.json`, readable by this account only. Nothing goes
/// in unless "Remember how I write" is on; it's given only to the model on this Mac, and Settings shows and deletes it.
@MainActor @Observable
final class WritingStore {
    static let shared = WritingStore(url: URL.applicationSupportDirectory.appending(path: "ClickBait/writing.json"))

    private(set) var memory: WritingMemory
    @ObservationIgnored private let url: URL

    init(url: URL) {
        self.url = url
        memory = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(WritingMemory.self, from: $0) } ?? WritingMemory()
    }

    func add(_ text: String, app: String?) {
        if memory.add(text, app: app, at: Date()) { save() }
    }

    func remove(_ id: UUID) {
        memory.remove(id)
        save()
    }

    func deleteAll() {
        memory = WritingMemory()
        try? FileManager.default.removeItem(at: url)
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(memory).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            Log.app.error("Writing memory not saved: \(error.localizedDescription, privacy: .public)")
        }
    }
}
