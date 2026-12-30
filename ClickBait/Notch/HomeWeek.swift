import ClickBaitCore
import SwiftUI

/// Home's days ahead (user's ask, 2026-12-30, after NotchOwl's week): reminders with no day, then three
/// days, dragged from one to another. In Apple's Reminders and Calendar, on this Mac.
@MainActor @Observable
final class HomeWeek {
    static let shared = HomeWeek()
    /// What the paper tag over the field says.
    enum Tag: Equatable {
        case said(String)
        /// Others are invited, so it's asked first.
        case asks(AgendaEntry, from: Date?, to: Date?)
    }
    private(set) var start = Calendar.current.startOfDay(for: .now)
    /// By day; nil is no day.
    private(set) var lists: [Date?: [AgendaEntry]] = [:]
    private(set) var tag: Tag?
    @ObservationIgnored private var tagTask: Task<Void, Never>?

    var days: [Date?] {
        [nil] + (0..<3).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }

    func open(on day: Date) {
        clear()
        show(from: day)
    }

    /// Three days on or back; 0 is today.
    func turn(_ pages: Int) {
        show(from: pages == 0 ? .now : Calendar.current.date(byAdding: .day, value: pages * 3, to: start) ?? start)
    }

    private func show(from day: Date) {
        start = Calendar.current.startOfDay(for: day)
        Task { await refresh() }
    }

    #if DEBUG
    @ObservationIgnored private var filled = false
    /// For pictures and tests: no calendar read or changed.
    func debugFill(_ lists: [Date?: [AgendaEntry]], tag: Tag? = nil) { (self.lists, self.tag, filled) = (lists, tag, true) }
    func debugEmpty() { (lists, tag, filled) = ([:], nil, false) }
    #endif

    func refresh() async {
        #if DEBUG
        if filled { return }
        #endif
        let first = start
        var found: [Date?: [AgendaEntry]] = [nil: await MorningBrief.undated()]
        for day in days.compactMap({ $0 }) {
            let (reminders, events) = await MorningBrief.items(on: day)
            found[day] = Self.inOrder(events + reminders)
        }
        if first == start { lists = found }
    }

    /// Public holidays, then by time, then what has none.
    static func inOrder(_ entries: [AgendaEntry]) -> [AgendaEntry] {
        entries.filter(\.holiday) + entries.filter { $0.timed && !$0.holiday }.sorted { $0.date < $1.date } + entries.filter { !$0.timed && !$0.holiday }
    }

    // MARK: Changes

    /// Dropped on another day. False if it can't go there.
    @discardableResult
    func drop(_ entry: AgendaEntry, from: Date?, to: Date?, agreed: Bool = false) -> Bool {
        guard from != to else { return false }
        guard let new = entry.moved(from: from, to: to) else {
            if to == nil { say("An event needs a day") }
            return false
        }
        if entry.others, !agreed {
            put(.asks(entry, from: from, to: to), for: nil)
            return false
        }
        clear()
        // Shown there at once; read again when it's saved.
        lists[from]?.removeAll { $0.id == entry.id }
        lists[to] = Self.inOrder((lists[to] ?? []) + [new])
        change { try await AgendaStore.save(entry, as: new) }
        return true
    }

    /// Yes or no to moving something others are invited to.
    func answer(_ yes: Bool) {
        guard case .asks(let entry, let from, let to) = tag else { return }
        clear()
        if yes { drop(entry, from: from, to: to, agreed: true) }
    }

    func finish(_ entry: AgendaEntry, on day: Date?) {
        lists[day]?.removeAll { $0.id == entry.id }
        change { try await AgendaStore.finish(entry) }
    }

    /// Adds a reminder for the day said in it, else `day`. False if it wasn't.
    func add(_ text: String, on day: Date?) async -> Bool {
        let (words, day) = Self.read(text, on: day)
        do {
            let due = ReminderStore.parts(words, on: day).due.flatMap { Calendar.current.date(from: $0) }
            let added = try await ReminderStore.add(words, on: day)
            say(due == nil ? "Added to someday" : "Added for \(added.due)")
            if let due, !days.contains(Calendar.current.startOfDay(for: due)) { start = Calendar.current.startOfDay(for: due) }
            await refresh()
            return true
        } catch {
            say(error.localizedDescription)
            return false
        }
    }

    /// "renew passport someday" has no day, whichever was picked.
    static func read(_ text: String, on day: Date?) -> (text: String, day: Date?) {
        var words = text.split(whereSeparator: \.isWhitespace)
        guard words.count > 1, words.last?.lowercased().trimmingCharacters(in: .punctuationCharacters) == "someday" else { return (text, day) }
        words.removeLast()
        return (words.joined(separator: " "), nil)
    }

    /// What it understood so far: "call mom · tomorrow, 17:00".
    static func preview(_ text: String, on day: Date?) -> String? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let (words, day) = read(text, on: day), (title, due) = ReminderStore.parts(words, on: day)
        return "\(title) · \(due == nil ? "someday" : ReminderStore.describe(due, calendar: .current))"
    }

    static func name(_ day: Date?) -> String { day.map { ReminderStore.describe($0) } ?? "someday" }

    private func change(_ work: @escaping @MainActor () async throws -> Void) {
        #if DEBUG
        if filled { return }
        #endif
        Task {
            do { try await work() } catch { say(error.localizedDescription) }
            await refresh()
        }
    }

    // MARK: The tag

    func say(_ words: String) { put(.said(words), for: .seconds(4)) }

    func clear() {
        tagTask?.cancel()
        tag = nil
    }

    private func put(_ new: Tag, for time: Duration?) {
        tagTask?.cancel()
        tag = new
        guard let time else { return }
        tagTask = Task { [weak self] in
            try? await Task.sleep(for: time)
            if !Task.isCancelled { self?.tag = nil }
        }
    }
}

/// What's being dragged: only the lifted note and the days' edges read it, so nothing else is drawn again.
@MainActor @Observable
private final class WeekDrag {
    var entry: AgendaEntry?
    var place = CGPoint.zero
    var tilt = 0.0
    /// The day under it (its place in `HomeWeek.days`).
    var over: Int?
}

/// The days ahead, over Home's card: its back arrow goes back.
struct HomeWeekPage: View {
    let model: NotchController.Model
    @State private var week = HomeWeek.shared
    @State private var drag = WeekDrag()

    static let gap: CGFloat = 8
    static let head: CGFloat = 28
    static let width = (CalculatorPage.size.width - 3 * gap) / 4
    static let height = CalculatorPage.size.height - head - WeekField.height - 2 * gap

    /// The day at a place on the page; nil off the notes.
    static func day(at place: CGPoint) -> Int? {
        guard (0..<CalculatorPage.size.width).contains(place.x), (head + gap..<head + gap + height).contains(place.y) else { return nil }
        return min(3, Int(place.x / (width + gap)))
    }

    var body: some View {
        VStack(spacing: Self.gap) {
            header
            HStack(spacing: Self.gap) {
                ForEach(Array(week.days.enumerated()), id: \.offset) { index, day in
                    WeekNote(index: index, day: day, entries: week.lists[day] ?? [], drag: drag, onDrag: { move($0, $1, from: day) }) { release($0, $1, from: day) }
                }
            }
            .frame(height: Self.height)
            WeekField(model: model)
        }
        .frame(width: CalculatorPage.size.width, height: CalculatorPage.size.height, alignment: .top)
        .overlay(alignment: .topLeading) { LiftedNote(drag: drag) }
        .coordinateSpace(.named("week"))
        .onDisappear { week.clear() }
    }

    private var header: some View {
        let last = week.days.last ?? nil
        return HStack(spacing: 4) {
            Text("The days ahead").font(.system(size: 17, weight: .bold))
            Spacer()
            arrow("chevron.left", "Earlier days", -1)
            Button { week.turn(0) } label: {
                Text("\(week.start.formatted(.dateTime.day().month(.abbreviated))) – \((last ?? week.start).formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.system(size: 14, weight: .bold)).lineLimit(1).frame(width: 128, height: Self.head).contentShape(Rectangle())
            }
            .buttonStyle(PlayerPressStyle())
            .help("Back to today")
            .accessibilityHint("Goes back to today")
            arrow("chevron.right", "Later days", 1)
        }
        .frame(height: Self.head)
    }

    private func arrow(_ symbol: String, _ label: String, _ pages: Int) -> some View {
        Button { week.turn(pages) } label: {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold)).frame(width: 28, height: Self.head).contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    private func move(_ entry: AgendaEntry, _ value: DragGesture.Value, from: Date?) {
        if drag.entry == nil { drag.entry = entry }
        drag.place = value.location
        drag.tilt = min(max(value.velocity.width / 60, -9), 9) - 3
        let over = Self.day(at: value.location)
        if over != drag.over { drag.over = over }
    }

    private func release(_ entry: AgendaEntry, _ value: DragGesture.Value, from: Date?) {
        (drag.entry, drag.over) = (nil, nil)
        guard let index = Self.day(at: value.location) else { return }
        // The week's only sound (user's ask, 2026-12-30): a page turning as it lands.
        if week.drop(entry, from: from, to: week.days[index]) { SoundCues.play(.turn) }
    }
}

/// One day's paper note; today's is warm white with a thin line.
private struct WeekNote: View {
    let index: Int
    let day: Date?
    let entries: [AgendaEntry]
    let drag: WeekDrag
    let onDrag: (AgendaEntry, DragGesture.Value) -> Void
    let onDrop: (AgendaEntry, DragGesture.Value) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let today = day.map(Calendar.current.isDateInToday) ?? false, lit = drag.over == index
        let shape = RoundedRectangle(cornerRadius: Look.Corner.card, style: .continuous)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(day.map { today ? "today" : $0.formatted(.dateTime.weekday(.abbreviated)).lowercased() } ?? "someday").font(.system(size: 14, weight: .bold))
                if let day { Text(day, format: .dateTime.day()).font(.system(size: 13)).foregroundStyle(NotchPalette.secondary) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(entries) { entry in
                        WeekRow(entry: entry, day: day)
                            .opacity(drag.entry?.id == entry.id ? 0.25 : 1)
                            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("week"))
                                .onChanged { onDrag(entry, $0) }
                                .onEnded { onDrop(entry, $0) }, isEnabled: entry.editable)
                    }
                }
            }
        }
        .padding(.top, 8).padding(.leading, 8).padding(.trailing, 4).padding(.bottom, 4)
        .frame(width: HomeWeekPage.width, height: HomeWeekPage.height, alignment: .topLeading)
        .background { ZStack { today ? Paper.blush : Paper.ink.opacity(lit ? 0.12 : 0.065); if today { PaperGrain(pale: true) } }.clipShape(shape) }
        .overlay { if lit { shape.strokeBorder(Paper.ink, lineWidth: 1) } }
        .offset(y: lit && !reduceMotion ? -3 : 0)
        .animation(Look.Motion.press, value: lit)
    }
}

private struct WeekRow: View {
    let entry: AgendaEntry
    let day: Date?

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            if entry.kind == .reminder, entry.editable {
                Button { HomeWeek.shared.finish(entry, on: day) } label: { mark("circle").contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .help("Done")
                    .accessibilityLabel("Mark \(entry.title) done")
            } else {
                mark(entry.holiday ? "flag.fill" : entry.kind == .event ? "calendar" : "circle").accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.title).font(.system(size: 13, weight: entry.holiday ? .semibold : .regular)).lineLimit(2)
                if entry.timed { Text(entry.date, format: .dateTime.hour().minute()).font(.system(size: 12)).foregroundStyle(NotchPalette.secondary) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Move a day later") { shift(1) }
            .accessibilityAction(named: "Move a day earlier") { shift(-1) }
            Spacer(minLength: 0)
        }
        .foregroundStyle(entry.holiday ? HomeCalendar.dayOff : NotchPalette.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .help(entry.title)
    }

    private func mark(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 12)).frame(width: 16, height: 16)
    }

    private func shift(_ days: Int) {
        guard entry.editable else { return }
        let to = day.map { Calendar.current.date(byAdding: .day, value: days, to: $0) ?? $0 } ?? (days > 0 ? HomeWeek.shared.start : nil)
        HomeWeek.shared.drop(entry, from: day, to: to)
    }
}

/// What's dragged, lifted off its note and tilting with the way it goes.
private struct LiftedNote: View {
    let drag: WeekDrag
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let entry = drag.entry {
            let shape = RoundedRectangle(cornerRadius: Look.Corner.tile, style: .continuous)
            WeekRow(entry: entry, day: nil)
                .padding(8)
                .frame(width: HomeWeekPage.width)
                .background { ZStack { Paper.blush; PaperGrain(pale: true) }.clipShape(shape) }
                .overlay(shape.strokeBorder(Paper.ink, lineWidth: 1))
                .rotationEffect(.degrees(reduceMotion ? 0 : drag.tilt))
                .animation(.easeOut(duration: 0.15), value: drag.tilt)
                // Kept on the page, which the card's edge would cut.
                .offset(x: min(max(drag.place.x - 24, 0), CalculatorPage.size.width - HomeWeekPage.width), y: drag.place.y - 16)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Adds a reminder, typed or spoken; the paper tag over it says the day and time it understood.
private struct WeekField: View {
    static let height: CGFloat = 34
    private enum Voice { case ready, listening, writing }
    let model: NotchController.Model
    @State private var week = HomeWeek.shared
    @State private var draft = ""
    @State private var voice = Voice.ready
    @State private var adding = false
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            if voice == .listening { bars } else {
                TextField("", text: $draft, prompt: Text(voice == .writing ? "Working out what you said…" : "Add a reminder, or say it").foregroundStyle(NotchPalette.tertiary))
                    .textFieldStyle(.plain).font(.system(size: 14))
                    .focused($typing)
                    .onSubmit(add)
                    .accessibilityLabel("Add a reminder")
            }
            Button(action: tapVoice) {
                Image(systemName: voice == .listening ? "stop.fill" : "mic.fill").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(voice == .listening ? NotchPalette.well : Paper.ink)
                    .frame(width: 24, height: 24).background(voice == .listening ? Paper.pen : .clear, in: Circle()).contentShape(Circle())
            }
            .buttonStyle(PlayerPressStyle())
            .disabled(voice == .writing)
            .help(voice == .listening ? "Stop" : "Say a reminder")
            .accessibilityLabel(voice == .listening ? "Stop" : "Say a reminder")
            if voice != .listening {
                Button(action: add) {
                    Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(draft.isEmpty ? Paper.ink : NotchPalette.well)
                        .frame(width: 24, height: 24).background(draft.isEmpty ? Paper.ink.opacity(0.14) : Paper.pen, in: Circle()).contentShape(Circle())
                }
                .buttonStyle(PlayerPressStyle())
                .help("Add")
                .accessibilityLabel("Add")
            }
        }
        .padding(.leading, 14).padding(.trailing, 5)
        .frame(height: Self.height)
        // Dictation's own green while it listens (user's ask, 2026-12-30).
        .background(voice == .listening ? CompanionTone.action.color : Paper.field, in: Capsule())
        .animation(.easeOut(duration: 0.15), value: voice)
        .overlay(alignment: .bottomLeading) { tag.padding(.bottom, Self.height - 4) }  // just over what's typed
        .onChange(of: typing || voice != .ready) { _, now in model.editing = now }
        .onChange(of: model.chat.voiceDrops) { if voice == .listening { voice = .ready } }
        .onChange(of: draft) { if !draft.isEmpty { week.clear() } }
        .onDisappear {
            if voice == .listening { model.chat.voice.cancel() }
            model.editing = false
        }
    }

    /// They follow the voice.
    private var bars: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            let level = Double(model.chat.voice.level()), time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 0) {
                ForEach(0..<72, id: \.self) { index in
                    let wave = reduceMotion ? 0.5 : abs(sin(Double(index) * 0.7 + time * 5) * sin(Double(index) * 0.23 - time * 2))
                    Capsule().fill(Paper.warm).frame(width: 3, height: 3 + 17 * min(1, level * 1.4) * wave).frame(maxWidth: .infinity)
                }
            }
        }
        .frame(height: 20)
        .accessibilityElement()
        .accessibilityLabel("Listening")
    }

    @ViewBuilder private var tag: some View {
        switch week.tag {
        case .said(let words): paper(words) { EmptyView() }
        case .asks(let entry, _, let to):
            paper("Others are invited to \(entry.title) and may be told. Move it to \(HomeWeek.name(to))?") {
                choice("Yes") { week.answer(true) }
                choice("No") { week.answer(false) }
            }
        case nil:
            if voice != .listening, let words = HomeWeek.preview(draft, on: week.start) { paper(words) { EmptyView() } }
        }
    }

    private func choice(_ words: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(words).underline().font(.system(size: 13, weight: .bold)).padding(.vertical, 4).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    private func paper(_ words: String, @ViewBuilder _ buttons: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return HStack(spacing: 8) {
            Text(words).font(.system(size: 13, weight: .semibold)).lineLimit(2)
            buttons()
        }
        .padding(.horizontal, 8).frame(minHeight: 26)
        .fixedSize(horizontal: false, vertical: true)
        .background { ZStack { Paper.blush; PaperGrain(pale: true) }.clipShape(shape) }
        .overlay(shape.strokeBorder(Paper.ink, lineWidth: 1))
        .rotationEffect(.degrees(-1.5))
        .frame(width: 520, alignment: .leading)
        .padding(.leading, 12)
    }

    private func add() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { typing = true; return }
        guard !adding else { return }
        adding = true
        Task {
            // Kept in the field if it wasn't added.
            if await week.add(text, on: week.start), draft.trimmingCharacters(in: .whitespacesAndNewlines) == text { draft = "" }
            adding = false
        }
    }

    /// Records until stop; what it heard waits in the field to be added.
    private func tapVoice() {
        switch voice {
        case .writing: return
        case .ready:
            week.clear()
            if let reason = model.chat.voice.start() { week.say(reason) } else { voice = .listening }
        case .listening:
            voice = .writing
            Task { @MainActor in
                let heard = await model.chat.voice.finish()
                voice = .ready
                switch heard {
                case .success(let words) where words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty: week.say("Didn't hear anything. Try again")
                case .success(let words):
                    draft = words
                    LookupField.takeNotchKeyboard()
                    typing = true
                case .failure(let error): week.say(error.message)
                }
            }
        }
    }
}
