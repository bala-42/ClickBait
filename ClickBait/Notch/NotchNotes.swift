import ClickBaitCore
import SwiftUI

/// Toolbox's white paper notes, after the suggestions in HeyClicky's 1.1.7 video (user's ask,
/// 2026-12-25): thrown out of the notch one after another, spinning as they grow, into a crooked
/// row where each one's drawing draws itself. Pointed at, one straightens, the others make room
/// and a lined yellow page slides out from behind it.
enum NoteLayout {
    /// Grown for reading (user's ask, 2026-12-27: the yellow page's steps came out at 10 pt; now 13).
    static let size = CGSize(width: 304, height: 176)
    static let plan = CGSize(width: 264, height: 224)
    /// How much of the yellow page shows, and how far each side moves for it.
    static let reach: CGFloat = 236, room: CGFloat = 118
    /// The yellow page's top against its note's: a lower note's rises, to stay on the screen.
    static func planTop(low: Bool) -> CGFloat { low ? size.height - plan.height + 4 : -4 }

    typealias Place = (x: CGFloat, y: CGFloat, tilt: Double, turn: Double, scale: CGFloat)

    /// Up to four notes in a row; more go in rows of three, a little smaller.
    static func across(_ count: Int) -> Int { count > 4 ? 3 : count }

    /// A note's place among `count`: from the middle, its top edge at full size, its tilt, its turn to
    /// be thrown (the last, the first, then the ones between), and its size.
    static func place(_ index: Int, of count: Int) -> Place {
        let turn = index == count - 1 ? 0 : index == 0 ? 1 : Double(count - index), last = index == count - 1
        let across = across(count)
        // A short second row is centred under the first.
        let row = min(across, count - index / across * across), column = CGFloat(index % across) - CGFloat(row - 1) / 2
        guard count > across else {
            let spots: [(CGFloat, Double)] = [(136, 3), (156, 5), (142, -3), (150, -4)], spot = last ? spots[3] : spots[index]
            return (column * 300, spot.0, spot.1, turn, 1)
        }
        let spots: [(CGFloat, Double)] = [(78, 3), (84, -2.5), (77, 3.5), (244, -3), (241, 3), (246, -3.5)], spot = spots[index]
        return (column * 318, spot.0, spot.1, turn, 0.93)
    }

    /// How long after they're thrown the last note's drawing is done (`ToolFan`'s wait, then `ToolSketch`'s strokes).
    static func drawn(_ count: Int) -> Double { landed + Double(count - 1) * apart + 0.65 }
    static let landed = 0.38
    /// Between one note's throw and the next: close enough to read as one sweep (user's ask, 2026-12-31: smoother; it was 0.08).
    static let apart = 0.055

    static func place(_ card: ToolCard) -> Place {
        let tools = card.group.tools
        return place(tools.firstIndex(of: card) ?? 0, of: tools.count)
    }
}

extension ToolCard {
    /// A note's words: the headline, the handwriting under it, and the yellow page's steps and result.
    var paper: (headline: String, hand: String, steps: [String], get: String, more: String) {
        switch self {
        case .screenshot: ("Take a picture of the screen", "any size you like", ["Drag across what you want", "Or press space for a window"],
                           "A picture, saved", "On the Desktop, or your screenshot folder")
        case .recording: ("Record what's on screen", "with its sound", ["Click, and it starts", "Come back here to stop it"],
                          "A video, saved", "On the Desktop")
        case .text: ("Copy words you can't select", "in photos and videos", ["Drag a box round the words", "Let go"],
                     "The words, copied", "Paste them anywhere")
        case .colour: ("Pick a colour off the screen", "any pixel", ["Point at the colour", "Click to take it"],
                       "Its HEX code, copied", "Like #2F56C8")
        case .displays: ("Set how each screen looks", "monitors too", ["Slide each screen's light", "Switch a monitor's input", "Warm it with Night Shift"],
                         "Screens that suit the room", "And the keyboard's light")
        case .volume: ("Set how loud each app is", "and this Mac", ["Slide the Mac's volume", "Give an app its own", "Pick where it plays"],
                       "Every app at its level", "Music down, calls up")
        case .mic: ("Switch the microphone off", "for every app", ["Click to mute", "Click again to talk"],
                    "A mic nobody hears", "In calls and everywhere else")
        case .cleaning: ("Lock the keys and wipe them", "no stray typing", ["Lock the keys", "Wipe until they turn white", "Click Done"],
                         "A clean Mac", "And nothing typed by accident")
        case .uninstall: ("Remove an app properly", "leftovers too", ["Choose the app", "See what it left behind", "Say yes to move it all"],
                          "All of it in the Trash", "Put it back if you change your mind")
        case .qr: ("Read a QR code on screen", "no phone needed", ["Drag a box round the code", "Say yes to open its link"],
                   "What it says, copied", "It never opens by itself")
        case .switches: ("Flip the everyday switches", "all in one place", ["Dark Mode, Wi-Fi, desktop icons", "Eject disks, lock, empty the Trash"],
                         "Done in one click", "The Trash asks first")
        case .quit: ("Quit the apps you're done with", "one or all", ["See what's open", "Quit one, or all but the front one"],
                     "A quieter Mac", "Unsaved work still asks you")
        case .ports: ("See what's using a port", "like 3000 or 8080", ["Find the port and who has it", "Press Stop, then Yes"],
                      "The port, free again", "macOS's own stay as they are")
        case .windows: ("Put a window where you want", "halves to sixths", ["Bring the window to the front", "Click a part of the little screen"],
                        "It fits exactly there", "On your other display too")
        case .markup: ("Draw on your last screenshot", "and hide the private bits", ["Arrow, box, blur or crop", "Copy it, or save it"],
                       "A picture that explains itself", "Your original stays as it was")
        case .cleaner: ("Clear out what apps pile up", "gigabytes, often", ["See what's big, by app", "Tick what can go", "Say yes to move it"],
                        "All of it in the Trash", "Never by itself")
        case .clipboard: ("Find something you copied", "pictures too", ["Click a copy to copy it again", "Click a snippet to paste it"],
                          "It's ready to paste", "Snippets hold what you reuse")
        case .note: ("Keep a note over any app", "it stays on top", ["Click it to write", "Press + for another", "The arrow folds it to its title"],
                     "A note always in sight", "Close it and it's gone, not saved")
        case .timer: ("Time your work and breaks", "or anything else", ["Timer counts down to a ring", "Pomodoro: work 25, rest 5", "Stopwatch with splits"],
                     "The time left, in sight", "In the notch while it runs")
        case .units: ("Turn feet into metres", "or dollars into euros", ["Type 5 ft to cm, or a sum", "Pick a key for what it is", "Click an answer to copy it"],
                      "The same, said eight ways", "Money needs Internet Mode for its rates")
        case .calculator: ("Do sums on a little printer", "scientific, too", ["Press its keys, or type", "Press = to print the sum", "Click a printed line to reuse it"],
                           "Every sum, on paper", "Your last 50, until you tear it off")
        case .agents: ("See what your agents are doing", "and the cost", ["What's running now", "How much limit is left", "What it has cost"],
                      "It all on one page", "Claude Code and Codex")
        case .undo: ("Bring back what you closed", "files as well", ["Turn it on once", "Pick an app or a file"],
                     "It's back where it was", "Goes back one day")
        case .devices: ("Connect devices and Wi-Fi", "batteries too", ["Click a device to connect it", "Switch Wi-Fi on or off", "See how strong it is"],
                        "Connected, in one click", "Batteries and signal beside it")
        }
    }
}

/// Every tile's notes; those not out are tucked in the notch. Built a tile at a time once nothing moves:
/// all 24 as Toolbox arrived froze it 140-390 ms (measured 2026-12-31).
struct ToolFan: View {
    let model: NotchController.Model
    /// Where the open card starts.
    let top: CGFloat
    @State private var built: Set<ToolGroup> = []

    var body: some View {
        let still = model.settled && !model.sliding && model.showsGallery
        ZStack(alignment: .top) {
            ForEach(ToolGroup.allCases.filter { built.contains($0) || model.fan == $0 || model.openTool?.group == $0 }) { group in
                TileNotes(model: model, top: top, group: group).onAppear { built.insert(group) }
            }
        }
        .frame(width: DeckLayout.size.width, height: DeckLayout.size.height, alignment: .top)
        .allowsHitTesting(model.fan != nil)
        .accessibilityHidden(model.fan == nil)
        .onAppear { model.micMuted = SystemAudio.inputMuted }
        .onDisappear { model.picked = nil }
        .task(id: still) {
            guard still, !model.still else { return }
            for group in ToolGroup.allCases where !built.contains(group) {
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled else { return }
                built.insert(group)
            }
        }
    }
}

/// One tile's notes.
private struct TileNotes: View {
    let model: NotchController.Model
    let top: CGFloat
    let group: ToolGroup
    /// Drawn once tucked away, so they come out of the notch even when they were built for it just now.
    @State private var ready = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Read every time, not only once its tile is open: SwiftUI kept the old value of one it hadn't seen read, and
        // the notes built ahead never came out (user's report, 2026-12-31).
        let ready = self.ready
        ZStack(alignment: .top) {
            ForEach(Array(group.tools.enumerated()), id: \.element) { index, card in note(card, index: index, ready: ready) }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(20))
            self.ready = true
        }
    }

    private func note(_ card: ToolCard, index: Int, ready: Bool) -> some View {
        let there = model.fan == group && model.state == .expanded && (ready || model.still), grown = model.openTool == card, picked = there && !model.drawing && model.picked == .tool(card)
        let place = NoteLayout.place(card), full = ToolGrowth.full(NoteLayout.size)
        // The others in its row make room for the picked one's yellow page.
        let across = NoteLayout.across(group.tools.count)
        let front = there && !model.drawing ? group.tools.firstIndex { model.picked == .tool($0) }.flatMap { $0 / across == index / across ? $0 : nil } : nil
        let aside = front.map { (index < $0 ? -NoteLayout.room : NoteLayout.room) * place.scale } ?? 0
        let spin = Double(place.x > 0 ? -1 : 1) * (abs(place.x) > 300 ? 20 : 14)
        // Out one after another; back the other way round, closer together.
        let turn = there ? place.turn * NoteLayout.apart : (Double(group.tools.count - 1) - place.turn) * 0.02
        return PaperNote(card: card, state: card.state(micMuted: model.micMuted),
                         picked: picked, blank: grown, drawn: there || grown, page: there && !model.drawing, wait: NoteLayout.landed + place.turn * NoteLayout.apart, low: index >= across) { model.use(card) }
            .equatable()  // the pointer going from one to another redraws those two, not all of them
            .onHover { inside in
                if inside { model.picked = .tool(card) } else if model.picked == .tool(card) { model.picked = nil }
            }
            // Over the card it becomes, gone as that one takes over.
            .opacity(there ? 1 : 0)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : grown ? .easeOut(duration: 0.16).delay(0.2) : .easeOut(duration: 0.08), value: grown)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : there ? .easeOut(duration: 0.18).delay(turn) : .easeInOut(duration: 0.2).delay(turn + 0.04), value: there)
            .scaleEffect(grown ? full : there || reduceMotion ? CGSize(width: place.scale, height: place.scale) : CGSize(width: 0.35, height: 0.35))
            .rotationEffect(.degrees(grown ? 0 : there || reduceMotion ? place.tilt * (picked ? 0.4 : 1) : spin))
            .offset(x: grown ? 0 : there || reduceMotion ? place.x + aside : place.x * 0.12,
                    y: grown ? ToolGrowth.middle(top, NoteLayout.size) : there || reduceMotion ? place.y : -70)
            .zIndex(grown ? 2 : picked ? 1 : 0)
            .animation(reduceMotion ? nil : Look.Motion.grow, value: grown)
            .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82), value: model.picked)
            .animation(reduceMotion ? nil : Look.Motion.grow.delay(turn), value: there)
            .allowsHitTesting(there)
            .accessibilityHidden(!there)
    }
}

/// The open card on its way out of its note, or back to it: the same size, tilt and spot as the
/// note over it, on the same spring, so the two read as one.
struct ToolGrowth: ViewModifier {
    let card: ToolCard
    let top: CGFloat
    /// At the note's end of it.
    let small: Bool

    /// A small card's size at the middle, as a scale.
    static func full(_ size: CGSize) -> CGSize { CGSize(width: DeckLayout.card.width / size.width, height: DeckLayout.card.height / size.height) }
    /// A small card's offset at the middle: centred on the open card.
    static func middle(_ top: CGFloat, _ size: CGSize) -> CGFloat { top + (DeckLayout.card.height - size.height) / 2 }

    func body(content: Content) -> some View {
        let place = NoteLayout.place(card), full = Self.full(NoteLayout.size)
        content
            .scaleEffect(small ? CGSize(width: place.scale / full.width, height: place.scale / full.height) : CGSize(width: 1, height: 1))
            .rotationEffect(.degrees(small ? place.tilt : 0))
            .offset(x: small ? place.x : 0, y: small ? place.y - Self.middle(top, NoteLayout.size) : 0)
    }

    static func transition(_ card: ToolCard, top: CGFloat) -> AnyTransition {
        .modifier(active: ToolGrowth(card: card, top: top, small: true), identity: ToolGrowth(card: card, top: top, small: false))
    }
}

private struct PaperNote: View, Equatable {
    nonisolated static func == (a: Self, b: Self) -> Bool {
        (a.card, a.state, a.picked, a.blank, a.drawn, a.page) == (b.card, b.state, b.picked, b.blank, b.drawn, b.page) && (a.wait, a.low) == (b.wait, b.low)
    }

    static let blue = Color(hex: 0x2F56C8)
    let card: ToolCard
    let state: String?
    let picked: Bool
    /// Only its paper, turning into the open card's colour, while it's that size.
    let blank: Bool
    let drawn: Bool
    /// Its yellow page is behind it, ready to slide out: only once the notes are out and still.
    let page: Bool
    /// Before its drawing starts: it has landed.
    let wait: Double
    /// In the second row.
    let low: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let words = card.paper
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    Image(systemName: card.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(Self.blue)
                    Text(state ?? card.kind).font(.system(size: 14)).foregroundStyle(Paper.soft).lineLimit(1)
                }
                .padding(.horizontal, 15)
                .frame(maxWidth: .infinity, minHeight: 38, maxHeight: 38, alignment: .leading)
                .background { ZStack { Color(hex: 0xF1E6DF); PaperGrain(pale: true) } }
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(words.headline).font(.system(size: 18, weight: .bold)).lineLimit(3)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        HandText(text: words.hand, size: 16.5).foregroundStyle(Self.blue)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ToolSketch(card: card, drawn: drawn, wait: wait).scaleEffect(1.14).frame(width: 100, height: 75).padding(.top, 4)
                }
                .padding(EdgeInsets(top: 13, leading: 15, bottom: 0, trailing: 13))
                Spacer(minLength: 0)
            }
            .opacity(blank ? 0 : 1)
            // Away before it's large, back once it's small.
            .animation(reduceMotion ? nil : blank ? .easeOut(duration: 0.08) : .easeIn(duration: 0.16).delay(0.16), value: blank)
            .foregroundStyle(Paper.ink)
            .frame(width: NoteLayout.size.width, height: NoteLayout.size.height)
            .background { if blank { NotchController.Model.Tab.toolbox.note } else { ZStack { Paper.warm; DotGrid(); PaperGrain(pale: true) } } }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            // A plain shape's shadow: the whole note's was blurred afresh for every stroke of its drawing.
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(blank ? NotchController.Model.Tab.toolbox.note : Paper.warm)
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 5)
            }
            .background(alignment: .topLeading) {
                if page || picked { PlanPage(steps: words.steps, get: words.get, more: words.more, out: picked)
                    .opacity(picked ? 1 : 0)
                    .animation(.easeOut(duration: 0.05).delay(picked ? 0 : 0.15), value: picked)
                    .rotationEffect(.degrees(picked ? -2.5 : 0))
                    .offset(x: picked ? -NoteLayout.reach : 20, y: NoteLayout.planTop(low: low)) }
            }
            // The pointer may be over the yellow page too: the note moved out from under it.
            .padding(.leading, picked ? NoteLayout.reach : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .padding(.leading, picked ? -NoteLayout.reach : 0)
        .environment(\.colorScheme, .light)
        .accessibilityLabel(state.map { "\(card.title), \($0)" } ?? card.title)
        .accessibilityHint((words.steps + [words.get]).joined(separator: ". "))
    }
}

/// The lined yellow page behind a note: what happens, and what comes of it, circled.
private struct PlanPage: View {
    let steps: [String]
    let get: String
    let more: String
    let out: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            label("✦ WHAT HAPPENS")
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("\(index + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: 0x7A5A12))
                        .frame(width: 20, height: 20).background(Color(hex: 0xFBE9A9), in: Circle())
                    Text(step).font(.system(size: 14)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            label("YOU'LL GET").padding(.top, 3)
            Text(get).font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                .overlay {
                    BrushStroke(base: HandRing(), width: 2.8, amount: out ? 1 : 0).fill(Color(hex: 0x2C8BE8))
                        .padding(.horizontal, -8).padding(.vertical, -4)
                        .animation(reduceMotion ? nil : out ? .easeInOut(duration: 0.45).delay(0.35) : nil, value: out)
                }
            Text(more).font(.system(size: 13)).foregroundStyle(Color(hex: 0x6B5B33)).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(LinedPage.ink)
        .frame(maxWidth: NoteLayout.reach - 34, alignment: .leading)
        .padding(EdgeInsets(top: 14, leading: 18, bottom: 0, trailing: 0))
        .frame(width: NoteLayout.plan.width, height: NoteLayout.plan.height, alignment: .topLeading)
        .background { LinedPage() }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 8, y: 4)
        .accessibilityHidden(true)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 11.5, weight: .bold)).tracking(1).foregroundStyle(Color(hex: 0x9A7414))
    }
}

/// Over the notes: what they are, and ✕ back to the gallery.
struct NotesHead: View {
    static let size = CGSize(width: 410, height: 50)
    let title: String
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Text("Point at one to see what it does. Click to use it.").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
        }
        .foregroundStyle(.white)
        .frame(width: Self.size.width, height: Self.size.height)
        .overlay(alignment: .trailing) {
            Button(action: onClose) {
                Image(systemName: "arrow.left").font(.system(size: 11, weight: .bold)).frame(width: 22, height: 22)
                    .background(.white.opacity(0.14), in: Circle()).frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(PlayerPressStyle())
            .foregroundStyle(.white)
            .padding(.trailing, 10)
            .help("Back to Toolbox")
            .accessibilityLabel("Back to Toolbox")
        }
    }
}

// MARK: Drawings

/// A ring drawn round a word, not quite closing on itself.
private struct HandRing: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX + rect.width * 0.2, y: rect.minY + 2))
            path.addCurve(to: CGPoint(x: rect.maxX, y: rect.midY), control1: CGPoint(x: rect.midX, y: rect.minY - 3), control2: CGPoint(x: rect.maxX, y: rect.minY))
            path.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control1: CGPoint(x: rect.maxX, y: rect.maxY - 1), control2: CGPoint(x: rect.maxX - rect.width * 0.2, y: rect.maxY))
            path.addCurve(to: CGPoint(x: rect.minX, y: rect.midY), control1: CGPoint(x: rect.minX + rect.width * 0.2, y: rect.maxY + 1), control2: CGPoint(x: rect.minX, y: rect.maxY - 2))
            path.addCurve(to: CGPoint(x: rect.minX + rect.width * 0.34, y: rect.minY - 1), control1: CGPoint(x: rect.minX, y: rect.minY + 3), control2: CGPoint(x: rect.minX + rect.width * 0.14, y: rect.minY))
        }
    }
}

/// A note's brush-pen drawing, in a 88 × 66 box: loose washes of colour under blue strokes that draw themselves.
private struct ToolSketch: View {
    let card: ToolCard
    let drawn: Bool
    let wait: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let art = Self.art(card)
        ZStack {
            ForEach(Array(art.washes.enumerated()), id: \.offset) { _, wash in
                wash.0.fill(Color(hex: wash.1)).offset(x: 2.5, y: 2).opacity(drawn ? 1 : 0)  // never quite inside the lines
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25).delay(drawn ? wait + 0.2 : 0), value: drawn)
            }
            BrushStroke(base: art.lines, amount: drawn ? 1 : 0).fill(PaperNote.blue)
                .animation(reduceMotion ? nil : .easeInOut(duration: drawn ? 0.5 : 0.1).delay(drawn ? wait : 0), value: drawn)
            BrushStroke(base: art.mark.0, width: 4.4, amount: drawn ? 1 : 0).fill(Color(hex: art.mark.1))
                .animation(reduceMotion ? nil : .easeOut(duration: drawn ? 0.2 : 0.1).delay(drawn ? wait + 0.45 : 0), value: drawn)
        }
        .frame(width: 88, height: 66)
        .accessibilityHidden(true)
    }

    private static let cream: UInt32 = 0xFFF0C9, pink: UInt32 = 0xFFD3D3, sky: UInt32 = 0xD5E7FB, red: UInt32 = 0xD94F4F, green: UInt32 = 0x23803D

    private static func line(_ points: (CGFloat, CGFloat)..., closed: Bool = false) -> Path {
        Path { path in
            path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            if closed { path.closeSubpath() }
        }
    }
    private static func ring(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
    private static func all(_ paths: Path...) -> Path { paths.reduce(into: Path()) { $0.addPath($1) } }

    private static func art(_ card: ToolCard) -> (washes: [(Path, UInt32)], lines: Path, mark: (Path, UInt32)) {
        switch card {
        case .screenshot:
            let hills = line((14, 50), (31, 28), (40, 38), (52, 21), (72, 50), closed: true)
            return ([(hills, cream), (ring(68, 17, 6), pink)],
                    all(line((4, 18), (4.5, 5), (19, 4)), line((69, 4.5), (84, 5), (83.5, 18)), line((84, 48), (83, 61), (69, 61.5)), line((18, 62), (4.5, 61), (4, 48)),
                        hills, ring(68, 17, 6)), (Path(), red))
        case .recording:
            let screen = line((5, 7), (82, 5), (83, 48), (4.5, 49.5), closed: true)
            return ([(screen, sky), (ring(43, 27, 11), pink)], all(screen, line((44, 49), (44, 60)), line((28, 61), (61, 60))), (ring(43, 27, 11), red))
        case .text:
            let page = line((14, 4), (73, 5.5), (72, 61), (13, 60), closed: true)
            return ([(page, cream)], all(page, line((23, 17), (62, 17.5)), line((23, 28), (57, 28)), line((23, 50), (48, 50.5))), (line((23, 39), (63, 39.5)), green))
        case .colour:
            return ([(ring(30, 24, 17), pink), (ring(57, 24, 17), cream), (ring(43, 44, 17), sky)],
                    all(ring(30, 24, 17), ring(57, 24, 17), ring(43, 44, 17)), (line((68, 62), (84, 46)), green))
        case .displays:
            let screen = line((9, 7), (79, 5.5), (78, 49), (10, 50), closed: true)
            let rays = (0..<8).map { step -> Path in
                let turn = Double(step) * .pi / 4 + 0.1
                return line((44 + 12 * cos(turn), 28 + 12 * sin(turn)), (44 + 17 * cos(turn), 28 + 17 * sin(turn)))
            }
            return ([(screen, cream), (ring(44, 28, 8), 0xFFE08A)],
                    ([line((44, 50), (44, 61)), line((29, 62), (60, 61))] + rays).reduce(into: all(screen, ring(44, 28, 8))) { $0.addPath($1) }, (Path(), red))
        case .volume:
            let horn = line((8, 25), (20, 24.5), (36, 11), (36.5, 56), (20, 42), (8, 42), closed: true)
            let waves = [(48, 11), (59, 18), (70, 25)].reduce(into: Path()) { path, wave in
                let x = CGFloat(wave.0), high = CGFloat(wave.1)
                path.move(to: CGPoint(x: x - 3, y: 33 - high))
                path.addQuadCurve(to: CGPoint(x: x - 3, y: 33 + high), control: CGPoint(x: x + high * 0.55, y: 33))
            }
            return ([(horn, cream)], all(horn, waves), (Path(), red))
        case .mic:
            let head = Path(roundedRect: CGRect(x: 34, y: 4, width: 20, height: 33), cornerRadius: 10)
            let cup = Path { path in
                path.move(to: CGPoint(x: 25, y: 27))
                path.addCurve(to: CGPoint(x: 63, y: 27), control1: CGPoint(x: 25, y: 53), control2: CGPoint(x: 63, y: 53))
            }
            return ([(head, sky)], all(head, cup, line((44, 47), (44, 60)), line((32, 61), (57, 60))), (line((16, 8), (73, 57)), red))
        case .cleaning:
            let board = line((4, 23), (83, 21), (84, 56), (5, 58), closed: true)
            let keys = [(14, 32), (26, 32), (38, 31.5), (50, 31.5), (62, 31), (73, 31), (14, 40), (26, 40), (38, 40), (50, 39.5), (62, 39.5), (73, 39)]
                .reduce(into: Path()) { $0.addPath(line(($1.0, $1.1), ($1.0 + 3, $1.1))) }
            return ([(board, cream)], all(board, keys, line((27, 49.5), (61, 49))),
                    (all(line((68, 2), (68, 16)), line((61, 9), (75, 9)), line((52, 9), (52, 15)), line((49, 12), (55, 12))), 0x2C8BE8))
        case .uninstall:
            let bin = line((25, 19), (30, 61), (59, 61), (64, 18.5), closed: true)
            return ([(bin, pink)], all(bin, line((18, 18), (70, 17)), line((36, 16), (37, 8), (52, 7.5), (53, 16)), line((38, 28), (40, 52)), line((50.5, 28), (49.5, 52))), (Path(), red))
        case .qr:
            let corners = [(8, 6), (54, 6), (8, 42)].map { CGPoint(x: $0.0, y: $0.1) }
            let frames = corners.reduce(into: Path()) { path, at in
                path.addPath(line((at.x, at.y), (at.x + 19, at.y + 0.5), (at.x + 18.5, at.y + 18), (at.x + 0.5, at.y + 18.5), closed: true))
            }
            let dots = corners.reduce(into: Path()) { $0.addPath(line(($1.x + 8, $1.y + 9), ($1.x + 11, $1.y + 9))) }
            return ([(frames, sky)], all(frames, dots, line((36, 8), (43, 8)), line((40, 20), (40, 30)), line((8, 33), (24, 33)), line((36, 42), (36, 60))),
                    (all(line((50, 44), (62, 44)), line((72, 40), (72, 50)), line((50, 58), (56, 58)), line((66, 60), (76, 60))), green))
        case .switches:
            let top = Path(roundedRect: CGRect(x: 16, y: 5, width: 54, height: 24), cornerRadius: 12)
            let bottom = Path(roundedRect: CGRect(x: 16, y: 38, width: 54, height: 24), cornerRadius: 12)
            return ([(top, 0xCDEBD3), (bottom, pink)], all(top, bottom, ring(28, 50, 7)), (ring(58, 17, 7), green))
        case .quit:
            let window = line((6, 9), (73, 7), (74, 57), (5, 59), closed: true)
            return ([(window, cream)], all(window, line((6, 21), (73, 20)), line((14, 15), (17, 15)), line((23, 14.5), (26, 14.5))),
                    (all(line((30, 30), (50, 49)), line((50, 30), (30, 49))), red))
        case .ports:
            let plug = line((9, 21), (34, 20), (35, 46), (9, 47), closed: true)
            return ([(plug, sky)], all(plug, line((34, 27), (45, 27)), line((34, 39), (45, 39)), line((2, 33), (9, 33)),
                                       line((82, 14), (57, 14), (57, 53), (82, 53))), (all(line((64, 27), (72, 27)), line((64, 39), (72, 39))), green))
        case .windows:
            let screen = line((5, 6), (82, 5), (83, 50), (4, 51), closed: true)
            return ([(line((5, 6), (43, 6), (43, 51), (4, 51), closed: true), sky), (line((45, 6), (82, 5), (82, 27), (45, 28), closed: true), cream)],
                    all(screen, line((44, 6), (43.5, 50)), line((44, 28), (82, 27.5)), line((30, 61), (58, 60.5))), (line((14, 28), (21, 36), (33, 19)), green))
        case .markup:
            let picture = line((6, 12), (70, 10), (71, 58), (5, 60), closed: true)
            return ([(picture, sky), (line((14, 40), (34, 40), (34, 51), (14, 51), closed: true), cream)],
                    all(picture, line((14, 40), (34, 40), (34, 51), (14, 51), closed: true), line((14, 20), (30, 20))),
                    (all(line((42, 46), (78, 8)), line((64, 10), (78, 8), (77, 22))), red))
        case .cleaner:
            let brush = line((30, 38), (58, 36), (65, 60), (22, 61), closed: true)
            return ([(brush, 0xFFE08A)], all(brush, line((44, 36), (46, 5)), line((35, 50), (33, 60)), line((45, 49), (45, 60)), line((54, 49), (56, 59))),
                    (all(line((74, 14), (74, 26)), line((68, 20), (80, 20)), line((13, 24), (13, 34)), line((8, 29), (18, 29))), 0x2C8BE8))
        case .clipboard:
            let board = line((17, 9), (70, 8), (71, 62), (16, 63), closed: true)
            let clip = line((33, 3), (54, 3), (55, 14), (32, 14), closed: true)
            return ([(board, cream), (clip, sky)], all(board, clip, line((26, 25), (60, 25)), line((26, 36), (54, 36)), line((26, 53), (47, 53))), (line((26, 45), (61, 45)), green))
        case .note:
            let sheet = line((15, 8), (72, 6), (73, 45), (57, 60), (16, 61), closed: true)
            return ([(sheet, 0xFFE68A)], all(sheet, line((73, 45), (57, 46), (57, 60)), line((25, 26), (62, 25)), line((25, 37), (55, 36.5)), line((25, 48), (45, 48))), (ring(43, 7, 4), red))
        case .timer:
            let glass = line((24, 6), (64, 5), (63, 13), (48, 33), (64, 53), (65, 61), (23, 62), (25, 53), (40, 33), (24, 14), closed: true)
            return ([(line((31, 20), (57, 20), (44, 34), closed: true), 0xFFE08A), (line((44, 44), (59, 60), (29, 60), closed: true), 0xFFE08A)],
                    all(glass, line((18, 5.5), (70, 4.5)), line((17, 62.5), (71, 61.5))), (line((44, 37), (44, 50)), red))
        case .calculator:
            let body = line((8, 31), (80, 29), (82, 62), (7, 63), closed: true), paper = line((18, 30), (17, 5), (46, 4), (47, 30), closed: true)
            let keys = [(20, 42), (34, 42), (48, 41), (62, 41), (20, 52), (34, 52), (48, 51)].reduce(into: Path()) { $0.addPath(line(($1.0, $1.1), ($1.0 + 5, $1.1))) }
            return ([(body, 0xFFD2AD), (paper, cream)], all(body, paper, keys, line((25, 13), (39, 12.5)), line((31, 21), (39, 21))),
                    (all(line((68, 6), (68, 20)), line((61, 13), (75, 13)), line((62, 51.5), (70, 51.5))), red))
        case .units:
            let body = line((19, 5), (68, 4), (69, 62), (18, 63), closed: true), screen = line((26, 12), (61, 11.5), (61, 24), (26, 24.5), closed: true)
            var keys = all(body, screen)
            for x in [30.0, 44.0, 58.0] {
                for y in [36.0, 50.0] { keys = all(keys, Path(roundedRect: CGRect(x: x - 4, y: y - 4, width: 8, height: 8), cornerRadius: 2)) }
            }
            let arrow = all(line((74, 26), (84, 33), (75, 41)), line((60, 33.5), (83, 33)))
            return ([(body, cream), (screen, sky)], keys, (arrow, red))
        case .agents:
            let window = line((5, 7), (81, 6), (82, 58), (4, 59), closed: true)
            return ([(window, sky)], all(window, line((5, 18), (81, 17.5)), line((15, 28), (24, 35), (15, 42)), line((30, 44), (44, 44))),
                    (all(line((63, 25), (63, 41)), line((55, 33), (71, 33)), line((58, 28), (68, 38)), line((68, 28), (58, 38))), 0xD97757))
        case .undo:
            let page = line((36, 22), (66, 21), (67, 61), (35, 62), closed: true)
            let back = Path { path in
                path.move(to: CGPoint(x: 78, y: 32))
                path.addCurve(to: CGPoint(x: 18, y: 26), control1: CGPoint(x: 74, y: -3), control2: CGPoint(x: 30, y: -4))
                path.move(to: CGPoint(x: 15, y: 13))
                path.addLine(to: CGPoint(x: 18, y: 26))
                path.addLine(to: CGPoint(x: 31, y: 22))
            }
            return ([(page, cream)], all(page, line((43, 34), (59, 34)), line((43, 43), (59, 43)), line((43, 52), (53, 52))), (back, green))
        case .devices:
            let left = Path(roundedRect: CGRect(x: 14, y: 34, width: 14, height: 25), cornerRadius: 6)
            let right = Path(roundedRect: CGRect(x: 60, y: 34, width: 14, height: 25), cornerRadius: 6)
            let band = Path { path in
                path.move(to: CGPoint(x: 17, y: 35))
                path.addCurve(to: CGPoint(x: 71, y: 35), control1: CGPoint(x: 17, y: -6), control2: CGPoint(x: 71, y: -6))
            }
            let waves = Path { path in
                for (reach, x) in [(CGFloat(16), CGFloat(12)), (8, 6)] {
                    path.move(to: CGPoint(x: 44 - x, y: 60 - reach))
                    path.addQuadCurve(to: CGPoint(x: 44 + x, y: 60 - reach), control: CGPoint(x: 44, y: 60 - reach - x * 0.9))
                }
                path.addEllipse(in: CGRect(x: 43, y: 58, width: 2, height: 2))
            }
            return ([(left, pink), (right, pink)], all(band, left, right), (waves, green))
        }
    }
}
