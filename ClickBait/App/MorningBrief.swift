import AppKit
import ClickBaitCore
import EventKit

/// The morning greeting (`MorningCards` in Core holds the rules): with Settings → General →
/// Morning suggestions on, once a day on the first launch or wake after 5 am, reads today's
/// reminders and events (only if allowed) and the remembered facts, has the local model write
/// two or three warm sentences — by name, only what matters — and hands them to `present`, which
/// types them out in the notch (user's ask, 2026-11-02; it was cards in the dock). Without the
/// model, a plain greeting from the same facts. Text only, local only.
@MainActor
final class MorningBrief {
    private let settings: AppSettings
    /// Shows the greeting (the notch); false when it couldn't now (try on the next wake).
    var present: (String) -> Bool = { _ in false }
    private var observer: NSObjectProtocol?
    private var running = false

    init(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkSoon() }
        }
        checkSoon()
    }

    /// A moment after launch or wake, so Ollama and the network settle first.
    private func checkSoon() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(20))
            await self?.check()
        }
    }

    /// `force`: now, whatever the day (a live test).
    func check(force: Bool = false) async {
        guard force || settings.morningCards, !running,
              force || MorningCards.isDue(now: Date(), lastShown: settings.morningCardsShown) else { return }
        running = true
        defer { running = false }
        let name = AppSettings.callsYou()
        let facts = MemoryStore.shared.memory.notes.suffix(10).reversed().map(\.text)
        let found = await Self.items()
        let (reminders, events) = (found.reminders.map(\.item), found.events.map(\.item))
        var text = MorningCards.plainGreeting(name: name, reminders: reminders, events: events, now: Date())
        if let brief = MorningCards.brief(reminders: reminders, events: events, facts: facts, now: Date(), name: name) {
            var ask = AskRequest(question: "Good morning", screenshotJPEG: Data(), screenshotWidth: 0, screenshotHeight: 0,
                                 context: ScreenContext(appName: nil), selectedText: nil)
            ask.morningBrief = brief
            // Ollama may be loading the model after a wake: allow it a while, then the plain one.
            let reply = await AskCoordinator.reply(from: settings.makeProvider(), to: ask, within: .seconds(30))
            if let written = reply.flatMap(MorningCards.greeting) { text = written }
        }
        if present(text) { settings.morningCardsShown = Date() }
        Log.app.notice("Morning greeting: \(text.count, privacy: .public) characters")
    }

    /// Asked when the setting is turned on. Either may be refused; the cards then use what's left.
    static func requestAccess() {
        Task { await askAccess() }
    }

    static func askAccess() async {
        let store = EKEventStore()
        _ = try? await store.requestFullAccessToReminders()
        _ = try? await store.requestFullAccessToEvents()
    }

    /// Incomplete reminders due on `day` (today: overdue ones too), and its events, if allowed.
    /// These EventKit callbacks may run off-main. Keep the whole EventKit read in nonisolated
    /// helpers so their completion closures do not inherit MorningBrief's MainActor isolation.
    nonisolated static func items(on day: Date = .now) async -> (reminders: [AgendaEntry], events: [AgendaEntry]) {
        let store = EKEventStore()
        let reminders = await reminders(on: day, in: store)
        let events = events(on: day, in: store)
        return (reminders, events)
    }

    nonisolated private static func reminders(on day: Date, in store: EKEventStore) async -> [AgendaEntry] {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess,
              let predicate = due(on: day, in: store) else { return [] }
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                continuation.resume(returning: (found ?? []).map { entry($0, else: day) }.filter { !$0.title.isEmpty })
            }
        }
    }

    /// macOS leaves out what's due at the search's very start and counts its very end, and a reminder with no
    /// time is due at midnight: tomorrow's showed under today, and one dragged there went back. So a second earlier.
    nonisolated static func due(on day: Date, in store: EKEventStore) -> NSPredicate? {
        guard let span = Calendar.current.dateInterval(of: .day, for: day) else { return nil }
        return store.predicateForIncompleteReminders(withDueDateStarting: Calendar.current.isDateInToday(day) ? nil : span.start.addingTimeInterval(-1),
                                                     ending: span.end.addingTimeInterval(-1), calendars: nil)
    }

    /// No hour: due that day, at no time.
    nonisolated private static func entry(_ reminder: EKReminder, else day: Date) -> AgendaEntry {
        AgendaEntry(kind: .reminder, key: reminder.calendarItemIdentifier, title: reminder.title ?? "",
                    date: reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) } ?? day,
                    timed: reminder.dueDateComponents?.hour != nil, editable: reminder.calendar?.allowsContentModifications ?? false,
                    someday: reminder.dueDateComponents == nil)
    }

    /// Incomplete reminders with no day, if allowed.
    nonisolated static func undated() async -> [AgendaEntry] {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return [] }
        let store = EKEventStore()
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                let undated = (found ?? []).filter { $0.dueDateComponents == nil }
                continuation.resume(returning: undated.map { entry($0, else: .distantPast) }.filter { !$0.title.isEmpty })
            }
        }
    }

    /// The days of `month` with an event, and its public holidays here, if allowed.
    nonisolated static func markedDays(in month: Date) async -> (busy: Set<Int>, off: Set<Int>) {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              let span = Calendar.current.dateInterval(of: .month, for: month) else { return ([], []) }
        let store = EKEventStore()
        let (shown, holidays) = HolidayCalendars.shown(in: store)
        guard !shown.isEmpty else { return ([], []) }  // none would mean every one
        return store.events(matching: store.predicateForEvents(withStart: span.start, end: span.end, calendars: shown)).reduce(into: ([], [])) { found, event in
            let days = MonthGrid.days(from: event.startDate, to: event.endDate, in: month, calendar: .current)
            if holidays.contains(event.calendar.calendarIdentifier) { found.off.formUnion(days) } else { found.busy.formUnion(days) }
        }
    }

    /// The day's events, in order, if allowed; all-day ones without a time.
    nonisolated private static func events(on day: Date, in store: EKEventStore) -> [AgendaEntry] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        guard let span = Calendar.current.dateInterval(of: .day, for: day) else { return [] }
        let (shown, holidays) = HolidayCalendars.shown(in: store)
        guard !shown.isEmpty else { return [] }  // none would mean every one
        return store.events(matching: store.predicateForEvents(withStart: span.start, end: span.end, calendars: shown))
            .sorted { $0.startDate < $1.startDate }
            .compactMap { event in
                guard let title = event.title, !title.isEmpty else { return nil }
                return AgendaEntry(kind: .event, key: event.eventIdentifier ?? "", title: title, date: event.startDate, timed: !event.isAllDay,
                                   editable: event.calendar?.allowsContentModifications ?? false,
                                   holiday: event.calendar.map { holidays.contains($0.calendarIdentifier) } ?? false,
                                   others: event.hasAttendees)
            }
    }
}
