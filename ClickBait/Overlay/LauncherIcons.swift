import SwiftUI

/// The icons a launcher folder can wear (user's ask, 2026-12-31): Apple's own symbols, each under its word, found by that or
/// by the others beside it.
struct LauncherIcons: View {
    /// The one worn; nil for small icons of what's inside.
    let chosen: String?
    let choose: (String?) -> Void
    @State private var search = ""

    static let all: [(symbol: String, words: String)] = [
        ("briefcase", "work office job business"), ("hammer", "tools build make utilities"), ("chevron.left.forwardslash.chevron.right", "code developer programming"),
        ("terminal", "terminal shell command"), ("paintpalette", "design art colour color"), ("pencil", "writing edit notes"), ("doc.text", "documents files papers"),
        ("folder", "files folder"), ("book", "reading books"), ("graduationcap", "study school university learn"), ("brain", "thinking ideas ai"), ("lightbulb", "ideas light"),
        ("music.note", "music songs audio"), ("headphones", "audio podcasts listen"), ("film", "video films movies"), ("tv", "tv shows streaming"), ("camera", "camera photography"),
        ("photo", "photos pictures images"), ("gamecontroller", "games play"), ("message", "chat messages talk"), ("envelope", "mail email post"), ("phone", "calls phone"),
        ("person.2", "people friends social team"), ("globe", "web internet browser"), ("link", "links web"), ("cart", "shopping buy shop"), ("creditcard", "money bank pay finance"),
        ("chart.bar", "charts finance numbers stats"), ("calendar", "calendar plans dates"), ("clock", "time clock"), ("checklist", "tasks to-do lists"), ("house", "home house"),
        ("airplane", "travel flights holiday"), ("car", "car drive"), ("map", "maps places"), ("fork.knife", "food cooking recipes"), ("cup.and.saucer", "coffee break tea"),
        ("heart", "health favourites love"), ("figure.run", "fitness sport running"), ("moon", "sleep night"), ("sun.max", "day morning weather"), ("leaf", "nature garden green"),
        ("pawprint", "pets animals"), ("star", "favourites star"), ("bolt", "quick power energy"), ("sparkles", "ai magic new"), ("lock", "private security passwords"),
        ("gearshape", "settings system"), ("wrench.and.screwdriver", "repair fix utilities"), ("shippingbox", "boxes parcels orders"), ("tray", "inbox later"), ("archivebox", "archive old storage"),
    ]
    static func word(_ words: String) -> String { words.split(separator: " ").first.map(String.init) ?? words }

    private var found: [(symbol: String, words: String)] { search.isEmpty ? Self.all : Self.all.filter { $0.words.localizedCaseInsensitiveContains(search) } }

    var body: some View {
        VStack(spacing: 4) {
            LauncherSearch(prompt: "Search icons", text: $search) { if let first = found.first { choose(first.symbol) } }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                    if search.isEmpty { one(nil, "contents") }
                    ForEach(found, id: \.symbol) { one($0.symbol, Self.word($0.words)) }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private func one(_ symbol: String?, _ word: String) -> some View {
        let on = symbol == chosen
        return Button { choose(symbol) } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol ?? "square.grid.2x2").font(.system(size: 19)).frame(height: 26)
                Text(word).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(on ? .white : .black)
            .frame(maxWidth: .infinity).frame(height: 54)
            .background(on ? CompanionTone.idle.color : .clear, in: RoundedRectangle(cornerRadius: Look.Corner.tile, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol == nil ? "Small icons of what's inside" : word)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The search field over a column of the launcher's window.
struct LauncherSearch: View {
    let prompt: String
    @Binding var text: String
    let submit: () -> Void

    var body: some View {
        TextField(prompt, text: $text).textFieldStyle(.plain).font(.system(size: 14))
            .onSubmit(submit)
            .padding(.horizontal, 10).frame(height: 28)
            .background(.black.opacity(0.1), in: RoundedRectangle(cornerRadius: Look.Corner.tile, style: .continuous))
            .padding([.horizontal, .top], 8)
    }
}
