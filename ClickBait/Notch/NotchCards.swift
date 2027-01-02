import ClickBaitCore
import SwiftUI

/// The open notch: the cards from the user's own mockups ("Deckhand / Notch study", 2026-11-30, 2×),
/// presented as they chose on 2026-12-25: the selected card open in the middle, in a dotted panel
/// hanging from the notch, the others fanned out at its sides. A card opens on its front page
/// (a headline and outlined buttons); the buttons open the tool in it.
enum DeckLayout {
    /// A card waiting at the side: HeyClicky's card (562 × 416, corners 28, in its 1.1.7 video), small.
    static let tile = CGSize(width: 160, height: 118)
    /// The mockup's open card (528 × 300) grown to hold Studio, the tightest tool.
    static let card = CGSize(width: 640, height: 364)
    static let corner: CGFloat = 26
    /// The open card's top, with its line; its page is under it.
    static let strip: CGFloat = 59
    /// Every page's margins, the header's line among them, so everything starts and ends at the same place (user's ask, 2026-12-28).
    static let page = EdgeInsets(top: 16, leading: 20, bottom: 20, trailing: 20)
    /// The dotted panel around the open card.
    static let housing: CGFloat = card.width + 88
    /// The whole fan: with the round buttons beside it, it just fits a MacBook's screen.
    static let size = (width: 1400.0, height: 436.0)

    /// A page starts under the camera, or just inside the panel without one.
    static func top(_ notch: Rect?) -> CGFloat { CGFloat(notch?.height ?? 12) }
    /// The open card sits in the middle of its panel, clear of the camera (user's ask, 2026-12-25).
    static func cardTop(_ top: CGFloat) -> CGFloat { max(top, (size.height - card.height) / 2) }
}

extension NotchController.Model.Tab {
    /// The user's colours (2026-12-28, muted 2026-12-30), warm left of Home and cool right of it, in pastels
    /// under black ink; jobs and pages are slate.
    var note: Color {
        switch self {
        case .toolbox: Color(hex: 0xDB897B)  // soft coral
        case .music: Color(hex: 0xE4B78E)  // apricot
        case .shelf: Color(hex: 0xEAD584)  // butter
        case .home: Color(hex: 0xF3AEC8)  // pink
        case .ask: Color(hex: 0xA3C1D9)
        case .mirror: Color(hex: 0xA7C8B0)  // mint
        case .monitor: Color(hex: 0xC7B0D7)
        default: Color(hex: 0xD5D9E0)
        }
    }
}

extension BackgroundJobs.Entry {
    var isDone: Bool { if case .done = job.status { true } else { false } }
    var state: String {
        switch job.status {
        case .working: "Working"
        case .done: "Ready"
        case .failed: "Didn't finish"
        case .stopped: "Stopped"
        }
    }
}

extension NotchController.Model {
    var working: Int { jobs.filter(\.job.isWorking).count }
    /// A job's card is on a cutting mat in its task's colour; the others have none.
    func mat(_ card: Tab) -> Color? { job(card)?.job.kind.tone.color }
    func job(_ card: Tab) -> BackgroundJobs.Entry? {
        guard case .job(let id) = card else { return nil }
        return jobs.first { $0.id == id }
    }
    var ready: Int { jobs.filter { if case .done = $0.job.status { true } else { false } }.count }
}

/// The other cards, fanned out: up to four each side of the open one, smaller and tilting
/// further as they go out, then a pill with how many more. One clicked or swiped to slides under the middle as it opens there.
struct DeckFan: View {
    let model: NotchController.Model
    let music: MusicBridge
    let open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let deck = model.deck, front = deck.firstIndex(of: model.tab) ?? 0, there = open && model.fan == nil
        ZStack(alignment: .top) {
            ForEach(Array(deck.enumerated()), id: \.element) { index, card in
                let away = index - front, four = (away < 0 ? front : deck.count - 1 - front) > 3
                let place = Self.place(away, out: there, four: four), lifted = model.hovered == card && away != 0 && !model.sliding
                DeckTile(card: card, words: words(card), job: model.job(card), blank: away == 0 && there) { model.browse(card) }
                    // Under the pointer it comes forward: bigger, and tilted a little further.
                    .scaleEffect(lifted ? Self.lift.scale : 1)
                    .rotationEffect(.degrees(lifted && !reduceMotion ? Double(away.signum()) * -Self.lift.tilt : 0))
                    .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.6), value: lifted)
                    // In from the window's edge too, inside what the pointer is over: that stays where the card rests.
                    // Moved with the card, it left the pointer, came back and lifted again without end (freezes of
                    // seconds, 2026-12-26).
                    .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.6)) {
                        $0.offset(lifted ? Self.inside(Self.inward(x: place.x, y: place.y, scale: place.scale, tilt: place.tilt), scale: place.scale, tilt: place.tilt) : .zero)
                    }
                    .contentShape(Rectangle())
                    .onHover { inside in if inside { model.hovered = card } else if model.hovered == card { model.hovered = nil } }
                    .opacity(place.shown ? 1 : 0)
                    .animation(reduceMotion ? nil : Look.Motion.open, value: place.shown)
                    .scaleEffect(place.scale)
                    .rotationEffect(.degrees(place.tilt))
                    .offset(x: place.x, y: place.y)
                    .zIndex(lifted ? 1 : Double(-abs(away)))
                    .allowsHitTesting(place.shown)
                    .accessibilityHidden(!place.shown)
                    // All at once, with the panel; closing, the same way back.
                    .animation(reduceMotion ? nil : Look.Motion.open, value: there)
            }
            // A file dragged to the notch opens Inventory, so Lookup's card at the side takes it too. Its
            // own upright area: a drag isn't found in a turned view.
            if let index = deck.firstIndex(of: .ask), there, index != front {
                let away = index - front, place = Self.place(away, out: true, four: (away < 0 ? front : deck.count - 1 - front) > 3)
                if place.shown {
                    Color.clear
                        .frame(width: DeckLayout.tile.width * place.scale, height: DeckLayout.tile.height * place.scale)
                        .catchesDrops { over in if over { model.hovered = .ask } else if model.hovered == .ask { model.hovered = nil } }
                            drop: { model.drop(toAsk: $0) }
                        .offset(x: place.x, y: place.y + DeckLayout.tile.height * (1 - place.scale) / 2)
                        .accessibilityHidden(true)
                }
            }
            ForEach([-1, 1], id: \.self) { side in
                let more = Self.more(side, front: front, count: deck.count), shown = there && more > 0
                MorePill(count: more, side: side) {
                    if let next = NotchDeck.card(from: model.tab, by: side * (Self.most + 1), in: model.deck) { model.browse(next) }
                }
                .opacity(shown ? 1 : 0)
                // The middle of the gap between the panel and the fan, where it's seen.
                .offset(x: CGFloat(side) * 440, y: there ? 96 : -40)
                .zIndex(2)
                .allowsHitTesting(shown)
                .accessibilityHidden(!shown)
                .animation(reduceMotion ? nil : Look.Motion.open, value: shown)
            }
        }
        .frame(width: DeckLayout.size.width, height: DeckLayout.size.height, alignment: .top)
        .animation(reduceMotion ? nil : Look.Motion.open, value: model.tab)
    }

    /// How a card under the pointer comes forward.
    static let lift = (scale: 1.12, tilt: 4.0)
    /// Room kept around it for its shadow and the spring's overshoot.
    static let room: CGFloat = 16
    /// How far a lifted card moves in, so it isn't cut off where the window ends (user's report, 2026-12-26).
    static func inward(x: CGFloat, y: CGFloat, scale: CGFloat, tilt: Double) -> CGSize {
        let turn = (abs(tilt) + lift.tilt) * .pi / 180, half = scale * lift.scale / 2
        let wide = (DeckLayout.tile.width * cos(turn) + DeckLayout.tile.height * sin(turn)) * half
        let high = (DeckLayout.tile.height * cos(turn) + DeckLayout.tile.width * sin(turn)) * half
        let middle = y + DeckLayout.tile.height / 2
        let side = max(abs(x) + wide + room - DeckLayout.size.width / 2, 0)
        return CGSize(width: x < 0 ? side : -side,
                      height: max(high - middle, 0) - max(middle + high + room - DeckLayout.size.height, 0))
    }

    /// The same move, for a view that is then scaled and turned to its place.
    static func inside(_ move: CGSize, scale: CGFloat, tilt: Double) -> CGSize {
        let turn = tilt * .pi / 180
        return CGSize(width: (move.width * cos(turn) + move.height * sin(turn)) / scale,
                      height: (move.height * cos(turn) - move.width * sin(turn)) / scale)
    }

    /// The most cards a side shows.
    static let most = 4
    /// How many it doesn't.
    static func more(_ side: Int, front: Int, count: Int) -> Int { max((side < 0 ? front : count - 1 - front) - most, 0) }

    /// `four`: closer together, for one more on that side.
    static func place(_ away: Int, out: Bool, four: Bool) -> (x: CGFloat, y: CGFloat, scale: CGFloat, tilt: Double, shown: Bool) {
        let side = CGFloat(away.signum())
        guard out else { return (side * 260, -60, 0.4, Double(side) * -30, false) }
        return switch abs(away) {
        case 0: (0, 159, DeckLayout.card.width / DeckLayout.tile.width, 0, false)
        case 1 where four: (side * 448, 312, 0.88, Double(side) * -6, true)
        case 2 where four: (side * 512, 210, 0.82, Double(side) * -11, true)
        case 3 where four: (side * 574, 112, 0.76, Double(side) * -16, true)
        case 4 where four: (side * 630, 18, 0.7, Double(side) * -21, true)
        case 1: (side * 456, 284, 1, Double(side) * -8, true)
        case 2: (side * 540, 150, 0.9, Double(side) * -15, true)
        case 3: (side * 614, 26, 0.8, Double(side) * -22, true)
        default: (side * 650, -60, 0.6, Double(side) * -28, false)
        }
    }

    private func words(_ card: NotchController.Model.Tab) -> (name: String, status: String) {
        let name = card.cardName ?? ""
        switch card {
        case .job(let id):
            let entry = model.jobs.first { $0.id == id }
            return (entry?.job.question ?? name, entry?.state ?? "")
        case .home: 
            let counts = [(model.working, "working"), (model.ready, "ready")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
            return (name, counts.isEmpty ? Date.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) : counts.joined(separator: ", "))
        case .mirror: return (name, "Mirror / prompt")
        case .shelf: return (name, "Shelf & notes")
        case .ask: return (name, "Ask & find")
        case .music: return (name, music.hasTrack ? "Now playing" : "Nothing playing")
        case .toolbox: return (name, ScreenRecorder.shared.recording ? "Recording" : NotchTimerClock.shared.running ? "Timer running" : "\(ToolCard.allCases.count) tools")
        case .monitor: return (name, MonitorModel.shared.live ? "Watching a window" : "Keep an eye")
        default: return (name, "")
        }
    }
}

/// "2 more" past the outermost card (user's ask, 2026-12-25; HeyClicky's edge deck has one): a click
/// brings up the next of them.
private struct MorePill: View {
    let count: Int
    let side: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if side < 0 { Image(systemName: "chevron.left") }
                Text("\(count) more").contentTransition(.numericText())
                if side > 0 { Image(systemName: "chevron.right") }
            }
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(Color(hex: 0x141518))
            .fixedSize()
            .padding(.horizontal, 12).frame(height: 36)
            .background(.white, in: Capsule())
            .overlay(Capsule().strokeBorder(.black.opacity(0.14), lineWidth: 1))
            .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
            .contentShape(Capsule())
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityLabel("\(count) more \(count == 1 ? "card" : "cards") on the \(side < 0 ? "left" : "right")")
    }
}

private struct DeckTile: View {
    let card: NotchController.Model.Tab
    let words: (name: String, status: String)
    let job: BackgroundJobs.Entry?
    let blank: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if let job { JobTile(entry: job, blank: blank) } else {
                CardTile(symbol: card.symbol, status: words.status, name: words.name, color: card.note, blank: blank)
            }
        }
            .buttonStyle(PlayerPressStyle())
            .accessibilityLabel("\(words.name), \(words.status)")
    }
}

/// A small card, waiting at the side: a strip with its icon, its name in the middle and a few words under that.
struct CardTile: View {
    let symbol: String
    let status: String
    let name: String
    let color: Color
    /// Only its colour: its words would stretch while it's as large as an open card.
    var blank = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 24)
                .opacity(blank ? 0 : 1)
                .background(Paper.ink.opacity(blank ? 0 : 0.1))
            VStack(spacing: 4) {
                Text(name).font(.system(size: 24, weight: .bold)).lineLimit(3).minimumScaleFactor(0.6)
                if !status.isEmpty { Text(status.lowercased()).font(.system(size: 13, weight: .medium)).foregroundStyle(Paper.soft).lineLimit(1).minimumScaleFactor(0.85) }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(blank ? 0 : 1)
        }
        // Away before it's large, back once it's small.
        .animation(reduceMotion ? nil : blank ? .easeOut(duration: 0.08) : .easeIn(duration: 0.16).delay(0.16), value: blank)
        .foregroundStyle(Paper.ink)
        .frame(width: DeckLayout.tile.width, height: DeckLayout.tile.height)
        .background { ZStack { color; PaperGrain().opacity(blank ? 0 : 1) } }
        .environment(\.colorScheme, .light)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
        .contentShape(Rectangle())
    }
}

/// A background job, waiting at the side (user's ask, 2026-12-25: the plain card didn't say enough):
/// how it's going on a strip in the task's colour, where no neighbour covers it, then what it is and
/// what was asked, on its mat.
private struct JobTile: View {
    let entry: BackgroundJobs.Entry
    let blank: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tone = entry.job.kind.tone.color, shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: entry.job.kind.symbol).font(.system(size: 14, weight: .bold))
                Spacer(minLength: 4)
                Text(entry.state.lowercased()).font(.system(size: 14, weight: .bold)).lineLimit(1)
                if !entry.job.isWorking {
                    Image(systemName: entry.isDone ? "checkmark" : "exclamationmark").font(.system(size: 12, weight: .heavy))
                }
            }
            .foregroundStyle(Color(hex: 0x141518))
            .padding(.horizontal, 12).frame(height: 28)
            .background(tone)
            // The next card covers the bottom of the outermost: all of it sits above that.
            VStack(spacing: 4) {
                CapsuleProgressBar(progress: entry.progress, tone: tone).opacity(entry.job.isWorking ? 1 : 0).padding(.vertical, 4)
                Text(entry.job.kind.title).font(.system(size: 24, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                Text(entry.job.question).font(.system(size: 14, weight: .medium)).foregroundStyle(Paper.ink.opacity(0.85))
                    .lineLimit(1)
            }
            .foregroundStyle(Paper.ink)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .opacity(blank ? 0 : 1)
        .animation(reduceMotion ? nil : blank ? .easeOut(duration: 0.08) : .easeIn(duration: 0.16).delay(0.16), value: blank)
        .frame(width: DeckLayout.tile.width, height: DeckLayout.tile.height)
        .background { CuttingMat(tone: tone, ruled: false) }
        .environment(\.colorScheme, .dark)
        .clipShape(shape)
        .overlay(shape.strokeBorder(tone, lineWidth: 1.5))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
        .contentShape(Rectangle())
    }
}

/// The open card's frame: its icon and name over a line, `extras` and ✕ on the right.
struct OpenCard<Extras: View, Content: View>: View {
    let card: NotchController.Model.Tab
    let title: String
    let closeLabel: String
    var closeSymbol = "xmark"
    var symbol: String?
    /// A job's: a cutting mat in this colour.
    var mat: Color?
    let onClose: () -> Void
    @ViewBuilder let extras: Extras
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            CardStrip(card: card, title: title, closeLabel: closeLabel, closeSymbol: closeSymbol, symbol: symbol, accent: mat, onClose: onClose) { extras }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(Paper.ink)
        .frame(width: DeckLayout.card.width, height: DeckLayout.card.height)
        .background { if let mat { CuttingMat(tone: mat) } else { ZStack { card.note; PaperGrain() } } }
        .environment(\.colorScheme, mat == nil ? .light : .dark)
        .clipShape(RoundedRectangle(cornerRadius: DeckLayout.corner, style: .continuous))
    }
}

/// The top of an open card, and of Lookup's chat: its symbol and name, the buttons, the line.
struct CardStrip<Extras: View>: View {
    let card: NotchController.Model.Tab
    let title: String
    let closeLabel: String
    var closeSymbol = "xmark"
    /// Instead of the card's own (a job's, by its task).
    var symbol: String?
    /// Its symbol's and line's colour, when not the ink's.
    var accent: Color?
    let onClose: () -> Void
    @ViewBuilder let extras: Extras

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol ?? card.symbol).font(.system(size: 21, weight: .medium)).frame(width: 28, alignment: .leading)
                .foregroundStyle(accent.map(AnyShapeStyle.init) ?? AnyShapeStyle(.foreground))
            Text(title).font(.system(size: 13.5, weight: .bold)).tracking(card == .home ? 0 : 1.2).lineLimit(1)
            Spacer()
            extras
            Button(action: onClose) {
                Image(systemName: closeSymbol).font(.system(size: 13, weight: .heavy)).frame(width: 28, height: 28).contentShape(Rectangle())
                    .padding(.horizontal, -4)  // as wide as the others beside it, and easier to hit
            }
            .buttonStyle(PlayerPressStyle())
            .help(closeLabel)
            .accessibilityLabel(closeLabel)
        }
        .padding(.leading, DeckLayout.page.leading)
        .padding(.trailing, DeckLayout.page.trailing - 4)  // the last button's symbol, not its edge, ends with the line
        .frame(height: DeckLayout.strip - 1)
        CardLine(color: accent).padding(.horizontal, DeckLayout.page.leading)
    }
}

struct CardLine: View {
    var color: Color?
    @Environment(\.stripInk) private var ink

    var body: some View {
        // A job's cutting mat keeps its cut line.
        if let color { Rectangle().fill(color.opacity(0.8)).frame(height: 1).accessibilityHidden(true) } else {
            DottedLine().foregroundStyle((ink ?? Paper.ink).opacity(0.6)).frame(height: 1)
        }
    }
}

/// The outlined button on an open card.
struct CardButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        configuration.label
            .font(.system(size: 14, weight: .bold)).lineLimit(1)
            .padding(.horizontal, 20)
            .frame(minWidth: 160).frame(height: 44)
            .background(Paper.ink.opacity(configuration.isPressed ? 0.16 : 0), in: shape)
            .overlay(shape.strokeBorder(Paper.ink, lineWidth: 1.2))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
    }
}

/// A small line, the headline and a sentence: the top of every front page.
private struct CardWords: View {
    let label: String
    let title: String
    let words: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label.uppercased()).font(.system(size: 13, weight: .bold)).tracking(1)
            Text(title).font(.system(size: 28, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            Text(words).font(.system(size: 15.5)).lineLimit(3).padding(.top, 8)
        }
    }
}

/// A card's front page: what it's for over big tiles that fill the rest (`CardChoice`).
struct CardFront<Tiles: View>: View {
    let label: String
    let title: String
    let words: String
    @ViewBuilder let tiles: Tiles

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            CardWords(label: label, title: title, words: words)
            HStack(spacing: 12) { tiles }.frame(maxHeight: .infinity)
        }
        .cardTool()
    }
}

/// A lighter box on a card.
struct CardBox: ViewModifier {
    var lit = false
    func body(content: Content) -> some View {
        content.paperPanel(Color.white.opacity(lit ? 0.6 : 0.36), corner: 18)
    }
}

/// One of a front page's big buttons: its symbol, its name and a few words.
struct CardChoice: View {
    let symbol: String
    let title: String
    let words: String
    /// Half as high: two share one place.
    let small: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: String, _ symbol: String, _ words: String, small: Bool = false, action: @escaping () -> Void) {
        (self.title, self.symbol, self.words, self.small, self.action) = (title, symbol, words, small, action)
    }

    var body: some View {
        Button(action: action) {
            Group {
                if small {
                    HStack(spacing: 8) {
                        Image(systemName: symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(Paper.ink).frame(width: 24)
                            .contentTransition(.symbolEffect(.replace))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(title).font(.system(size: 16, weight: .bold))
                            Text(words).font(.system(size: 13)).foregroundStyle(Paper.soft)
                        }
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .contentTransition(reduceMotion ? .opacity : .numericText())
                    }
                    .padding(.horizontal, 12)
                    .animation(Look.Motion.reveal, value: [symbol, title, words])
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Image(systemName: symbol).font(.system(size: 28, weight: .medium)).foregroundStyle(Paper.ink).frame(height: 34)
                        Spacer(minLength: 0)
                        Text(title).font(.system(size: 18, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                        Text(words).font(.system(size: 13)).foregroundStyle(Paper.soft).lineLimit(2, reservesSpace: true)
                            .multilineTextAlignment(.leading).minimumScaleFactor(0.85)
                    }
                    .padding(16)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: small ? .leading : .topLeading)
            .modifier(CardBox(lit: hovering))
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityHint(words)
    }
}

/// Lookup's front: ask here, typed or spoken; sending it brings up the chat.
struct LookupFront: View {
    let model: NotchController.Model

    var body: some View {
        let last = model.chat.messages.last { $0.role == .user && !$0.text.isEmpty }?.text
        // Choosing a skill, the box has the whole card, so what each one does can be read.
        let choosing = model.tool != .main && !ChatSkill.matching(model.chat.draft, among: model.chat.skills.all).isEmpty
        HStack(spacing: 16) {
            if !model.chat.chatList.isEmpty { LookupChats(model: model) }
            VStack(alignment: .leading, spacing: 0) {
                if !choosing { CardWords(label: "Ask & find", title: last == nil ? "What do you want to know?" : "Pick up where you left off",
                          words: last.map { "You asked: \($0)" } ?? "Ask a question, type “find …” to look on this Mac, or / for a skill.") }
                // The chat has its own field: only one takes the typing.
                if model.tool == .main { Spacer(minLength: 0) } else {
                    LookupField(model: model, chat: model.chat, large: true).padding(.top, choosing ? 0 : 12)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(Look.Motion.reveal, value: choosing)
        }
        .cardTool()
    }
}

/// Manager's front (called Monitor until 2026-12-27): the Mac's health, read while it shows, its storage, and a window to watch.
struct MonitorFront: View {
    let model: NotchController.Model
    @State private var sampler = HealthSampler()
    var awake = KeepAwake.shared

    var body: some View {
        CardFront(label: "Mac health", title: "Everything in view", words: "How your Mac is doing, what fills it, and a window to keep an eye on.") {
            CardChoice("Details", "gauge.with.needle", reading) { model.tool = .main }
            CardChoice("Storage", "internaldrive", sampler.disk.total > 0 ? "\(MacCleaner.size(sampler.disk.free)) free, see what fills the rest" : "What fills it, and what can go") { model.tool = .storage }
            CardChoice("Watch", "macwindow", "A window, or a part you snip") { model.tool = .watch }
            VStack(spacing: 12) {
                // The words turn with the state (user's ask, 2026-12-28).
                CardChoice(awake.on ? "Awake" : "Keep awake", awake.on ? "cup.and.saucer.fill" : "cup.and.saucer", awake.words, small: KeepAwake.hasLid) { ToolHooks.say(awake.next()) }
                if KeepAwake.hasLid {
                    CardChoice(awake.lid ? "Stays awake" : "Lid closed", awake.lid ? "laptopcomputer.slash" : "laptopcomputer",
                               awake.lid ? "Lid closed too" : "Mac sleeps", small: true) { Task { ToolHooks.say(await awake.toggleLid()) } }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                await sampler.sample()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private var reading: String {
        func share(_ name: String, _ value: Double?) -> String { value.map { "\(name) \(Int(($0 * 100).rounded()))%" } ?? "\(name) …" }
        var parts = [share("CPU", sampler.cpu) + (sampler.temperatures.cpu.map { " at \(MacTemperatures.words($0))" } ?? ""), share("RAM", sampler.memory.map { Double($0.used) / Double($0.total) })]
        if let battery = sampler.battery { parts.append(share("Battery", battery.level)) }
        return parts.joined(separator: ", ")
    }
}

/// A background job's card: a chat on its cutting mat (user's ask, 2026-12-25). What was asked, the
/// reply as it's worked on, suggested next questions, and a field to carry on.
struct JobFront: View {
    let entry: BackgroundJobs.Entry
    let onGo: () -> Void
    /// Stops it while it works; clears it once it's finished.
    let onRemove: () -> Void
    let onAsk: (String) -> Void
    let onSeen: () -> Void
    let onEditing: (Bool) -> Void
    @State private var draft = ""
    @FocusState private var typing: Bool

    private var tone: Color { entry.job.kind.tone.color }
    private var isDone: Bool { entry.isDone }
    /// A walkthrough's and a file job's next step is "Show me".
    private var takesFollowUps: Bool { entry.job.kind == .answer || entry.job.kind == .snip }

    var body: some View {
        let thread = entry.thread
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    // The space is above each message and part of it: scrolled to, a question keeps it, not cut by the card's edge.
                    VStack(spacing: 0) {
                        ForEach(Array(thread.enumerated()), id: \.offset) { index, message in
                            Group {
                                if let steps = entry.walkthrough, isDone, index == thread.count - 1 {
                                    WalkthroughNote(steps: steps, onShow: onGo)
                                } else {
                                    JobBubble(mine: message.role == .user, tone: tone) {
                                        switch message.role {
                                        case .user: Text(message.text).textSelection(.enabled)
                                        case .assistant: AnswerBody(message: message, size: 15)
                                        case .error: Label(message.text, systemImage: "exclamationmark.triangle.fill")
                                        }
                                    }
                                }
                            }
                            .padding(.top, 12)
                            .id(index)
                        }
                        if entry.job.isWorking { working.padding(.top, 12) }
                        if isDone, !entry.madeFiles.isEmpty { made.padding(.top, 12) }
                        if isDone, takesFollowUps { suggestions.padding(.top, 12) }
                    }
                    .padding(.horizontal, DeckLayout.page.leading)
                    .padding(.bottom, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
                // The latest question at the top: a long reply is read from its start.
                .task(id: thread.count) { proxy.scrollTo(thread.lastIndex { $0.role == .user }, anchor: .top) }
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 8) {
                if takesFollowUps { field } else { Spacer() }
                if isDone, entry.walkthrough == nil { Button(entry.goLabel, action: onGo) }
                Button(entry.job.isWorking ? "Stop" : "Clear", action: onRemove)
            }
            .buttonStyle(PaperButtonStyle())
            .padding(EdgeInsets(top: 8, leading: DeckLayout.page.leading, bottom: DeckLayout.page.bottom, trailing: DeckLayout.page.trailing))
        }
        .tint(tone)  // links
        .task(id: entry.job.isWorking) { if !entry.job.isWorking { onSeen() } }
        .onChange(of: typing) { _, now in onEditing(now) }
        .onDisappear { onEditing(false) }
    }

    /// The reply on its way: what it's doing, and how far along.
    private var working: some View {
        JobBubble(mine: false, tone: tone) {
            VStack(alignment: .leading, spacing: 8) {
                Text(line).lineLimit(3)
                CapsuleProgressBar(progress: entry.progress, tone: tone).frame(width: 260)
                Text("You can keep working while this runs.").font(.system(size: 12)).foregroundStyle(Paper.soft)
            }
        }
    }

    /// A file job's new files, or the ones it left as they were (user's asks, 2026-12-26); past the first few, "Show me" has them all.
    private var made: some View {
        let shown = entry.madeFiles.prefix(6)
        return JobBubble(mine: false, tone: tone) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(shown, id: \.self) { MadeFile(url: $0) }
                if entry.madeFiles.count > shown.count {
                    Text("and \(entry.madeFiles.count - shown.count) more").foregroundStyle(Paper.soft)
                }
            }
        }
    }

    private var suggestions: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(entry.offeredSuggestions, id: \.self) { next in
                Button { onAsk(next) } label: { Text(next).lineLimit(1) }.buttonStyle(PaperButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var ready: Bool { isDone && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var field: some View {
        HStack(spacing: 8) {
            TextField("", text: $draft, prompt: Text(isDone ? "Reply" : entry.job.isWorking ? "Reply once it's ready" : "Ask it again in Lookup").foregroundStyle(Paper.soft))
                .textFieldStyle(.plain).font(.system(size: 14))
                .focused($typing)
                .onSubmit(send)
                .disabled(!isDone)
                .accessibilityLabel("Reply")
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: 0x141518))
                    .frame(width: 26, height: 26).background(tone, in: Circle())
            }
            .buttonStyle(PlayerPressStyle())
            .disabled(!ready)
            .opacity(ready ? 1 : 0.4)
            .accessibilityLabel("Send")
        }
        .padding(.leading, 16).padding(.trailing, 8).frame(height: 38)
        .background(Color(hex: 0x0D0E10).opacity(0.72), in: Capsule())
        .overlay(Capsule().strokeBorder(tone.opacity(typing ? 1 : 0.45), lineWidth: 1))
    }

    private func send() {
        guard ready else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        onAsk(text)
    }

    private var line: String {
        if case .counted(let done, let total) = entry.progress { return "\(done) of \(total) done" }
        return entry.words.isEmpty ? "Working on it…" : entry.words
    }
}

extension BackgroundJobs.Entry {
    /// The card's chat, the reply on its way left out: the whole conversation once there is one,
    /// else what was asked and how it ended.
    var thread: [ChatModel.Message] {
        var all = chatMessages.filter { !$0.text.isEmpty }
        let asked = all.last { $0.role == .user }?.text
        if job.isWorking {
            // Its own half-written reply goes; a reply to an earlier question stays.
            if asked == job.question, all.last?.role == .assistant { all.removeLast() }
            if asked != job.question, all.isEmpty || all.last?.role != .user { all.append(.init(role: .user, text: job.question)) }
            return all
        }
        if all.isEmpty { all.append(.init(role: .user, text: job.question)) }
        let end = words.isEmpty ? state : words
        switch job.status {
        case .done: if all.last?.role == .user { all.append(.init(role: .assistant, text: end)) }
        default: if all.last?.role != .error { all.append(.init(role: .error, text: end)) }
        }
        return all
    }
}

/// A file a job made: what it looks like, its name, kind and size, the folder it's in and its path.
struct MadeFile: View {
    let url: URL

    /// "JPEG image · 1.9 MB"; a folder has no size of its own.
    static func about(_ url: URL) -> String {
        guard let values = try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey, .fileSizeKey]) else { return "moved or deleted" }
        return [values.localizedTypeDescription, values.fileSize.map { FileSize.label(Int64($0)) }].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            FileThumbnail(url: url).frame(width: 64, height: 64).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(url.lastPathComponent).fontWeight(.semibold).lineLimit(2).truncationMode(.middle)
                Text(Self.about(url))
                Label(FileManager.default.displayName(atPath: url.deletingLastPathComponent().path), systemImage: "folder")
                Text((url.path as NSString).abbreviatingWithTildeInPath).font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Paper.soft).textSelection(.enabled)
            }
            .font(.system(size: 14))
        }
        .accessibilityElement(children: .combine)
    }
}

/// One message on a job's mat: yours in the task's colour, Deckhand's dark with its outline.
private struct JobBubble<Content: View>: View {
    let mine: Bool
    let tone: Color
    @ViewBuilder let content: Content

    var body: some View {
        let tail = BubbleShape.tail, shape = BubbleShape(mine: mine), side: Alignment = mine ? .trailing : .leading
        content
            .font(.system(size: 15, weight: mine ? .medium : .regular))
            .foregroundStyle(mine ? AnyShapeStyle(Color(hex: 0x141518)) : AnyShapeStyle(Paper.ink))
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 9, leading: mine ? 14 : 14 + tail, bottom: 9, trailing: mine ? 14 + tail : 14))
            .background(mine ? tone : Color(hex: 0x0D0E10), in: shape)
            .overlay { if !mine { shape.stroke(tone.opacity(0.45), lineWidth: 1) } }
            .frame(maxWidth: 450, alignment: side)
            .frame(maxWidth: .infinity, alignment: side)
    }
}
