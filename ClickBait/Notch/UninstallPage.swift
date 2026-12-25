import AppKit
import SwiftUI

/// Uninstall, on its own card (user's ask, 2026-12-25: a file window dropping from the notch was
/// "so incoherent"): your apps, then what goes with the one you click, then Yes or No.
struct UninstallPage: View {
    @State var apps: [AppRemover.Installed]?
    @State var plan: AppRemover.Plan?
    @State private var looking: URL?
    @State private var moving = false
    @State private var search = ""

    var body: some View {
        Group {
            if let plan { asking(plan) } else { list }
        }
        .foregroundStyle(NotchPalette.text)
        .task {
            guard apps == nil else { return }
            try? await Task.sleep(for: .milliseconds(350))  // once the card has grown
            await load()
        }
    }

    private func load() async { apps = await Task.detached { AppRemover.installed() }.value }

    // MARK: Which app

    private var list: some View {
        let found = (apps ?? []).filter { search.isEmpty || $0.name.localizedStandardContains(search) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                TextField("Search \(apps?.count ?? 0) apps", text: $search).textFieldStyle(.plain)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10).frame(height: 26)
            .background(Color.white.opacity(0.45), in: Capsule())
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                    ForEach(found) { app in tile(app) }
                }
                if apps == nil { ProgressView().controlSize(.small).padding(.top, 60) }
                else if found.isEmpty { Text("No app by that name.").font(.system(size: 13)).padding(.top, 60) }
            }
        }
    }

    private func tile(_ app: AppRemover.Installed) -> some View {
        Button { look(at: app) } label: {
            VStack(spacing: 5) {
                Group { if let icon = app.icon { Image(decorative: icon, scale: 2).resizable() } else { Color.clear } }.frame(width: 44, height: 44).opacity(looking == app.url ? 0.3 : 1)
                    .overlay { if looking == app.url { ProgressView().controlSize(.small) } }
                Text(app.name).font(.system(size: 13)).lineLimit(1).truncationMode(.tail)
            }
            .padding(.horizontal, 6).frame(maxWidth: .infinity).frame(height: 82)
            .background(Color(hex: 0xFBDFE0).opacity(0.75), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .disabled(looking != nil)
        .help(app.name)
        .accessibilityLabel(app.name)
        .accessibilityHint("Shows what goes with it")
    }

    /// Adding up a big app's size takes a while: off the main thread.
    private func look(at app: AppRemover.Installed) {
        looking = app.url
        Task {
            let outcome = await Task.detached { AppRemover.plan(for: app.url) }.value
            looking = nil
            switch outcome {
            case .ready(let ready): plan = ready
            case .refused(let why): ToolHooks.say(why)
            }
        }
    }

    // MARK: What goes, and a yes

    private func asking(_ plan: AppRemover.Plan) -> some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(spacing: 6) {
                icon(plan.app, 84)
                Text(plan.name).font(.system(size: 18, weight: .bold)).lineLimit(2).multilineTextAlignment(.center)
                Text(ByteCountFormatter.string(fromByteCount: plan.bytes, countStyle: .file)).font(.system(size: 13)).foregroundStyle(Paper.soft)
                if !NSRunningApplication.runningApplications(withBundleIdentifier: plan.bundleID).isEmpty {
                    Text("Open now. It quits first.").font(.system(size: 13)).multilineTextAlignment(.center)
                }
            }
            .frame(width: 170).frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 8) {
                Text("What goes").font(.system(size: 13, weight: .semibold))
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach([plan.app] + plan.leftovers, id: \.self) { item in
                            HStack {
                                Text(item.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(item.deletingLastPathComponent().lastPathComponent).foregroundStyle(Paper.soft).lineLimit(1)
                            }
                            .toolRow()
                            .help(item.path)
                        }
                    }
                }
                Group {
                    if moving { HStack { ProgressView().controlSize(.small); Text("Moving to the Trash…").font(.system(size: 13)); Spacer() }.padding(.leading, 9) }
                    else { AskDelete(question: "Move it all to the Trash?", yes: { remove(plan) }, no: { self.plan = nil }) }
                }
                .frame(height: 36)
                .background(Color.white.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func remove(_ plan: AppRemover.Plan) {
        moving = true
        Task {
            ToolHooks.say(await AppRemover.remove(plan))
            moving = false
            self.plan = nil
            await load()
        }
    }

    private func icon(_ app: URL, _ size: CGFloat) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: size, height: size).accessibilityHidden(true)
    }
}
