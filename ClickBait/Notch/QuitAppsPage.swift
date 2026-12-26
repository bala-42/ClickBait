import AppKit
import SwiftUI

/// Every open app, to quit one, all, or all but the one in front (Toolbox, user's ask,
/// 2026-12-26). A normal quit: an app with unsaved work still asks.
struct QuitAppsPage: View {
    @State private var apps = QuitAppsPage.open()
    @State private var front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    @State private var leaving: Set<pid_t> = []
    @State private var asking: [NSRunningApplication]?

    /// Those in the Dock, by name; Finder and Deckhand stay.
    static func open() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !["com.apple.finder", Bundle.main.bundleIdentifier].contains($0.bundleIdentifier) && !$0.isTerminated }
            .sorted { ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending }
    }

    var body: some View {
        Group {
            if apps.isEmpty {
                EmptyNote(symbol: "checkmark.circle", title: "Nothing else is open", words: "Apps you open show here, to quit one or all at once.")
            } else {
                VStack(spacing: 10) {
                    ScrollView { VStack(spacing: 4) { ForEach(apps, id: \.processIdentifier) { row($0) } } }
                    Group {
                        if let asking {
                            AskDelete(question: asking.count == 1 ? "Quit \(asking[0].localizedName ?? "it")?" : "Quit \(asking.count) apps?",
                                      yes: { self.asking = nil; quit(asking) }, no: { self.asking = nil })
                        } else { buttons }
                    }
                    .frame(height: 36)
                }
            }
        }
        .foregroundStyle(NotchPalette.text)
        .task {
            while !Task.isCancelled {
                (apps, front) = (Self.open(), NSWorkspace.shared.frontmostApplication?.processIdentifier)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Spacer()
            if apps.count > 1, let first = apps.first(where: { $0.processIdentifier == front }) {
                Button("Quit all but \(first.localizedName ?? "the front one")") { asking = apps.filter { $0 != first } }
            }
            Button("Quit all") { asking = apps }
        }
        .buttonStyle(PaperButtonStyle())
        .lineLimit(1)
    }

    private func row(_ app: NSRunningApplication) -> some View {
        HStack(spacing: 10) {
            if let icon = app.icon { Image(nsImage: icon).resizable().frame(width: 22, height: 22).accessibilityHidden(true) }
            Text(app.localizedName ?? "App").lineLimit(1)
            if app.processIdentifier == front { Text("In front").foregroundStyle(NotchPalette.secondary) }
            Spacer()
            Button(leaving.contains(app.processIdentifier) ? "Quitting…" : "Quit") { quit([app]) }
                .buttonStyle(PaperButtonStyle(compact: true))
                .disabled(leaving.contains(app.processIdentifier))
                .accessibilityLabel("Quit \(app.localizedName ?? "app")")
        }
        .toolRow()
    }

    private func quit(_ chosen: [NSRunningApplication]) {
        let ids = Set(chosen.map(\.processIdentifier))
        leaving.formUnion(ids)
        for app in chosen { app.terminate() }
        Task {
            for _ in 0..<20 where chosen.contains(where: { !$0.isTerminated }) { try? await Task.sleep(for: .milliseconds(250)) }
            leaving.subtract(ids)
            apps = Self.open()
            let left = chosen.filter { !$0.isTerminated }.compactMap(\.localizedName)
            if !left.isEmpty { ToolHooks.say("\(left.count > 2 ? "\(left.count) apps are" : left.joined(separator: " and ") + (left.count == 1 ? " is" : " are")) still open, maybe asking about unsaved work") }
        }
    }
}
