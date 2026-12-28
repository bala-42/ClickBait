import ClickBaitCore
import SwiftUI

/// Toolbox's tools (user's ask, 2026-12-25: it took TempBox's place and the gallery's and timer's
/// round buttons). Some open in the middle card, the rest act at once.
enum ToolCard: String, CaseIterable, Identifiable {
    case clipboard, screenshot, recording, text, colour, timer, pomodoro, note
    case undo, devices, agents, brightness, volume, mic, cleaning, uninstall
    case qr, switches, quit, ports, windows, markup, cleaner, units

    var id: String { rawValue }

    /// Opens in the middle; the others act on a click.
    var opens: Bool { [.clipboard, .timer, .pomodoro, .undo, .devices, .agents, .brightness, .volume, .uninstall, .switches, .quit, .ports, .windows, .cleaner, .cleaning, .units].contains(self) }
    /// The timer page's mode it opens on.
    var clock: NotchTimer.Mode? { NotchTimer.Mode(rawValue: rawValue) }

    var title: String {
        switch self {
        case .clipboard: "Clipboard"
        case .screenshot: "Screenshot"
        case .recording: "Record screen"
        case .text: "Copy text"
        case .colour: "Pick a colour"
        case .timer: "Timer"
        case .pomodoro: "Pomodoro"
        case .units: "Units"
        case .note: "Floating note"
        case .undo: "Undo"
        case .devices: "Devices & Wi-Fi"
        case .agents: "AI Agents"
        case .brightness: "Brightness"
        case .volume: "Volume"
        case .mic: "Mute mic"
        case .cleaning: "Cleaning mode"
        case .uninstall: "Uninstall an app"
        case .qr: "QR code"
        case .switches: "Switches"
        case .quit: "Quit apps"
        case .ports: "Ports"
        case .windows: "Windows"
        case .markup: "Mark up"
        case .cleaner: "Cleaner"
        }
    }

    var symbol: String {
        switch self {
        case .clipboard: "doc.on.clipboard"
        case .screenshot: "camera.viewfinder"
        case .recording: "record.circle"
        case .text: "text.viewfinder"
        case .colour: "eyedropper"
        case .timer: "hourglass"
        case .pomodoro: "timer"
        case .units: "ruler"
        case .note: "note.text"
        case .undo: "arrow.uturn.backward"
        case .devices: "wifi"
        case .agents: "sparkles"
        case .brightness: "sun.max"
        case .volume: "speaker.wave.2"
        case .mic: "mic"
        case .cleaning: "keyboard"
        case .uninstall: "trash"
        case .qr: "qrcode"
        case .switches: "switch.2"
        case .quit: "xmark.app"
        case .ports: "network"
        case .windows: "rectangle.split.2x2"
        case .markup: "pencil.tip.crop.circle"
        case .cleaner: "bubbles.and.sparkles"
        }
    }

    /// On its tile, or its note's strip.
    var kind: String {
        switch self {
        case .clipboard: "Copies & snippets"
        case .screenshot: "Picture"
        case .recording: "Video"
        case .text: "Words"
        case .colour: "Colour"
        case .timer: "Counts down"
        case .pomodoro: "Work & breaks"
        case .units: "Sizes & money"
        case .note: "Stays on top"
        case .undo: "Apps & files"
        case .devices: "Bluetooth & Wi-Fi"
        case .agents: "Claude & Codex"
        case .brightness: "Screen & keyboard"
        case .volume: "App by app"
        case .mic: "Every app"
        case .cleaning: "Keyboard lock"
        case .uninstall: "To the Trash"
        case .qr: "Codes"
        case .switches: "On & off"
        case .quit: "Open now"
        case .ports: "Local servers"
        case .windows: "Side by side"
        case .markup: "Last screenshot"
        case .cleaner: "Caches & logs"
        }
    }

    /// The tile it's under.
    var group: ToolGroup { ToolGroup.allCases.first { $0.tools.contains(self) } ?? .capture }

    /// What it's doing now, in place of its kind.
    @MainActor func state(micMuted: Bool) -> String? {
        switch self {
        case .recording where ScreenRecorder.shared.recording: "Recording, click to stop"
        case .note where FloatingNote.shared.shown: "Showing, click to hide"
        case .timer, .pomodoro: NotchTimerClock.shared.running && NotchTimerClock.shared.mode == clock ? "Running" : nil
        case .mic where micMuted: "Muted, click for on"
        default: nil
        }
    }
}

/// Toolbox's four tiles (user's ask, 2026-12-25): each fans its tools out as white paper notes (`ToolFan`).
enum ToolGroup: String, CaseIterable, Identifiable {
    case capture, desk, controls, upkeep

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .capture: "camera"
        case .desk: "lamp.desk"
        case .controls: "slider.horizontal.3"
        case .upkeep: "wrench.adjustable"
        }
    }
    /// Over its notes.
    var headline: String {
        switch self {
        case .capture: "6 ways to grab your screen"
        case .desk: "6 things to keep at hand"
        case .controls: "6 things to change in a click"
        case .upkeep: "6 ways to keep this Mac tidy"
        }
    }
    var tools: [ToolCard] {
        switch self {
        case .capture: [.screenshot, .recording, .text, .markup, .qr, .colour]
        case .desk: [.clipboard, .note, .agents, .timer, .pomodoro, .units]
        case .controls: [.brightness, .volume, .mic, .switches, .windows, .devices]
        case .upkeep: [.undo, .quit, .cleaning, .uninstall, .cleaner, .ports]
        }
    }
}

/// What the pointer or the arrow keys are on: a tile, or a tool's note.
enum ToolSpot: Hashable {
    case tool(ToolCard), group(ToolGroup)

    /// The arrow keys' next one in rows of `across`: the first to begin with, and it stops at the edges.
    static func step(from index: Int?, x: Int, y: Int, count: Int, across: Int) -> Int {
        guard let index else { return 0 }
        let row = index / across, column = index % across + x, next = (row + y) * across + column
        return (0..<across).contains(column) && (0..<count).contains(next) ? next : index
    }
}

extension NotchController.Model {
    /// The tile whose tools are fanned out as notes.
    var fan: ToolGroup? { if onStage, tab == .toolbox, case .fan(let group) = tool { group } else { nil } }
    /// The tool open in the middle card.
    var openTool: ToolCard? { if case .kit(let card) = tool { card } else { nil } }
    /// Toolbox is on its gallery.
    var showsGallery: Bool { onStage && tab == .toolbox && fan == nil && openTool == nil }

    /// A tool clicked: opens in the middle, or does its thing.
    func use(_ card: ToolCard) {
        picked = nil
        switch card {
        case .clipboard, .undo, .devices, .agents, .brightness, .volume, .uninstall, .switches, .quit, .ports, .windows, .cleaner, .cleaning, .units: tool = .kit(card)
        case .timer, .pomodoro:
            // One clock: a running one is shown, not stopped (its page's tabs change it).
            if let mode = card.clock, !NotchTimerClock.shared.running { NotchTimerClock.shared.choose(mode) }
            tool = .kit(card)
        case .note: ToolHooks.tool(.note)
        case .markup: ToolHooks.tool(.markup)
        case .screenshot: ToolHooks.capture(.screenshot)
        case .recording: ToolHooks.capture(.recording)
        case .text: ToolHooks.capture(.text)
        case .qr: ToolHooks.capture(.qr)
        case .colour: ToolHooks.capture(.colour)
        case .mic:
            SystemAudio.setInputMuted(!SystemAudio.inputMuted)
            micMuted = SystemAudio.inputMuted
            ToolHooks.say(micMuted ? "microphone muted" : "microphone on")
        }
    }

    /// A tile clicked fans its tools out; a note is the tool.
    func use(_ spot: ToolSpot) {
        switch spot {
        case .tool(let card): use(card)
        case .group(let group):
            picked = nil
            tool = .fan(group)
        }
    }

    /// Back from an open tool to its notes, from the notes to the gallery.
    func toolBack() {
        picked = nil
        tool = openTool.map { .fan($0.group) }
    }

    /// Return, or the arrow keys, over the gallery or the notes; false leaves the key alone
    /// (left and right go between the cards until a tile is picked).
    func toolKey(x: Int, y: Int) -> Bool {
        let spots = fan.map { $0.tools.map(ToolSpot.tool) } ?? ToolGroup.allCases.map(ToolSpot.group)
        let index = picked.flatMap(spots.firstIndex)
        if showsGallery, index == nil, y <= 0 { return false }
        picked = spots[ToolSpot.step(from: index, x: x, y: y, count: spots.count, across: fan == nil ? ToolGallery.across : NoteLayout.across(spots.count))]
        return true
    }
}

/// Toolbox's front page: its four tiles, each with a few paper notes for its picture.
struct ToolGallery: View {
    let model: NotchController.Model
    static let across = 2
    static let gap: CGFloat = 12
    /// The card under its header line, in two rows of two.
    static let tile = CGSize(width: (DeckLayout.card.width - DeckLayout.page.leading - DeckLayout.page.trailing - gap) / 2,
                             height: (DeckLayout.card.height - 59 - DeckLayout.page.top - DeckLayout.page.bottom - gap) / 2)

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.tile.width), spacing: Self.gap), count: Self.across), spacing: Self.gap) {
            ForEach(ToolGroup.allCases) { group in
                GalleryTile(group: group, picked: model.picked == .group(group)) { model.use(.group(group)) }
                    .onHover { inside in
                        if inside { model.picked = .group(group) } else if model.picked == .group(group) { model.picked = nil }
                    }
            }
        }
        .cardTool()
    }
}

private struct GalleryTile: View {
    let group: ToolGroup
    let picked: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    paper(Self.under).rotationEffect(.degrees(picked ? -18 : -9)).offset(x: picked ? -7 : -4)
                    paper(Self.under).rotationEffect(.degrees(picked ? 18 : 9)).offset(x: picked ? 7 : 4)
                    paper(picked ? NotchController.Model.Tab.toolbox.note : Paper.warm)  // coral, like the machine's pressed key
                    Image(systemName: group.symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(Color(hex: 0x17181B))
                }
                .frame(width: 74)
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.title).font(.system(size: 18, weight: .bold))
                    // Its tools as points, three and three (user's ask, 2026-12-26).
                    HStack(alignment: .top, spacing: 8) {
                        ForEach([group.tools.prefix(3), group.tools.dropFirst(3)], id: \.first) { column in
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(column) { Text("• " + $0.title.lowercased()) }
                            }
                        }
                    }
                    .font(.system(size: 11.5)).foregroundStyle(Paper.soft).lineLimit(1).fixedSize()
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 12)
            // From the left, so a long column can't push the words out of line with the others'.
            .frame(width: ToolGallery.tile.width, height: ToolGallery.tile.height, alignment: .leading)
            .paperPanel(Color(hex: 0xFDE4DF), corner: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .scaleEffect(picked && !reduceMotion ? 1.02 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.7), value: picked)
        .accessibilityLabel(group.title)
        .accessibilityHint(group.tools.map(\.title).joined(separator: ", "))
    }

    private static let under = Color(hex: 0xF2B8AB)

    /// The tool notes' own paper, grain and all, with a thin line round it and no shadow (user's asks, 2026-12-28).
    private func paper(_ colour: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return ZStack { colour; PaperGrain(pale: true) }.clipShape(shape).overlay(shape.strokeBorder(Color(hex: 0x17181B), lineWidth: 1))
            .frame(width: 60, height: 46)
    }
}

/// A tool open in the middle card.
struct ToolPage: View {
    let card: ToolCard

    var body: some View {
        switch card {
        case .clipboard: ClipboardPage()
        case .units: UnitsPage()
        case .timer, .pomodoro: NotchTimerView().frame(maxHeight: .infinity)
        case .undo: UndoPage()
        case .devices: DevicesPage()
        case .agents: NotchAgentsPage()
        case .brightness: BrightnessPage()
        case .volume: NotchVolumePage()
        case .uninstall: UninstallPage()
        case .switches: SwitchesPage()
        case .quit: QuitAppsPage()
        case .ports: PortsPage()
        case .windows: WindowsPage()
        case .cleaner: CleanerPage()
        case .cleaning: CleaningPage()
        default: EmptyView()  // acts on a click
        }
    }
}
