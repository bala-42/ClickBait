import AppKit
import AVFoundation
import ClickBaitCore
import QuickLookThumbnailing
import SwiftUI

/// One native drag session with several file URLs, suitable for dropping the selection
/// together onto Finder's AirDrop window.
private struct MultiFileDragHandle: NSViewRepresentable {
    let urls: [URL]

    func makeNSView(context: Context) -> MultiFileDragView { MultiFileDragView(urls: urls) }

    func updateNSView(_ view: MultiFileDragView, context: Context) { view.urls = urls }
}

private final class MultiFileDragView: NSView, NSDraggingSource {
    var urls: [URL]
    private var mouseDownPoint: NSPoint?

    init(urls: [URL]) {
        self.urls = urls
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint,
              hypot(event.locationInWindow.x - convert(start, to: nil).x,
                    event.locationInWindow.y - convert(start, to: nil).y) > 3,
              !urls.isEmpty else { return }
        mouseDownPoint = nil
        let items = urls.enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let offset = CGFloat(index) * 4
            let iconFrame = CGRect(x: bounds.midX - 18 + offset, y: bounds.midY - 18 - offset, width: 36, height: 36)
            item.setDraggingFrame(iconFrame, contents: NSWorkspace.shared.icon(forFile: url.path))
            return item
        }
        beginDraggingSession(with: items, event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) { mouseDownPoint = nil }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}

// The notch panel: a black island that opens on Home (the track or
// the keys, and the pills), Ask, Shelf and Settings.

/// The notch's outline: flush with the top, its upper corners flaring out into the menu bar
/// (`ear`), its lower corners rounded.
struct NotchShape: InsettableShape {
    var ear: CGFloat
    var bottom: CGFloat
    var inset: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ear, bottom) }
        set { ear = newValue.first; bottom = newValue.second }
    }

    func inset(by amount: CGFloat) -> NotchShape {
        var copy = self
        copy.inset += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        let e = min(ear, r.width / 4), b = min(bottom, r.height / 2, (r.width - 2 * e) / 2)
        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.minY))
        path.addQuadCurve(to: CGPoint(x: r.minX + e, y: r.minY + e), control: CGPoint(x: r.minX + e, y: r.minY))
        path.addLine(to: CGPoint(x: r.minX + e, y: r.maxY - b))
        path.addQuadCurve(to: CGPoint(x: r.minX + e + b, y: r.maxY), control: CGPoint(x: r.minX + e, y: r.maxY))
        path.addLine(to: CGPoint(x: r.maxX - e - b, y: r.maxY))
        path.addQuadCurve(to: CGPoint(x: r.maxX - e, y: r.maxY - b), control: CGPoint(x: r.maxX - e, y: r.maxY))
        path.addLine(to: CGPoint(x: r.maxX - e, y: r.minY + e))
        path.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - e, y: r.minY))
        path.closeSubpath()
        return path
    }
}

/// The open notch is showing and done moving: its own animations (the stars) run only then.
private struct NotchLiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var notchLive: Bool {
        get { self[NotchLiveKey.self] }
        set { self[NotchLiveKey.self] = newValue }
    }
}

struct NotchView: View {
    let model: NotchController.Model
    /// The display this panel is on: unless the notch is open here, it draws folded.
    var displayID: UInt32?
    let notch: Rect?
    let music: MusicBridge
    let shelf: ShelfStore
    let settings: AppSettings
    let speech: SpeechModelManager
    let speaker: Speaker
    let searxng: SearXNGStatus
    let onDragIn: () -> Void
    let onTabChange: (NotchController.Model.Tab) -> Void
    let onCollapse: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Open (or showing a HUD) on this display; the others draw folded.
    private var isHere: Bool {
        model.state == .collapsed && model.hud == nil || model.activeDisplay == nil || displayID == nil || model.activeDisplay == displayID
    }
    private var state: NotchPanel.State { isHere ? model.state : .collapsed }
    private var counting: Bool { model.counts(on: displayID) }
    private var hud: (level: Double, muted: Bool, sky: Bool)? { isHere ? model.hud : nil }

    var body: some View {
        let open = state == .expanded
        let prompter = (isHere ? NotchController.prompter : nil) ?? model.pageSize
        let stage = open && isHere && model.onStage, tools = stage && model.fan != nil
        let held = model.holding != nil && (displayID == nil || model.holding == displayID)
        let look = NotchPanel.shape(state, notch: notch, activity: counting, hud: hud != nil,
                                    shelf: model.tab == .shelf, settings: model.tab == .settings, mirror: model.tab == .mirror,
                                    chat: model.showsChat, prompter: prompter)
        let ear = CGFloat(NotchPanel.ear)
        let shape = NotchShape(ear: ear, bottom: CGFloat(look.radius))
        // The open size for this tab, whatever the state: the open content is laid out at it
        // once and keeps it while it fades out, so closing fades instead of cutting off.
        let openLook = NotchPanel.shape(.expanded, notch: notch, activity: counting, hud: false,
                                        shelf: model.tab == .shelf, settings: model.tab == .settings, mirror: model.tab == .mirror,
                                        chat: model.showsChat, prompter: NotchController.prompter ?? model.pageSize)
        let openFrame = model.onStage ? CGSize(width: DeckLayout.housing, height: DeckLayout.size.height) : CGSize(width: CGFloat(openLook.width), height: CGFloat(openLook.height))
        // Folded with nothing to show: nothing at all, until the pointer is on it: then just the plain handle.
        let resting = state == .collapsed && !counting && hud == nil && !held
            && !(model.folding && (model.activeDisplay == nil || displayID == nil || model.activeDisplay == displayID))
        // Without a notch the folded handle is a slim glass pellet; with one, the notch itself.
        let pellet = notch == nil && state == .collapsed && !counting && hud == nil && !model.folding
        ZStack(alignment: .top) {
            // Solid almost at once, so the shape grows out of the handle instead of fading in
            // on the same spring (half-see-through for the first frames).
            // Open, it's the dotted panel the open card sits in, the other cards outside it.
            shape.fill(Color.black)
                .overlay { NightDots().clipShape(shape).opacity(open && model.darkens ? 1 : 0) }
                .overlay { shape.stroke(Color.white.opacity(open && model.darkens ? 0.1 : 0), lineWidth: 1) }
                .frame(width: (tools ? NotesHead.size.width : stage ? DeckLayout.housing : CGFloat(look.width)) + 2 * ear,
                       height: tools ? DeckLayout.top(notch) + NotesHead.size.height : CGFloat(look.height))
                .animation(reduceMotion ? nil : .easeOut(duration: pellet ? 0.2 : 0.08)) { $0.opacity(resting || pellet ? 0 : 1) }
            // The open panel (Home, Ask, Shelf, Music) stays built and is revealed, so opening
            // only grows the shape: building it in the spring's frames dropped 2–5 frames each
            // open, up to 686 ms the first time (frame probe, 2026-10-25).
            if keepsOpenPanel {
                OpenNotch(model: model, music: music, shelf: shelf, settings: settings, speaker: speaker, top: DeckLayout.top(notch),
                          onTabChange: onTabChange, onCollapse: onCollapse)
                    .frame(width: openFrame.width, height: openFrame.height, alignment: .top)
                    .padding(.horizontal, ear)
                    .frame(width: (stage ? DeckLayout.housing : CGFloat(look.width)) + 2 * ear, height: CGFloat(look.height), alignment: .top)
                    // Only the fade is timed on its own: the size keeps to the shape's spring.
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.24)) { $0.opacity(open ? 1 : 0) }
                    // Grows and shrinks with the shape, not only uncovered by it.
                    .scaleEffect(open || reduceMotion ? 1 : 0.86, anchor: .top)
                    .clipShape(shape)  // to the black, which is narrower than the window on the way in
                    .allowsHitTesting(open)
                    .accessibilityHidden(!open)
            }
            Group {
                if open {
                    if model.tab == .mirror, NotchController.prompter != nil {
                        // The notch *is* the prompter: the same window, sprung to its size.
                        PrompterView(studio: .shared)
                            .frame(width: openFrame.width, height: openFrame.height, alignment: .top)
                            .transition(.opacity)
                    } else if model.tab == .settings {
                        SettingsView(settings: settings, speech: speech, speaker: speaker,
                                     searxng: searxng, menu: model.menuBar, health: model.health,
                                     permissions: model.permissions, startPage: model.settingsPage,
                                     // Closing Settings, back or ✕, lands on Home (user's ask, 2026-11-02).
                                     returnLabel: "Back to Home",
                                     onBack: { onTabChange(.home) }, onCollapse: { onTabChange(.home) })
                            .padding(EdgeInsets(top: DeckLayout.top(notch), leading: 12, bottom: 12, trailing: 12))
                            .frame(width: openFrame.width, height: openFrame.height, alignment: .top)
                            .transition(.opacity)
                    }
                } else if let hud = hud, hud.sky {
                    SkyWings(level: hud.level)
                } else if let hud = hud {
                    HUDWings(level: hud.level, muted: hud.muted)
                } else if counting {
                    CountdownWings()
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, ear)
            .frame(width: CGFloat(look.width) + 2 * ear, height: CGFloat(look.height), alignment: .top)
        }
        // The open content is laid out once at its size (`openFrame`), not at every in-between
        // size of the spring (that relaid out the cards, stars and marks each frame: choppy).
        // The black shape springs around it as a mask, as the dock moves only transforms.
        .frame(width: CGFloat(look.width) + 2 * ear, height: CGFloat(look.height), alignment: .top)
        .clipShape(shape)
        .contentShape(shape)
        // Anything dropped anywhere on the notch goes on the shelf, or with Lookup open is asked about
        // there; dragged over the closed notch, it opens on the shelf (`ShelfDrop`).
        .catchesDrops { over in
            if over, !open { onDragIn() }
            model.dropsToAsk = over && open && model.tab == .ask
        } drop: { open && model.tab == .ask ? model.drop(toAsk: $0) : ShelfDrop.drop($0, into: shelf) }
        // The other cards, fanned out at the sides of the open one.
        .overlay(alignment: .top) {
            if isHere && model.onStage {
                ZStack(alignment: .top) {
                    DeckFan(model: model, music: music, open: stage)
                    if model.tab == .toolbox { ToolFan(model: model, top: DeckLayout.cardTop(DeckLayout.top(notch))).transition(.opacity) }
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // One curve for the whole motion: growing or tab-changing springs, folding is that backwards.
        // (Width and height used to always take the opening spring, even while folding.)
        .animation(reduceMotion || StudioModel.shared.resizing ? nil : spring(open: state != .collapsed),
                   value: Motion(state: state, tab: model.tab, tool: model.tool, width: look.width, height: look.height, activity: counting))
        // Outside every animation, so it simply appears where it is: the window grows as the pointer
        // comes near, and the handle slid along with it (user's report, 2026-12-26).
        .overlay(alignment: .top) {
            if pellet && held { GlassPellet().transition(.identity).transaction { $0.animation = nil } }
        }
        .environment(\.notchLive, open && model.settled)
        .accessibilityElement(children: open ? .contain : .ignore)
        .accessibilityLabel(open ? "Deckhand notch" : counting ? "Timer, \(NotchTimer.readout(NotchTimerClock.shared.shown(at: .now))) left" : "Deckhand notch, closed")
        .accessibilityHint(open ? "" : "Click to open")
        .accessibilityAddTraits(open ? [] : .isButton)
    }

    /// The cards and pages: kept built (folding goes back to Home, so the camera and live view stop); Settings builds on demand.
    private var keepsOpenPanel: Bool { isHere && NotchController.prompter == nil && model.tab != .settings }

    /// Everything the notch's shape follows, animated as one.
    private struct Motion: Equatable {
        let state: NotchPanel.State
        let tab: NotchController.Model.Tab
        let tool: NotchController.Model.Tool?
        let width: Double
        let height: Double
        let activity: Bool
    }

    /// The motion: one spring for opening, tab changes and closing, the fan's too; Toolbox's tools grow on their own.
    private func spring(open: Bool) -> Animation {
        open && model.settled && !model.sliding && model.tab == .toolbox ? Look.Motion.grow : Look.Motion.open
    }
}

/// The folded handle without a notch: a slim frosted pellet of Liquid Glass (user's ask, 2026-12-25),
/// there only while the pointer is on its spot, with no shine or bright rim (user's reports,
/// 2026-12-26: "not obvious", then "too glassy").
struct GlassPellet: View {
    var body: some View {
        let shape = Capsule(), frost = Color.white.opacity(0.6)
        Group {
            if #available(macOS 26, *) {
                shape.fill(frost).glassEffect(.regular, in: shape)
            } else {
                shape.fill(.ultraThinMaterial).overlay(shape.fill(frost))
            }
        }
        .background(shape.stroke(.black.opacity(0.22), lineWidth: 1))  // seen on a white wallpaper too
        .padding(EdgeInsets(top: 3, leading: 3, bottom: 3, trailing: 3))
        .frame(width: NotchPanel.handleSize.width, height: NotchPanel.handleSize.height)
        .allowsHitTesting(false)
    }
}

// MARK: - Closed, counting down

/// Either side of the camera, never under it: what's running on the left, the time left on the right.
private struct CountdownWings: View {
    var clock = NotchTimerClock.shared

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: clock.mode == .pomodoro && clock.phase != .work ? "cup.and.saucer.fill" : "hourglass")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: CGFloat(NotchPanel.activityWing))
            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                Text(clock.running ? NotchTimer.readout(clock.shown(at: context.date)) : "0:00")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
            }
            .fixedSize()
            .frame(width: CGFloat(NotchPanel.activityWing))
        }
        .foregroundStyle(MoodyLook.cream)
        .frame(maxHeight: .infinity)
    }
}

/// Four bars that bob while playing (drawn only then; still when paused and with Reduce Motion).
private struct Visualizer: View {
    let playing: Bool
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !playing || reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 4) {
                ForEach(0..<4, id: \.self) { index in
                    let wave = playing && !reduceMotion ? (sin(time * (6 + Double(index) * 1.9) + Double(index) * 1.3) + 1) / 2 : 0.35
                    Capsule().fill(color).frame(width: 2.5, height: 5 + 9 * wave)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Open

/// The open island: a 34 pt header (tabs left: home, ask, shelf; settings, sounds and close
/// right), then 98 pt of cards. Home: the focus card (the mark on its left; the music, or
/// ClickBait's keys) and four pills; Ask: a field for the chat; Shelf: files, AirDrop, note.
private struct OpenNotch: View {
    let model: NotchController.Model
    let music: MusicBridge
    let shelf: ShelfStore
    @Bindable var settings: AppSettings
    let speaker: Speaker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the sheet starts: under the camera.
    let top: CGFloat
    let onTabChange: (NotchController.Model.Tab) -> Void
    let onCollapse: () -> Void
    var body: some View {
        Group { if model.onStage { stage } else { page } }
        // The ⓘ card hangs under its button, as HeyClicky's does.
        .overlay(alignment: .topTrailing) {
            if model.showsKeys {
                KeysCard {
                    model.showsKeys = false
                    model.settingsPage = .shortcuts
                    onTabChange(.settings)
                }
                .environment(\.colorScheme, .light)
                .padding(.top, model.onStage ? DeckLayout.cardTop(top) + 50 : top + Paper.strip)
                .padding(.trailing, model.onStage ? 110 : 24)  // under the ⓘ
                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            }
        }
        .tint(Paper.pen)
        .foregroundStyle(NotchPalette.text)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: model.showsKeys)
        .onChange(of: model.tab) { _, _ in model.showsKeys = false }
    }

    /// The card open in the middle. Lookup's melts off its chat, which is on the panel itself.
    private var stage: some View {
        let back = model.goesBack, chatting = model.tab == .ask && model.tool == .main && !model.sliding
        return ZStack(alignment: .top) {
            if let group = model.fan {
                NotesHead(title: group.headline) { model.toolBack() }
                    .padding(.top, top - DeckLayout.cardTop(top))  // it starts at the panel's top
                    .transition(.opacity)
            }
            // Toolbox's tiles stay built under its notes and tools: built again on the way back, they froze it 50-100 ms (2026-12-31).
            if model.tab == .toolbox {
                let front = model.tool == nil
                openCard(title: "TOOLBOX", back: false) { ToolGallery(model: model) }
                    .opacity(front ? 1 : 0)
                    .allowsHitTesting(front)
                    .accessibilityHidden(!front)
            }
            if model.fan == nil, model.tab != .toolbox || model.openTool != nil {
                openCard(title: title, back: back) { card }
                    // Only from behind the card (user's ask, 2026-12-28); the panel's edge ends it.
                    .background { if let color = model.backlight { Backlight(color: color, size: DeckLayout.card, corner: DeckLayout.corner) } }
                    .opacity(chatting ? 0 : 1)
                    .blur(radius: chatting && !reduceMotion ? 10 : 0)
                    .scaleEffect(chatting && !reduceMotion ? 1.05 : 1)
                    .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.45), value: chatting)
                    .allowsHitTesting(!chatting)
                    .accessibilityHidden(chatting)
                    .transition(growth)
                if chatting {
                    LookupChat(model: model, chat: model.chat, onWalk: { steps in
                        model.editing = false
                        onCollapse()
                        model.walk(steps)
                    }, onClose: {
                        model.editing = false
                        model.tool = nil
                    }) { corner }
                        .transition(.asymmetric(insertion: .identity, removal: .opacity))
                }
            }
        }
        .overlay(alignment: .top) {
            if model.dropsToAsk, model.tab == .ask {
                RoundedRectangle(cornerRadius: DeckLayout.corner, style: .continuous)
                    .strokeBorder(model.tab.note, lineWidth: 3)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: DeckLayout.corner, style: .continuous))
                    .overlay {
                        Label("Drop to ask about it", systemImage: "magnifyingglass")
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(Color(hex: 0x141518))
                            .padding(.horizontal, 16).frame(height: 40)
                            .background(model.tab.note, in: Capsule())
                            .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                    }
                    // The chat reaches lower than the card.
                    .frame(width: DeckLayout.card.width, height: DeckLayout.card.height + (chatting ? 26 : 0))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: model.dropsToAsk)
        .id(model.tab)
        .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.8)))
        .padding(.top, DeckLayout.cardTop(top))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Mirror / prompter's is the black and white of its "Start prompter" pill (user's ask, 2026-12-27).
        .cardMenus(tint: model.tab == .mirror ? .white : model.tab.note, top: DeckLayout.cardTop(top))
    }

    private func openCard(title: String, back: Bool, @ViewBuilder page: @escaping () -> some View) -> some View {
        OpenCard(card: model.tab, title: title, closeLabel: back ? "Back" : "Close", closeSymbol: back ? "arrow.left" : "xmark", symbol: model.job(model.tab)?.job.kind.symbol, mat: model.mat(model.tab), onClose: {
            if back { model.goBack() } else { model.editing = false; onCollapse() }
        }) { corner } content: {
            ZStack(alignment: .top) {
                // Its page as it was, sliding in; the live one comes up over it.
                if model.sliding, let picture = model.pictures[model.tab] {
                    Image(nsImage: picture)
                        .accessibilityHidden(true)
                        .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.1).delay(0.15))))
                }
                if !model.sliding { page().transition(.opacity) }
            }
                .animation(.easeOut(duration: 0.15), value: model.sliding)
        }
    }

    /// Where answers come from, the keys and Settings: beside every card's ✕.
    @ViewBuilder private var corner: some View {
        InternetSwitch(internet: settings.internet)
        NotchHeaderIcon(symbol: settings.muted ? "speaker.slash.fill" : "speaker.wave.2", label: settings.muted ? "Unmute Deckhand" : "Mute Deckhand", on: settings.muted) {
            settings.muted.toggle()
            if settings.muted { speaker.stop() }
        }
        NotchHeaderIcon(symbol: model.showsKeys ? "info.circle.fill" : "info.circle", label: "Shortcuts", on: model.showsKeys) {
            model.showsKeys.toggle()
        }
        NotchHeaderIcon(symbol: "gearshape", label: "Deckhand settings") {
            model.settingsPage = .general
            onTabChange(.settings)
        }
    }

    /// A tool's card comes out of its note, and goes back.
    private var growth: AnyTransition {
        guard let card = model.openTool, !reduceMotion else { return .opacity }
        return ToolGrowth.transition(card, top: DeckLayout.cardTop(top))
    }

    /// The open card's name; a tool's own in Toolbox.
    private var title: String {
        if model.tab == .home { return homeTitle }
        if case .job(let id) = model.tab, let entry = model.jobs.first(where: { $0.id == id }) { return "\(entry.job.kind.title) / \(entry.state)".uppercased() }
        if let card = model.openTool { return card.title.uppercased() }
        return (model.tab.cardName ?? "").uppercased()
    }

    /// Home greets, and says how many jobs run.
    private var homeTitle: String {
        HomeGreeting.words + (model.working > 0 ? "  ·  \(model.working) job\(model.working == 1 ? "" : "s") working" : "")
    }

    /// An open card: its front page, or the tool its buttons open.
    @ViewBuilder private var card: some View {
        let tool = model.tool
        switch model.tab {
        case .home:
            ZStack {
                if tool == .week {
                    // Up out of the Today panel, and back into it.
                    HomeWeekPage(model: model).cardTool()
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.5, anchor: UnitPoint(x: 0.12, y: 0.85)).combined(with: .opacity))
                } else {
                    home.cardTool().transition(.opacity)
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.15) : Look.Motion.grow, value: tool)
        case .shelf: ShelfView(shelf: shelf, note: model.note, onEditing: { model.editing = $0 }).cardTool()
        case .music where music.hasTrack: MusicPanel(music: music, onOpen: { music.openPlayer(); onCollapse() }).cardTool()
        case .music:
            CardFront(label: "Now playing", title: "Nothing playing", words: "Pick a player, or press play in any app.") {
                CardChoice("Apple Music", "music.note", "Open it") { music.open(.music) }
                CardChoice("Spotify", "waveform", "Open it") { music.open(.spotify) }
                CardChoice("YouTube", "play.rectangle", music.youtubeTab != nil ? "Go to its tab" : "Open it in your browser") {
                    if music.youtubeTab != nil { music.openPlayer() } else { MusicBridge.openYouTube() }
                }
            }
        case .ask: LookupFront(model: model)
        case .mirror where tool != nil: PhotoBooth().cardTool()
        case .mirror:
            CardFront(label: "Mirror / prompter", title: "Get ready to present", words: "Check your camera or open the prompter.") {
                CardChoice("Mirror", "video", "See yourself, take photos. The camera is on only here.") { studio(.mirror) }
                CardChoice("Prompter", "text.alignleft", "Your words by the camera, scrolling as you speak") { studio(.prompter) }
            }
        case .monitor where tool == .watch:
            MonitorCard(blocked: settings.blocklist.apps.map(\.bundleID))
        case .monitor where tool == .storage: CleanerPage(whole: true).cardTool()
        case .monitor where tool != nil: HealthPage().cardTool()
        case .monitor: MonitorFront(model: model)
        case .toolbox:
            if let card = model.openTool { ToolPage(card: card).cardTool() }  // its tiles: `stage`
        case .job(let id):
            if let entry = model.jobs.first(where: { $0.id == id }) {
                JobFront(entry: entry, onGo: { onCollapse(); model.goToJob(id) }, onRemove: { model.removeJob(id) }, onAsk: { text in
                    if text == PeelRule.suggestedPartsPrompt { onCollapse() }  // shown on the window it's about
                    model.askJob(id, text)
                }, onSeen: { model.seenJob(id) }, onEditing: { model.editing = $0 })
                .id(id)
            }
        default: EmptyView()
        }
    }

    private func studio(_ mode: StudioModel.Mode) {
        StudioModel.shared.mode = mode
        StudioModel.shared.cameraWaits = false
        model.tool = .main
    }

    /// The page that isn't a card: the morning.
    private var page: some View {
        VStack(spacing: 0) {
            header.frame(height: Paper.strip).background(Paper.ink.opacity(0.07))
            Group {
                switch model.tab {
                case .home where model.morning != nil: MorningCard(text: model.morning ?? "").fitsNotch(model).transition(.opacity)
                default: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(12)
        }
        .background(model.tab.note)
        .environment(\.colorScheme, .light)
        .clipShape(RoundedRectangle(cornerRadius: Paper.corner, style: .continuous))
        .padding(EdgeInsets(top: top, leading: 12, bottom: 12, trailing: 12))
    }

    private var compact: Bool { model.compactHeader }

    /// The note's strip: the ✕ closes, what this is in the middle, where answers come from
    /// and the keys on the right.
    private var header: some View {
        // A card: fold. A page opened from the round buttons: back to the cards.
        return ZStack {
            Text(model.tab == .home ? HomeGreeting.words : model.tab.cardName ?? "").font(.system(size: 13, weight: .bold)).lineLimit(1)
            HStack(spacing: 12) {
                CloseDot(label: model.tab.isCard ? "Close" : "Back to Home") {
                    if model.tab.isCard { onCollapse() } else { onTabChange(.home) }
                }
                Spacer()
                if !compact {
                    InternetSwitch(internet: settings.internet)
                    NotchHeaderIcon(symbol: model.showsKeys ? "info.circle.fill" : "info.circle", label: "Shortcuts", on: model.showsKeys) {
                        model.showsKeys.toggle()
                    }
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private var home: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                if music.hasTrack {
                    FocusCard(music: music, onOpen: { music.openPlayer(); onCollapse() }).frame(height: 98).notchCard()
                } else {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Date.now, format: .dateTime.weekday(.wide)).font(.system(size: 34, weight: .bold))
                            Text(Date.now, format: .dateTime.day().month(.wide)).font(.system(size: 15)).foregroundStyle(NotchPalette.secondary)
                        }
                    }
                    .padding(.top, 4)
                }
                if let health = model.health, health != .ready {
                    HStack(spacing: 8) {
                        Circle().fill(health.color).frame(width: 7, height: 7)
                        Text(health.shortWords).font(.system(size: 13)).foregroundStyle(NotchPalette.secondary).lineLimit(1)
                    }
                }
                HomeAgenda(model: model)
            }
            .frame(width: 310)
            HomeCalendar().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { music.refresh() }
    }
}

/// The ✕ that closes a page, as on the cards.
private struct CloseDot: View {
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Paper.ink.opacity(hovering ? 0.7 : 1))
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// What's playing, at Home: the cover, the title and artist, the progress and buttons.
private struct FocusCard: View {
    let music: MusicBridge
    /// The cover clicked: to the player or the video's tab, and the notch folds (user's ask, 2026-10-26).
    let onOpen: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CoverButton(music: music, size: 74, onOpen: onOpen)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    MarqueeText(text: music.title, font: .system(size: 13, weight: .semibold))
                    if music.sourceName != nil {
                        // ✕: stop the music (the cover opens the player).
                        NotchHeaderIcon(symbol: "xmark", label: "Stop the music") { music.stop() }.scaleEffect(0.75)
                    }
                }
                Text(music.artist).font(.system(size: 13)).foregroundStyle(NotchPalette.secondary).lineLimit(1)
                PlayerControls(music: music, accent: Paper.pen).padding(.top, 4)
            }
        }
        .padding(12)
    }
}

/// The cover, a click from its player.
private struct CoverButton: View {
    let music: MusicBridge
    let size: CGFloat
    /// A video's cover keeps more of its width.
    var wide = false
    let onOpen: () -> Void

    var body: some View {
        let shape = music.artwork.map { $0.size.height > 0 ? $0.size.width / $0.size.height : 1 } ?? 1
        Artwork(music: music, corner: Look.Corner.tile, side: size)
            .frame(width: wide ? size * min(max(shape, 1), 1.3) : size, height: size)
            .overlay(RoundedRectangle(cornerRadius: Look.Corner.tile, style: .continuous).stroke(Paper.ink.opacity(0.12), lineWidth: 1))
            .modifier(TakeMeThere())
            .onTapGesture { onOpen() }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Open \(music.sourceName ?? "the player")")
            .accessibilityAction { onOpen() }
    }
}

/// The track's progress and its buttons (the home card and the Music panel).
private struct PlayerControls: View {
    let music: MusicBridge
    let accent: Color
    /// Playback's, filling its card.
    var large = false
    @Environment(\.notchLive) private var live

    var body: some View {
        // YouTube and other apps: no shuffle or repeat; the time only when it can be read.
        let youtube = music.player == nil
        return VStack(alignment: large ? .center : .leading, spacing: large ? 12 : 4) {
            if !youtube || music.duration > 0 {
                TimelineView(.animation(minimumInterval: 0.5, paused: !live || !music.isPlaying)) { context in
                    PlayerProgress(position: music.currentPosition(at: context.date), duration: music.duration,
                                   accent: accent, text: large ? 12 : 11, onSeek: { music.seek(to: $0) })
                }
                .allowsHitTesting(music.otherApp == nil)  // macOS gives its time but can't be told to move it
            }
            HStack(spacing: large ? 22 : 12) {
                if !youtube {
                    PlayerIconButton(symbol: "shuffle", size: large ? 16 : 10, tint: music.shuffling ? accent : NotchPalette.tertiary,
                                     label: music.shuffling ? "Shuffle on" : "Shuffle off") { music.setShuffling(!music.shuffling) }
                }
                PlayerIconButton(symbol: "backward.fill", size: large ? 24 : 11, tint: NotchPalette.text, label: "Previous track") {
                    music.send("previous track")
                }
                Button { music.send("playpause") } label: {
                    ZStack {
                        Circle().fill(Paper.pen)
                        Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: large ? 23 : 8.5, weight: .bold)).foregroundStyle(NotchPalette.well)
                            .offset(x: music.isPlaying ? 0 : 1)
                    }
                    .frame(width: large ? 58 : 20, height: large ? 58 : 20)
                }
                .buttonStyle(PlayerPressStyle())
                .accessibilityLabel(music.isPlaying ? "Pause" : "Play")
                PlayerIconButton(symbol: "forward.fill", size: large ? 24 : 11, tint: NotchPalette.text, label: "Next track") {
                    music.send("next track")
                }
                if !youtube {
                    PlayerIconButton(symbol: "repeat", size: large ? 16 : 10, tint: music.repeating ? accent : NotchPalette.tertiary,
                                     label: music.repeating ? "Repeat on" : "Repeat off") { music.setRepeating(!music.repeating) }
                }
            }
            if large, let volume = music.volume {
                PlayerVolume(volume: volume) { music.setVolume($0) }
                if let problem = music.volumeProblem { Text(problem).font(.system(size: 12)).foregroundStyle(NotchPalette.secondary).lineLimit(2) }
            }
        }
    }
}

/// A title that runs sideways when it's longer than its space (user's ask, 2026-10-23): it
/// rests at the start, scrolls through at 30 pt/s, and comes round again; one that fits, or
/// Reduce Motion, stays still and is cut with "…".
struct MarqueeText: View {
    let text: String
    let font: Font
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var started = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.notchLive) private var live

    private static let gap: CGFloat = 36, speed: CGFloat = 30, rest = 2.0

    var body: some View {
        let runs = textWidth > boxWidth + 1 && boxWidth > 0 && !reduceMotion
        Text(text).font(font).lineLimit(1)
            .opacity(runs ? 0 : 1)  // sets the height; shows when it fits
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            .background(alignment: .leading) {
                Text(text).font(font).fixedSize().hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
            }
            .overlay(alignment: .leading) {
                if runs {
                    // Home and Music stay built while the notch is folded. Don't keep
                    // animating a clipped title in that retained, invisible panel.
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !live)) { context in
                        let cycle = textWidth + Self.gap
                        let period = Double(cycle / Self.speed) + Self.rest
                        let t = context.date.timeIntervalSince(started).truncatingRemainder(dividingBy: period)
                        HStack(spacing: Self.gap) { Text(text); Text(text) }
                            .font(font).fixedSize()
                            .offset(x: t < Self.rest ? 0 : -CGFloat(t - Self.rest) * Self.speed)
                    }
                    .frame(width: boxWidth, alignment: .leading)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.04),
                                                 .init(color: .black, location: 0.92), .init(color: .clear, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                    .accessibilityHidden(true)
                }
            }
            .onChange(of: text) { _, _ in started = Date() }
            .accessibilityLabel(text)
    }
}

/// The ⓘ card: the main keys with Edit opening Settings' Shortcuts page.
private struct KeysCard: View {
    let onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "keyboard").font(.system(size: 12))
                Text("Shortcuts").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(action: onEdit) {
                    Label("Edit", systemImage: "gearshape").font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 8).frame(height: 19)
                        .background(Paper.ink.opacity(0.12), in: Capsule())
                        .overlay(Capsule().strokeBorder(Paper.ink.opacity(0.15), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 4)
            Rectangle().fill(Paper.ink.opacity(0.08)).frame(height: 1).padding(.bottom, 4)
            VStack(spacing: 4) {
                ForEach(ShortcutList.items.filter { ["Push to talk", "Explain", "Text mode", "Dictate"].contains($0.title) }) { item in
                    HStack(spacing: 8) {
                        Text(item.short).font(.system(size: 12, weight: .semibold)).foregroundStyle(NotchPalette.text)
                        Spacer(minLength: 6)
                        ShortcutKeys(item: item, compact: true)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: 260)
        .background(NotchPalette.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Paper.ink.opacity(0.1), lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }
}

/// The Music pill's panel (user's choice, 2026-10-23: the notch turns into the music
/// controls): the cover big, the track and its controls, and the three sources along the bottom
/// — the one playing marked; clicking another opens it (YouTube: its tab, else the site).
private struct MusicPanel: View {
    let music: MusicBridge
    /// The cover clicked: to the player or the video's tab, and the notch folds.
    let onOpen: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 24) {
                CoverButton(music: music, size: 216, wide: true, onOpen: onOpen)
                VStack(alignment: .leading, spacing: 4) {
                    MarqueeText(text: music.title, font: .system(size: 25, weight: .bold))
                    Text(music.artist).font(.system(size: 16)).foregroundStyle(NotchPalette.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    PlayerControls(music: music, accent: Paper.pen, large: true)
                }
                .padding(.vertical, 8)
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 8) {
                source("Apple Music", on: music.player == .music) { music.open(.music) }
                source("Spotify", on: music.player == .spotify) { music.open(.spotify) }
                source("YouTube", on: music.youtubeTab != nil && music.player == nil) {
                    if music.youtubeTab != nil { music.openPlayer() } else { MusicBridge.openYouTube() }
                }
                if music.otherApp != nil, let name = music.sourceName { source(name, on: true) { music.openPlayer() } }
            }
        }
        // Which apps the mixer can turn down.
        .task(id: music.otherApp) {
            while !Task.isCancelled, music.player == nil {
                AppVolumeMixer.shared.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func source(_ name: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle().fill(on ? Paper.pen : NotchPalette.tertiary.opacity(0.5)).frame(width: 6, height: 6)
                Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if on, music.isPlaying, music.soundOut {
                    Visualizer(playing: true, color: Paper.pen).frame(width: 12, height: 9)
                }
            }
            .foregroundStyle(on ? NotchPalette.text : NotchPalette.secondary)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity).frame(height: 34)
            .background(Paper.ink.opacity(on ? 0.16 : 0), in: Capsule())
            .overlay(Capsule().strokeBorder(Paper.ink.opacity(on ? 1 : 0.45), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "\(name), playing from here" : "Open \(name)")
    }
}

/// The artwork, or a dim tile with a note when there's none.
private struct Artwork: View {
    let music: MusicBridge
    let corner: CGFloat
    /// How high it's drawn: a picture with too few pixels for that isn't stretched over it.
    var side: CGFloat = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        Group {
            if let image = music.artwork {
                // A square crop of any shape (a video's 16:9 thumbnail): the clear square takes
                // the frame it's given, the picture fills it and is cut to it.
                let small = side > 100 && CGFloat(image.pixelsHigh) < side
                Color.clear.overlay { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).blur(radius: small ? 24 : 0, opaque: true) }
                    .overlay {
                        if small {
                            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                                .frame(width: CGFloat(image.pixelsWide) * 0.85)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
                        }
                    }
            } else {
                shape.fill(Paper.ink.opacity(0.1)).overlay(Image(systemName: "music.note").foregroundStyle(NotchPalette.secondary))
            }
        }
        .clipShape(shape)
        .accessibilityHidden(true)
    }
}

// MARK: - Shelf

/// Hands its AppKit view to `found`, so AppKit UI (the AirDrop popover) can be pinned to it.
private struct ViewAnchor: NSViewRepresentable {
    let found: (NSView) -> Void
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { found(view) }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

/// The shelf's AirDrop pad. Drop files on it, or click it to send the shelf's selection (all of
/// the shelf when nothing is selected): macOS's own AirDrop window opens with the people and
/// devices nearby (`AirDropSender`). The pad says what it will send, then how it went.
private struct AirDropPad: View {
    let shelf: ShelfStore
    @State private var targeted = false
    private let nearby = NearbyMacs.shared

    var body: some View {
        let items = AirDropSender.sendable(NotchPanel.airDropItems(shelf: shelf.files, selected: shelf.selectedFiles))
        pad(items)
            // The other Macs running ClickBait nearby, by name (user's choice, 2026-11-02):
            // click one to send it the shelf's files, or drop files on it. AirDrop stays the
            // mark's click, for iPhones and other people's Macs.
            .overlay(alignment: .trailing) {
                if !nearby.peers.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(nearby.peers.prefix(2)) { peer in NearbyPill(peer: peer, shelf: shelf, items: items) }
                    }
                    .padding(.trailing, 12)
                }
            }
    }

    private func pad(_ items: [URL]) -> some View {
        let sender = shelf.airDrop
        return Button {
            sender.send(items)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: padSymbol(sender.status))
                    .font(.system(size: 22, weight: .medium)).foregroundStyle(Paper.pen).frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text("AirDrop").font(.system(size: 13, weight: .semibold)).foregroundStyle(NotchPalette.text)
                    Text(nearbySubtitle ?? subtitle(sender.status, sending: items.count))
                        .font(.system(size: 13)).foregroundStyle(NotchPalette.secondary).lineLimit(1)
                }
                Spacer(minLength: CGFloat(min(nearby.peers.count, 2)) * 112)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .shelfBox(lines: 12, lit: targeted)
        .overlay {
            RoundedRectangle(cornerRadius: Look.Corner.card, style: .continuous)
                .strokeBorder(NotchPalette.highlight, lineWidth: 1.5)
                .opacity(targeted ? 1 : 0)
        }
        .scaleEffect(targeted ? 1.03 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: targeted)
        // Cumulative (user's ask, 2026-11-01): a drop joins the selection, and AirDrop offers
        // everything selected, the number the pad shows.
        .catchesDrops { targeted = $0 } drop: { board in
            ShelfDrop.drop(board, into: shelf) { added in
                let files = AirDropSender.sendable(NotchPanel.airDropItems(dropped: added, shelf: [], selected: []))
                guard !files.isEmpty else { return }
                shelf.select(files)
                sender.send(NotchPanel.airDropItems(shelf: shelf.files, selected: shelf.selectedFiles))
            }
        }
        .background(ViewAnchor { sender.padView = $0 })
        .help("Drop files to AirDrop them, or click to AirDrop the shelf's files")
        .accessibilityLabel("AirDrop")
        .accessibilityValue(subtitle(sender.status, sending: items.count))
        .accessibilityHint("Opens the AirDrop window to choose a person or device nearby")
    }

    /// How a send to a nearby Mac is going, while it is.
    private var nearbySubtitle: String? {
        switch nearby.status {
        case .idle: nil
        case .waiting(let name): "waiting for \(name)…"
        case .sending(let name, let progress): "to \(name) · \(Int(progress * 100))%"
        case .sent(let name, let count): "sent \(count) to \(name) ✓"
        case .failed(let why): why
        }
    }

    private func isChoosing(_ status: AirDropSender.Status) -> Bool {
        if case .choosing = status { true } else { false }
    }

    private func padSymbol(_ status: AirDropSender.Status) -> String {
        if case .failed = status { return "exclamationmark.triangle" }
        return targeted || isChoosing(status) ? "square.and.arrow.down.fill" : "square.and.arrow.up"
    }

    /// `sending`: how many files a click hands over (`AirDropSender.sendable`), the one count shown.
    private func subtitle(_ status: AirDropSender.Status, sending: Int) -> String {
        switch status {
        case .choosing(let count): return "Choose who gets \(count == 1 ? "it" : "all \(count)")…"
        case .failed(let message): return message
        case .idle:
            if targeted { return "Release to AirDrop" }
            if sending == 0 { return "Drop files to send" }
            if !shelf.selectedFiles.isEmpty { return "Send \(sending) selected" }
            return sending == 1 ? "Send the file" : "Send all \(sending)"
        }
    }
}

/// Cards: the files dropped here (drag out to use, click to select, right-click to
/// show in Finder), the AirDrop pad and the quick note.
private extension View {
    /// Inventory's boxes: the cream page from behind Toolbox's notes (user's ask, 2026-12-25), tinted while something's over it.
    func shelfBox(lines: CGFloat?, lit: Bool = false) -> some View {
        background { LinedPage(top: lines, sheet: LinedPage.shelf).overlay(NotchPalette.highlight.opacity(lit ? 0.12 : 0)) }
            .clipShape(RoundedRectangle(cornerRadius: Look.Corner.card, style: .continuous))
    }
}

private struct ShelfView: View {
    let shelf: ShelfStore
    @Bindable var note: NotchController.Note
    let onEditing: (Bool) -> Void
    @State private var targeted = false
    @State private var noteFocused = false
    /// A word in the note's header for a moment ("copied", "sent to Notes"), and what Clear
    /// took, for its undo.
    @State private var noteStatus: String?
    /// The file being renamed from its tile (user's ask, 2026-11-01), and the name being typed.
    @State private var renaming: URL?
    @State private var newName = ""
    @FocusState private var renameFocused: Bool
    @State private var cleared: String?

    var body: some View {
        HStack(spacing: 12) {
            // Both wide, one above the other (user's ask, 2026-12-25).
            VStack(spacing: 12) {
                files
                AirDropPad(shelf: shelf).frame(height: 44)
            }
            .frame(width: 370)
            noteCard
        }
    }

    /// Files: a count, select all and drag-the-selection, and the drop area.
    private var files: some View {
        VStack(alignment: .leading, spacing: 8) {
            filesHeader.frame(height: 16)
            filesArea
            if !shelf.files.isEmpty { actions }
        }
        .padding(12)
        .shelfBox(lines: 32, lit: targeted)
    }

    /// For the files picked, or the only one there.
    @ViewBuilder private var actions: some View {
        let picked = shelf.files.count == 1 ? shelf.files : shelf.files.filter(shelf.selectedFiles.contains)
        if picked.isEmpty {
            Text("Click files to choose what to do with them")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(NotchPalette.secondary)
                .frame(maxWidth: .infinity).frame(height: ShelfActions.height)
        } else {
            ShelfActions(files: picked)
        }
    }

    private var filesHeader: some View {
        HStack(spacing: 8) {
            LinedPage.heading("Shelf")
            Text("\(shelf.files.count)/\(ShelfStore.most)").font(.system(size: 12).monospacedDigit()).foregroundStyle(NotchPalette.tertiary)
            Spacer(minLength: 4)
            Button("Paste") { ShelfDrop.paste(into: shelf) }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(NotchPalette.highlight)
                .help("Paste what you copied onto the shelf (⌘V)")
            if shelf.files.count > 1 {
                Button(shelf.selectedFiles.count == shelf.files.count ? "Deselect" : "Select all") {
                    if shelf.selectedFiles.count == shelf.files.count { shelf.clearSelection() } else { shelf.selectAll() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(NotchPalette.highlight)
            }
            if !shelf.files.isEmpty {
                Button("Clear") {
                    shelf.removeAll()
                    SoundCues.play(.sweep)
                }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(NotchPalette.highlight)
                    .help("Take everything off the shelf; the files themselves stay where they are")
            }
            if shelf.selectedFiles.count > 1 {  // one drags by itself
                ZStack {
                    Capsule().fill(NotchPalette.highlight.opacity(0.16))
                    MultiFileDragHandle(urls: shelf.files.filter { shelf.selectedFiles.contains($0) })
                    Label("Drag \(shelf.selectedFiles.count)", systemImage: "hand.draw")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(NotchPalette.highlight)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .allowsHitTesting(false)
                }
                .fixedSize()
                .accessibilityElement()
                .accessibilityLabel("Drag \(shelf.selectedFiles.count) selected files together")
                .accessibilityHint("Drag this control to share the selected files together")
            }
        }
    }

    private static let across = ShelfStore.most / 2

    private var filesArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Look.Corner.tile, style: .continuous)
                .strokeBorder(targeted ? NotchPalette.highlight : Paper.ink.opacity(0.12),
                              style: StrokeStyle(lineWidth: targeted ? 1.5 : 1, dash: shelf.files.isEmpty ? [4, 4] : []))
            if shelf.files.isEmpty {
                VStack(spacing: 4) {
                    Text(targeted ? "Release to add" : "Drop or paste anything here")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(NotchPalette.secondary)
                }
            } else {
                // All ten in sight, two rows of five (user's report, 2026-12-30: "I can only see 5 out of 10").
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    ForEach(0..<2, id: \.self) { row in
                        GridRow {
                            ForEach(row * Self.across..<(row + 1) * Self.across, id: \.self) { index in
                                if shelf.files.indices.contains(index) { file(shelf.files[index]).id(shelf.files[index]) } else { Color.clear }
                            }
                        }
                    }
                }
                .padding(4)
            }
        }
        .frame(maxHeight: .infinity)
        .catchesDrops { targeted = $0 } drop: { ShelfDrop.drop($0, into: shelf) }
        // A click here makes the notch key, so ⌘V pastes onto the shelf; right-click ▸ Paste too.
        .simultaneousGesture(TapGesture().onEnded { ShelfDrop.focusNotch() })
        .contextMenu {
            Button("Paste") { ShelfDrop.paste(into: shelf) }.disabled(!ShelfDrop.canPaste)
        }
        .onAppear {
            ShelfDrop.shelfShown = true
            ShelfDrop.shelf = shelf
            ShelfDrop.listenForPaste(shelf: shelf)
        }
        .onDisappear { ShelfDrop.shelfShown = false }
        .accessibilityLabel(shelf.files.isEmpty ? "Inventory, empty. Drop files, pictures, text or links here." : "Inventory, \(shelf.files.count) files")
    }

    @ViewBuilder private var noteCard: some View {
        if PadController.shared.out { padOut } else { noteIn }
    }

    /// While the pad is out: the page's place, and the way back.
    private var padOut: some View {
        VStack(spacing: 10) {
            Text("The pad is out").font(.system(size: 15, weight: .bold))
            Text("Drag it back to the notch, or").font(.system(size: 13)).foregroundStyle(NotchPalette.secondary)
            Button("Bring it back") { PadController.shared.putBack() }
                .buttonStyle(PlayerPressStyle())
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 14).frame(height: 28)
                .background(NotchPalette.text.opacity(0.1), in: Capsule())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .shelfBox(lines: 32)
    }

    private var noteIn: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 1) {
                if let cleared {
                    Button("cleared · undo") { note.textView?.replaceAll(with: cleared); self.cleared = nil }
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NotchPalette.highlight)
                    Spacer(minLength: 0)
                } else {
                    // Pulled out by its heading: the larger pad (user's ask, 2026-12-31).
                    HStack(spacing: 0) {
                        LinedPage.heading(noteStatus ?? "Note").layoutPriority(1)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 24)
                    .overlay { PadHandle { PadController.shared.pull() }.pointerStyle(.grabIdle).help("Drag it out for the whole pad").accessibilityHidden(true) }
                }
                NotchHeaderIcon(symbol: "list.bullet", label: "Bullet this line", hint: "bullet") { note.onCaret(NoteEditing.toggleBullet) }
                NotchHeaderIcon(symbol: "checklist", label: "Checkbox on this line", hint: "checkbox") { note.onCaret(NoteEditing.toggleCheckbox) }
                NotchHeaderIcon(symbol: "doc.on.doc", label: "Copy the note", hint: "copy", action: copyNote)
                NotchHeaderIcon(symbol: "note.text.badge.plus", label: "Send to Notes", hint: "notes", action: sendToNotes)
                NotchHeaderIcon(symbol: "trash", label: "Clear the note", hint: "clear", action: clearNote)
            }
            ZStack(alignment: .topLeading) {
                NoteTextView(note: note) { focused in
                    noteFocused = focused
                    onEditing(focused)
                }
                if note.text.isEmpty {
                    Text("Write a note…")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(NotchPalette.tertiary)
                        .padding(.leading, NoteTextBox.left).padding(.top, 4)
                        .allowsHitTesting(false)
                }
            }
            .padding([.horizontal, .bottom], -12)  // lines from edge to edge
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .shelfBox(lines: nil)
        .overlay(RoundedRectangle(cornerRadius: Look.Corner.card, style: .continuous)
            .strokeBorder(NotchPalette.highlight.opacity(noteFocused ? 0.5 : 0), lineWidth: 1))
        .overlay(alignment: .bottomTrailing) { expand }
        .animation(.easeOut(duration: 0.14), value: noteFocused)
    }

    /// The note's corner, dragged out or clicked for the whole pad (user's ask, 2026-12-31).
    private var expand: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(LinedPage.heading)
            .frame(width: 30, height: 30)
            .overlay { PadHandle(onClick: { PadController.shared.open() }) { PadController.shared.pull() }.pointerStyle(.grabIdle) }
            .modifier(HoverHint(word: "expand"))
            .accessibilityElement()
            .accessibilityLabel("Take the pad out")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { PadController.shared.open() }
    }

    private func copyNote() { if note.copy() { flash("copied") } }

    private func sendToNotes() {
        Task { if let said = await note.sendToNotes(saying: flash) { flash(said) } }
    }

    /// Clear, with a few seconds to undo (⌘Z works too).
    private func clearNote() {
        guard !note.text.isEmpty else { return ToolHooks.say("nothing to clear") }
        let was = note.text
        note.textView?.replaceAll(with: "")
        if note.textView == nil { note.text = "" }
        cleared = was
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            if cleared == was { cleared = nil }
        }
    }

    private func flash(_ words: String) {
        noteStatus = words
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if noteStatus == words { noteStatus = nil }
        }
    }

    /// From the menu as from a double-click: the notch takes the keyboard (a right-click
    /// doesn't make it key) and the field is ready to type into at once.
    private func startRename(_ url: URL) {
        newName = url.lastPathComponent
        renaming = url
        NSApp.windows.first { $0.isVisible && $0.canBecomeKey && $0.level == WindowLayers.notch }?.makeKey()
        Task { @MainActor in renameFocused = true }
    }

    /// Renames the file on disk, in its own folder; a name without an extension keeps the old one.
    private func finishRename(_ url: URL) {
        defer { renaming = nil }
        do {
            let renamed = try shelf.rename(url, to: newName)
            if renamed != url { flash("renamed to \(renamed.lastPathComponent)") }
        } catch {
            flash("couldn't rename: \(error.localizedDescription)")
        }
    }

    private func file(_ url: URL) -> some View {
        let selected = shelf.selectedFiles.contains(url)
        return VStack(spacing: 0) {
            FileThumbnail(url: url).frame(width: 26, height: 26)
            if renaming == url {
                TextField("Name", text: $newName)
                    .textFieldStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(NotchPalette.text)
                    .multilineTextAlignment(.center).frame(width: 54)
                    .padding(.vertical, 0).background(Paper.ink.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
                    .focused($renameFocused)
                    .onSubmit { finishRename(url) }
                    .onExitCommand { renaming = nil }
                    .accessibilityLabel("New name for \(url.lastPathComponent)")
            } else {
                Text(url.lastPathComponent).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(NotchPalette.secondary).lineLimit(1).frame(width: 54)
                    .onTapGesture(count: 2) { startRename(url) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .help(url.lastPathComponent)
        .background(selected ? NotchPalette.highlight.opacity(0.16) : Paper.ink.opacity(0.045),
                    in: RoundedRectangle(cornerRadius: Look.Corner.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Look.Corner.tile, style: .continuous)
            .strokeBorder(selected ? NotchPalette.highlight.opacity(0.75) : Paper.ink.opacity(0.07), lineWidth: 1))
        .overlay(alignment: .topLeading) {
            if selected {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(NotchPalette.highlight)
                    .background(NotchPalette.well, in: Circle()).offset(x: -2, y: -2)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button { shelf.remove(url) } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(NotchPalette.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(url.lastPathComponent) from the shelf")
        }
        .onTapGesture { shelf.toggleSelection(url) }
        .onContinuousHover { phase in
            if case .active = phase { Glance.shared.shelved = url } else if Glance.shared.shelved == url { Glance.shared.shelved = nil }
        }
        .onDisappear { if Glance.shared.shelved == url { Glance.shared.shelved = nil } }
        .contextMenu {
            Button("Rename…") { startRename(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button(shelf.selectedFiles.contains(url) ? "Deselect" : "Select") { shelf.toggleSelection(url) }
            Button("Remove from shelf", role: .destructive) { shelf.remove(url) }
        }
        .draggable(url)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(url.lastPathComponent)
        .accessibilityHint(selected ? "Selected for a group drag. Click to deselect, or drag this file individually." : "Click to select for a group drag, or drag this file individually.")
    }
}

/// Internet Mode in the notch's header (user's ask, 2026-10-25): a sliding Aqua switch in
/// light blue both ways (user's choice), "local" with a lock on the left or "online" with a
/// globe on the right. Same switch as the menu bar's.
struct InternetSwitch: View {
    let internet: InternetMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stripInk) private var stripInk

    var body: some View {
        let on = internet.isOn, ink = stripInk ?? Paper.ink
        Button { internet.toggle() } label: {
            // Both are always there, so the pill keeps one width and nothing beside it moves: one rolls
            // out as the other rolls in (user's report, 2026-12-27: "ugly and choppy").
            ZStack {
                words("On this Mac", "lock.fill").foregroundStyle(ink)
                    .opacity(on ? 0 : 1).offset(y: on && !reduceMotion ? -14 : 0)
                words("Online", "globe").foregroundStyle(NotchPalette.well)
                    .opacity(on ? 1 : 0).offset(y: on || reduceMotion ? 0 : 14)
            }
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background { Capsule().fill(ink).opacity(on ? 1 : stripInk == nil ? 0.12 : 0) }
            .overlay(Capsule().strokeBorder(ink.opacity(stripInk == nil ? 0 : 0.6), lineWidth: 1))
            .clipShape(Capsule())
            .contentShape(Capsule())
            .animation(reduceMotion ? .easeOut(duration: 0.15) : Look.Motion.reveal, value: on)
        }
        .buttonStyle(.plain)
        .help(on ? "Online: lookups and thumbnails can go online. Click for local only." : "Local: nothing leaves this Mac. Click to go online.")
        .accessibilityLabel("Internet Mode")
        .accessibilityValue(on ? "on" : "off")
        .accessibilityAddTraits(.isToggle)
    }

    private func words(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold))
                .offset(y: symbol == "globe" ? -0.5 : 0)  // it lands a pixel low in its line
            Text(text).font(.system(size: 12, weight: .semibold))
        }
    }
}

/// The cover (or the mark standing in for it) under the pointer: it lifts a little, the
/// pointer becomes a hand, and the companion's pill says "take me there!" (user's ask,
/// 2026-11-01: nothing showed the cover could be clicked).
struct TakeMeThere: ViewModifier {
    /// Set by the app delegate: the pill's words, or nil to take them away.
    @MainActor static var say: ((String?) -> Void)?
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering && !reduceMotion ? 1.05 : 1)
            .animation(Look.Motion.press, value: hovering)
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                Self.say?(inside ? "take me there!" : nil)
            }
            .onDisappear {
                if hovering { NSCursor.pop(); Self.say?(nil) }
            }
    }
}

/// A tap that does `action`, only while `on` (the mark standing in for a cover).
private struct OpenOnTap: ViewModifier {
    let on: Bool
    let label: String
    let action: () -> Void

    func body(content: Content) -> some View {
        if on {
            content
                .modifier(TakeMeThere())
                .onTapGesture(perform: action)
                .help(label)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: Text(label), action)
        } else {
            content
        }
    }
}

/// A shelf file as Finder shows it (user's ask, 2026-11-02): the picture itself, a video's frame,
/// a PDF's page, a song's cover, a folder's own icon; Finder's plain icon until it's ready or when
/// Quick Look has none. Made once per file and kept (`cache`).
struct FileThumbnail: View {
    let url: URL
    var side: CGFloat = 64
    @State private var image: NSImage?
    @MainActor private static let cache = NSCache<NSString, NSImage>()
    private var key: NSString { "\(Int(side)) \(url.path)" as NSString }

    var body: some View {
        Image(nsImage: image ?? Self.cache.object(forKey: key) ?? NSWorkspace.shared.icon(forFile: url.path))
            .resizable().aspectRatio(contentMode: .fit)
            .task(id: url) {
                if let cached = Self.cache.object(forKey: key) { image = cached; return }
                if PageSaver.isPage(url) {  // its own picture: Quick Look could go online for one
                    guard let page = await PageSaver.picture(in: url) else { return }
                    Self.cache.setObject(page, forKey: key)
                    image = page
                    return
                }
                let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: side, height: side),
                                                           scale: NSScreen.main?.backingScaleFactor ?? 2,
                                                           representationTypes: [.icon, .thumbnail])
                guard let made = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return }
                Self.cache.setObject(made.nsImage, forKey: key)
                image = made.nsImage
            }
    }
}

/// What can be done with the files picked on the Shelf, right under them (user's ask, 2026-12-30: it was
/// in the header, for whichever file the pointer last crossed). The drop ring's own actions, words and
/// symbols; one with a choice to make (Shrink, Convert, Move to) shows its choices in place.
struct ShelfActions: View {
    let files: [URL]
    @State var opened: DropRing.Option?
    /// Always two rows' room, so nothing moves as files are picked.
    static let height: CGFloat = 2 * row + gap
    private static let row = ActionPill.height, gap: CGFloat = 4

    private struct Item { let title: String, says: String, symbol: String?, tone: Color, act: () -> Void }

    var body: some View {
        let items = items
        // Not a lazy grid: in the test's window its buttons took no clicks (2026-12-30).
        Grid(horizontalSpacing: Self.gap, verticalSpacing: Self.gap) {
            ForEach(0..<2, id: \.self) { row in
                GridRow {
                    ForEach(row * 4..<row * 4 + 4, id: \.self) { index in
                        if items.indices.contains(index) {
                            Button(action: items[index].act) { ActionPill(title: items[index].title, symbol: items[index].symbol, tone: items[index].tone) }
                                .accessibilityLabel(items[index].says)
                        } else {
                            Color.clear.frame(height: Self.row)
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .frame(height: Self.height)
        .onChange(of: files) { opened = nil }
    }

    /// Eight at most: every action but the Shelf's and AirDrop's, or a way back and up to four choices.
    private var items: [Item] {
        let drag = DropRingController.drag(of: files), places = DropRingController.places(for: files), green = CompanionTone.action.color
        let archives = !drag.kinds.isEmpty && drag.kinds.allSatisfy { $0 == .archive }
        let what = files.count == 1 ? files[0].lastPathComponent : "\(files.count) files"
        if let opened {
            let name = opened.title(archives: archives)
            return [Item(title: name, says: "Back to all the actions", symbol: "chevron.left", tone: Paper.ink) { self.opened = nil }]
                + DropRingController.choices(of: opened, drag: drag, places: places).enumerated().map { index, choice in
                    Item(title: choice, says: "\(name) \(choice), \(what)", symbol: nil, tone: green) {
                        ShelfDrop.act?(opened, index, files)
                        self.opened = nil
                    }
                }
        }
        return DropRing.options(for: drag).filter { $0 != .shelf && $0 != .airDrop }.map { option in
            let choices = DropRingController.choices(of: option, drag: drag, places: places)
            // One format to turn it into: straight to it.
            let title = option == .convert && choices.count == 1 ? "To \(choices[0])" : option.title(archives: archives)
            return Item(title: title, says: "\(title), \(what)", symbol: option.symbol(archives: archives), tone: green) {
                if choices.count > 1 { opened = option } else { ShelfDrop.act?(option, choices.isEmpty ? nil : 0, files) }
            }
        }
    }

}

/// An action's pill, on the Shelf and on a copied link.
struct ActionPill: View {
    let title: String
    let symbol: String?
    var tone = CompanionTone.action.color
    /// As wide as its place, or as its words.
    var fills = true
    static let height: CGFloat = 24

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(tone) }
            Text(PillCase.lowered(title)).font(.system(size: 12, weight: .semibold)).foregroundStyle(Paper.ink).lineLimit(1)
        }
        .padding(.horizontal, fills ? 0 : 8)
        .frame(maxWidth: fills ? .infinity : nil).frame(height: Self.height)
        .background(tone.opacity(0.2), in: Capsule())
        .contentShape(Capsule())
    }
}

/// One nearby Mac in the pad: click to send the shelf's selection (all of it when nothing is
/// selected), or drop files on it.
private struct NearbyPill: View {
    let peer: NearbyMacs.Peer
    let shelf: ShelfStore
    let items: [URL]
    @State private var targeted = false

    var body: some View {
        Button { NearbyMacs.shared.send(items, to: peer) } label: {
            Label(peer.name, systemImage: "laptopcomputer")
                .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                .padding(.horizontal, 8).frame(height: 20)
                .frame(maxWidth: 104)
                .background(NotchPalette.highlight.opacity(targeted ? 0.6 : 0.22), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(NotchPalette.text)
        .dropDestination(for: URL.self) { urls, _ in
            let files = AirDropSender.sendable(urls)
            guard !files.isEmpty else { return false }
            NearbyMacs.shared.send(files, to: peer)
            return true
        } isTargeted: { targeted = $0 }
        .help("Send to \(peer.name), Mac to Mac")
        .accessibilityLabel("Send to \(peer.name)")
    }
}

extension View {
    /// A page in an open card, under its header. No scroll bars: a mouse's would push the rows in on one side.
    func cardTool() -> some View { padding(DeckLayout.page).scrollIndicators(.never) }
}

/// A bubble page's content height, as it would be with no room limit, told to the notch so it
/// fits the page (`Model.fitPage`).
private struct PageHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private extension View {
    /// The key is the page's own, taken when it's built: a page fading out still measures, and
    /// must not size the page fading in.
    func fitsNotch(_ model: NotchController.Model) -> some View {
        let key = model.pageKey
        return fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { Color.clear.preference(key: PageHeightKey.self, value: $0.size.height) })
            .onPreferenceChange(PageHeightKey.self) { height in
                guard height > 0 else { return }
                MainActor.assumeIsolated { model.fitPage(key, Double(height)) }
            }
    }
}

/// The morning greeting, typed out a letter at a time: its first sentence as the headline
/// ("Good morning, Balaji."), the rest under it as the body, with room around both (user's
/// report, 2026-11-02: "not spaced, designed, formatted properly"). The notch grows a line at a
/// time as they wrap (`fitsNotch`). Reduce Motion: all at once.
struct MorningCard: View {
    let text: String
    /// All at once (renders).
    var instant = false
    static let perCharacter = 0.03
    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The first sentence, and the rest.
    private var parts: (headline: String, body: String) {
        guard let end = text.range(of: #"[.!?](\s|$)"#, options: .regularExpression) else { return (text, "") }
        return (String(text[..<end.upperBound]).trimmingCharacters(in: .whitespaces),
                String(text[end.upperBound...]).trimmingCharacters(in: .whitespaces))
    }

    var body: some View {
        let (headline, rest) = parts
        let visible = instant ? text.count : shown
        let headShown = min(visible, headline.count)
        let bodyShown = max(0, visible - headline.count)
        VStack(alignment: .leading, spacing: 8) {
            Text(String(headline.prefix(headShown)))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(NotchPalette.text)
            if !rest.isEmpty {
                Text(String(rest.prefix(bodyShown)))
                    .font(.system(size: 13))
                    .foregroundStyle(NotchPalette.secondary)
                    .lineSpacing(4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .task(id: text) {
            let total = headline.count + rest.count
            if reduceMotion { shown = total; return }
            shown = 0
            while shown < total, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.perCharacter))
                shown += 1
            }
        }
    }
}
