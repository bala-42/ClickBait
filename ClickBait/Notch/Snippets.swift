import AppKit
import SwiftUI

/// Text you paste often (a second list in Toolbox's Clipboard, user's ask, 2026-12-26), kept on this Mac only.
@MainActor @Observable
final class Snippets {
    struct Snippet: Identifiable, Codable, Equatable {
        var id = UUID()
        let text: String
    }

    static let shared = Snippets(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "ClickBait/Clipboard/snippets.json"))
    private(set) var all: [Snippet]
    @ObservationIgnored private let file: URL

    init(file: URL) {
        self.file = file
        all = (try? JSONDecoder().decode([Snippet].self, from: Data(contentsOf: file))) ?? []
    }

    /// Newest first; one that's there already isn't added twice.
    func add(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !all.contains(where: { $0.text == text }) else { return }
        all.insert(Snippet(text: text), at: 0)
        save()
    }

    func remove(_ snippet: Snippet) {
        all.removeAll { $0.id == snippet.id }
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(all).write(to: file, options: .atomic)
        } catch { ToolHooks.say("couldn't save your snippets: \(error.localizedDescription)") }
    }
}

/// The snippets: a click pastes one into the app in front.
struct SnippetList: View {
    var snippets = Snippets.shared
    @State private var draft = ""
    @State private var asking: UUID?

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("", text: $draft, prompt: Text("Save text you use often").foregroundStyle(NotchPalette.tertiary), axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...4).onSubmit(add)
                Button("Save", action: add).buttonStyle(PaperButtonStyle(compact: true))
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Color.white.opacity(0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            if snippets.all.isEmpty {
                Text("Your address, a sign-off, a reply you keep writing. Click one here to paste it.")
                    .font(.system(size: 13)).foregroundStyle(NotchPalette.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView { VStack(spacing: 4) { ForEach(snippets.all) { row($0) } } }
            }
        }
    }

    private func add() {
        snippets.add(draft)
        draft = ""
    }

    private func row(_ snippet: Snippets.Snippet) -> some View {
        HStack(spacing: 8) {
            Button { ToolHooks.paste(snippet.text) } label: {
                Text(snippet.text.replacingOccurrences(of: "\n", with: " ")).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(snippet.text)
            .accessibilityHint("Pastes it into the app in front")
            if asking == snippet.id {
                AskDelete(question: "Delete?", yes: { asking = nil; snippets.remove(snippet) }, no: { asking = nil }).frame(width: 150)
            } else {
                Button { asking = snippet.id } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(NotchPalette.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete this snippet")
            }
        }
        .toolRow()
    }
}
