import ClickBaitCore
import EventKit
import SwiftUI

/// Home's calendar: the day picked in it (today until another is) and what's on it, read on this Mac when the notch opens, only if allowed.
@MainActor @Observable
final class HomeDay {
    static let shared = HomeDay()
    private(set) var events: [AgendaEntry] = []
    private(set) var reminders: [AgendaEntry] = []
    private(set) var allowed = HomeDay.isAllowed
    private(set) var picked = Calendar.current.startOfDay(for: .now)
    /// Any moment in the month shown.
    private(set) var month = Date.now
    /// The shown month's days with an event.
    private(set) var busy: Set<Int> = []
    /// Its public holidays, from the Mac's own holiday calendar for the country its time zone is in.
    private(set) var daysOff: Set<Int> = []
    /// Today is what's shown, so it moves on with the day.
    @ObservationIgnored private var followsToday = true

    private init() {
        // Somewhere else now: its day and its holidays.
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                NSTimeZone.resetSystemTimeZone()
                self?.pick(.now)
            }
        }
    }

    /// Midnight has passed since today was picked.
    func catchUp(now: Date = .now) {
        guard followsToday, !Calendar.current.isDate(picked, inSameDayAs: now) else { return }
        picked = Calendar.current.startOfDay(for: now)
        month = picked
        (events, reminders) = ([], [])
    }

    nonisolated private static var isAllowed: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess || EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }

    var isToday: Bool { Calendar.current.isDateInToday(picked) }

    func pick(_ day: Date) {
        picked = Calendar.current.startOfDay(for: day)
        followsToday = isToday
        month = picked
        (events, reminders) = ([], [])
        Task { await refresh() }
    }

    /// The day `count` days on (the arrow keys).
    func step(_ count: Int) {
        if let day = Calendar.current.date(byAdding: .day, value: count, to: picked) { pick(day) }
    }

    func turn(_ months: Int) {
        guard let next = Calendar.current.date(byAdding: .month, value: months, to: month) else { return }
        (month, busy, daysOff) = (next, [], [])
        Task { await refresh() }
    }

    #if DEBUG
    /// For pictures: a day with things on it, no calendar read.
    @ObservationIgnored private var filled = false
    func debugFill(events: [MorningCards.Item], reminders: [MorningCards.Item], holiday: String? = nil) {
        func entries(_ items: [MorningCards.Item], _ kind: AgendaEntry.Kind) -> [AgendaEntry] {
            items.map { .init(kind: kind, key: $0.title, title: $0.title, date: $0.time ?? picked, timed: $0.time != nil) }
        }
        (self.events, self.reminders, allowed, filled) = (entries(events, .event), entries(reminders, .reminder), true, true)
        if let holiday {
            self.events.insert(.init(kind: .event, key: holiday, title: holiday, date: picked, timed: false, editable: false, holiday: true), at: 0)
            daysOff = [Calendar.current.component(.day, from: picked)]
        }
    }
    func debugEmpty() { filled = false; pick(.now) }
    #endif

    func refresh() async {
        catchUp()
        #if DEBUG
        if filled { return }
        #endif
        // Off the main thread: macOS takes up to 60 ms to say.
        allowed = await Task.detached { Self.isAllowed }.value
        guard allowed else { return }
        let (day, shown) = (picked, month)
        let found = await MorningBrief.items(on: day)
        if day == picked { (reminders, events) = found }
        let days = await MorningBrief.markedDays(in: shown)
        if shown == month { (busy, daysOff) = days }
    }

    /// Asks once; macOS doesn't ask again after a no, so then it opens System Settings.
    func allow() async {
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined || EKEventStore.authorizationStatus(for: .reminder) == .notDetermined {
            await MorningBrief.askAccess()
        } else if let page = PermissionKind.calendars.settingsURL {
            NSWorkspace.shared.open(page)
        }
        await refresh()
    }
}

/// Home's list: what's on the day picked, then what's due. Click one to change it (user's ask, 2026-12-25).
struct HomeAgenda: View {
    let model: NotchController.Model
    @State private var day = HomeDay.shared
    @State private var draft = ""
    /// What adding the last one said, in place of the prompt; or why it didn't work.
    @State private var said: String?
    @State private var problem: String?
    /// The field adds an event instead of a reminder.
    @State private var addsEvent = false
    @State private var editing: AgendaEntry?
    @State private var asked: String?
    @State private var hovered: String?
    @FocusState private var typing: Bool

    var body: some View {
        let rows = day.events.filter(\.holiday) + day.events.filter { !$0.holiday } + day.reminders
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button(action: openWeek) {
                    Text(day.isToday ? "Today" : day.picked.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 15, weight: .bold)).lineLimit(1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(day.allowed)
                .accessibilityHidden(true)  // the button beside it says it
                Spacer()
                if day.allowed {
                    NotchHeaderIcon(symbol: "arrow.up.forward.app", label: "Open Calendar") {
                        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { NSWorkspace.shared.open(app) }
                    }
                    NotchHeaderIcon(symbol: "arrow.up.left.and.arrow.down.right", label: "Open the days ahead", action: openWeek)
                }
            }
            if !day.allowed {
                Text("See your events, reminders and public holidays here. They stay on this Mac.")
                    .font(.system(size: 14)).foregroundStyle(NotchPalette.secondary)
                Spacer(minLength: 0)
                Button("Allow access") { Task { await day.allow() } }.buttonStyle(PaperButtonStyle(selected: true))
            } else if let editing {
                AgendaEditor(entry: editing) { change($0) } onCancel: { self.editing = nil }
                Spacer(minLength: 0)
            } else if rows.isEmpty {
                Text(day.isToday ? "Nothing left today" : "Nothing on this day").font(.system(size: 14)).foregroundStyle(NotchPalette.secondary)
            } else {
                ScrollView(showsIndicators: false) { VStack(spacing: 4) { ForEach(rows) { entry in
                    row(entry).overlay(alignment: .bottom) {
                        if entry.id != rows.last?.id { DottedLine().foregroundStyle(Paper.ink.opacity(0.4)).offset(y: 3) }
                    }
                } } }
            }
            if day.allowed {
                if rows.isEmpty, editing == nil { Spacer(minLength: 0) }
                if let problem { Text(problem).font(.system(size: 12)).foregroundStyle(NotchPalette.secondary).lineLimit(2) }
                if editing == nil { field }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Paper.ink.opacity(0.065), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .task(id: model.state == .expanded) { if model.state == .expanded { await day.refresh() } }
        .onChange(of: typing || editing != nil) { _, now in model.editing = now }
        .onChange(of: day.picked) { (editing, asked) = (nil, nil) }
        .onDisappear {
            if typing || editing != nil { model.editing = false }
            day.pick(.now)
        }
    }

    /// The days ahead come up out of this panel, from the day picked.
    private func openWeek() {
        HomeWeek.shared.open(on: day.picked)
        model.tool = .week
    }

    @ViewBuilder private func row(_ entry: AgendaEntry) -> some View {
        if asked == entry.id {
            AskDelete(question: "Delete?") { asked = nil; attempt { try await AgendaStore.delete(entry) } } no: { asked = nil }
                .frame(height: 24)
        } else {
            let lit = hovered == entry.id && entry.editable
            HStack(spacing: 8) {
                if entry.kind == .reminder, entry.editable {
                    Button { attempt { try await AgendaStore.finish(entry) } } label: {
                        Image(systemName: "circle").font(.system(size: 13)).frame(width: 15, height: 24).contentShape(Rectangle())
                    }
                    .help("Done")
                    .accessibilityLabel("Mark \(entry.title) done")
                } else {
                    Image(systemName: entry.holiday ? "flag.fill" : entry.kind == .event ? "calendar" : "circle").font(.system(size: 13)).frame(width: 15)
                        .foregroundStyle(entry.holiday ? HomeCalendar.dayOff : NotchPalette.secondary)
                        .accessibilityLabel(entry.holiday ? "Public holiday" : entry.kind == .event ? "Event" : "Reminder")
                }
                Button { edit(entry) } label: {
                    HStack(spacing: 8) {
                        Text(entry.title).font(.system(size: 14, weight: entry.holiday ? .semibold : .regular)).foregroundStyle(NotchPalette.text).lineLimit(1)
                        Spacer(minLength: 8)
                        if entry.timed, !lit { Text(entry.date, format: .dateTime.hour().minute()).font(.system(size: 13)) }
                    }
                    .frame(height: 24).contentShape(Rectangle())
                }
                .allowsHitTesting(entry.editable)  // not `disabled`: that greys the name
                .accessibilityRemoveTraits(entry.editable ? [] : .isButton)
                .accessibilityHint(entry.editable ? "Changes it" : "")
                if lit {
                    RowMark(symbol: "pencil", label: "Change this", height: 24) { edit(entry) }
                    RowMark(symbol: "xmark", label: "Delete this", height: 24) { asked = entry.id }
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(NotchPalette.secondary)
            .onHover { hovered = $0 ? entry.id : hovered == entry.id ? nil : hovered }
            .accessibilityAction(named: "Delete") { if entry.editable { asked = entry.id } }
        }
    }

    private func edit(_ entry: AgendaEntry) {
        guard entry.editable else { return }
        (problem, asked) = (nil, nil)
        editing = entry
    }

    private func change(_ new: AgendaEntry) {
        guard let old = editing else { return }
        guard new != old else { editing = nil; return }
        attempt { try await AgendaStore.save(old, as: new) } then: { editing = nil }  // it stays open if that didn't work
    }

    private func attempt(_ work: @escaping @Sendable () async throws -> Void, then done: @escaping () -> Void = {}) {
        problem = nil
        Task {
            do { try await work(); done() } catch { problem = error.localizedDescription }
            await day.refresh()
        }
    }

    /// For the day picked, or for the day and time said in it ("pay rent on friday at 10").
    private var field: some View {
        let prompt = addsEvent ? "Add an event" : "Add a reminder"
        return HStack(spacing: 8) {
            Button { addsEvent.toggle() } label: {
                Image(systemName: addsEvent ? "calendar" : "circle").font(.system(size: 13, weight: .semibold)).foregroundStyle(NotchPalette.secondary)
                    .frame(width: 26, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(addsEvent ? "Adding events. Click to add reminders" : "Adding reminders. Click to add events")
            .accessibilityLabel(addsEvent ? "Add reminders instead" : "Add events instead")
            TextField("", text: $draft, prompt: Text(said ?? prompt).foregroundStyle(NotchPalette.tertiary))
                .textFieldStyle(.plain).font(.system(size: 14))
                .focused($typing)
                .onSubmit(add)
                .accessibilityLabel(prompt)
            Button(action: add) {
                Image(systemName: "plus").font(.system(size: 13, weight: .bold)).foregroundStyle(draft.isEmpty ? Paper.ink : NotchPalette.well)
                    .frame(width: 24, height: 24).background(draft.isEmpty ? Paper.ink.opacity(0.14) : Paper.pen, in: Circle()).contentShape(Circle())
            }
            .buttonStyle(PlayerPressStyle())
            .accessibilityLabel("Add")
        }
        .padding(.trailing, 4).padding(.leading, 4)
        .frame(height: 34)
        .background(Paper.field, in: Capsule())
    }

    private func add() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { typing = true; return }
        draft = ""
        problem = nil
        Task {
            do {
                if addsEvent {
                    let (title, due) = ReminderStore.parts(text, on: day.picked)
                    let timed = due?.hour != nil
                    try await AgendaStore.addEvent(title, on: due.flatMap { Calendar.current.date(from: $0) } ?? day.picked, timed: timed)
                    said = timed ? "Added" : "Added. Click it to set a time"
                } else {
                    said = "Added for \(try await ReminderStore.add(text, on: day.picked).due)"
                }
                await day.refresh()
            } catch {
                if draft.isEmpty { draft = text }  // not lost
                problem = error.localizedDescription
            }
            try? await Task.sleep(for: .seconds(3))
            said = nil
        }
    }
}

/// An event or reminder being changed: its name, day and time.
struct AgendaEditor: View {
    @State var entry: AgendaEntry
    let onSave: (AgendaEntry) -> Void
    let onCancel: () -> Void
    @FocusState private var naming: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name", text: $entry.title)
                .textFieldStyle(.plain).font(.system(size: 14, weight: .semibold))
                .focused($naming)
                .onSubmit(save)
                .padding(.horizontal, 12).frame(height: 34)
                .background(Paper.field, in: Capsule())
            HStack(spacing: 8) {
                DatePicker("When", selection: $entry.date, displayedComponents: entry.timed ? [.date, .hourAndMinute] : .date)
                    .labelsHidden().datePickerStyle(.field).environment(\.colorScheme, .light).fixedSize()
                Spacer(minLength: 0)
                Button(entry.timed ? "No time" : "Add time") {
                    entry.timed.toggle()
                    let calendar = Calendar.current
                    // The next full hour, on its day.
                    entry.date = entry.timed ? calendar.date(bySettingHour: min(calendar.component(.hour, from: .now) + 1, 23), minute: 0, second: 0, of: entry.date) ?? entry.date
                        : calendar.startOfDay(for: entry.date)
                }
                .buttonStyle(PaperButtonStyle(compact: true))
            }
            HStack(spacing: 8) {
                Button("Save", action: save).buttonStyle(PaperButtonStyle(selected: true))
                    .disabled(entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", action: onCancel).buttonStyle(PaperButtonStyle())
            }
        }
        .onExitCommand(perform: onCancel)
        .onAppear {
            LookupField.takeNotchKeyboard()
            Task {
                try? await Task.sleep(for: .milliseconds(60))
                naming = true
            }
        }
    }

    private func save() {
        entry.title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !entry.title.isEmpty { onSave(entry) }
    }
}

/// A small ✕ or pencil at the end of a row.
struct RowMark: View {
    let symbol: String
    let label: String
    var height: CGFloat = 40
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).frame(width: 23, height: height).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// "Delete? Yes No", in the row itself.
struct AskDelete: View {
    let question: String
    let yes: () -> Void
    let no: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(question).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button(action: yes) { Text("Yes").font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: 0xB3261E)).padding(4).contentShape(Rectangle()) }
            Button(action: no) { Text("No").font(.system(size: 13, weight: .semibold)).padding(4).contentShape(Rectangle()) }
        }
        .buttonStyle(.plain)
        .padding(.leading, 8).padding(.trailing, 4)
    }
}

/// Home's clock over a month: click a day to see what's on it, ‹ › for other months, the month's name for today.
struct HomeCalendar: View {
    @State private var day = HomeDay.shared
    /// Your country's holidays, red as on a paper calendar.
    static let dayOff = Color(hex: 0x8E1812)

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let now = timeline.date, calendar = Calendar.current
            VStack(spacing: 4) {
                HStack(spacing: 2) {
                    Text(now, format: .dateTime.hour().minute()).font(.system(size: 30, weight: .bold)).monospacedDigit().lineLimit(1).fixedSize()
                    Spacer()
                    arrow("chevron.left", "Previous month", -1)
                    Button { day.pick(now) } label: {
                        Text(day.month, format: calendar.isDate(day.month, equalTo: now, toGranularity: .year) ? .dateTime.month(.wide) : .dateTime.month(.abbreviated).year())
                            .font(.system(size: 14, weight: .bold)).lineLimit(1).frame(width: 82, height: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(PlayerPressStyle())
                    .help("Back to today")
                    .accessibilityHint("Goes back to today")
                    arrow("chevron.right", "Next month", 1)
                }
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(Array(MonthGrid.letters(calendar: calendar).enumerated()), id: \.offset) { _, letter in
                            Text(letter).font(.system(size: 13, weight: .semibold)).foregroundStyle(NotchPalette.tertiary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .accessibilityHidden(true)
                    ForEach(Array(MonthGrid.weeks(of: day.month, calendar: calendar).enumerated()), id: \.offset) { _, week in
                        GridRow {
                            ForEach(Array(week.enumerated()), id: \.offset) { _, number in
                                if let number, let date = calendar.date(bySetting: .day, value: number, of: calendar.dateInterval(of: .month, for: day.month)?.start ?? now) {
                                    HomeDayButton(number: number, date: date, today: calendar.isDate(date, inSameDayAs: now),
                                                  picked: calendar.isDate(date, inSameDayAs: day.picked), busy: day.busy.contains(number), off: day.daysOff.contains(number)) { day.pick(date) }
                                } else {
                                    Color.clear.accessibilityHidden(true)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.leading, 12)
        }
    }

    private func arrow(_ symbol: String, _ label: String, _ months: Int) -> some View {
        Button { day.turn(months) } label: {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold)).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A day: filled when it's today, ringed when it's the one picked, a dot when something's on.
private struct HomeDayButton: View {
    let number: Int
    let date: Date
    let today: Bool
    let picked: Bool
    let busy: Bool
    let off: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text("\(number)").font(.system(size: 14, weight: today || picked || off ? .bold : .medium)).monospacedDigit()
                .foregroundStyle(today ? NotchPalette.well : off ? HomeCalendar.dayOff : NotchPalette.text)
                .frame(width: 28, height: 28)
                .background(today ? Paper.pen : Color.white.opacity(hovering ? 0.6 : 0), in: Circle())
                .overlay { if picked, !today { Circle().strokeBorder(Paper.pen, lineWidth: 1.5) } }
                .overlay(alignment: .bottom) { if busy { Circle().fill(today ? NotchPalette.well : Paper.pen).frame(width: 4, height: 4).offset(y: -2) } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .onHover { hovering = $0 }
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide)) + (today ? ", today" : "") + (off ? ", public holiday" : "") + (busy ? ", has events" : ""))
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// A small filled button with words, on a notch card.
struct NotchTextButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(title, action: action).buttonStyle(PaperButtonStyle())
    }
}
