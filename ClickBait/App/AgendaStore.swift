import ClickBaitCore
import EventKit

/// An event or a reminder on Home's list, with what's needed to change it.
struct AgendaEntry: Identifiable, Equatable, Sendable {
    enum Kind: Sendable { case event, reminder }
    let kind: Kind
    /// EventKit's own; a repeating event's days share one.
    let key: String
    var title: String
    /// When it starts or is due; without `timed`, only the day counts.
    var date: Date
    var timed: Bool
    /// False on calendars that can't be changed (holidays, someone else's).
    var editable = true
    /// A public holiday, here.
    var holiday = false
    /// A reminder with no day; `date` counts for nothing.
    var someday = false
    /// Others are invited: they may be told when it moves.
    var others = false

    var id: String { "\(key) \(date.timeIntervalSinceReferenceDate)" }
    var item: MorningCards.Item { .init(title: title, time: timed ? date : nil) }

    /// Dragged from one day to another (nil: no day) on Home's week, at the same time of day. An event
    /// goes on or back by as many days, so one over several days can be taken by any of them; nil if
    /// it can't go there.
    func moved(from: Date?, to: Date?, calendar: Calendar = .current) -> AgendaEntry? {
        guard editable, from != to else { return nil }
        var new = self
        guard let to else {
            guard kind == .reminder else { return nil }
            (new.someday, new.timed) = (true, false)
            return new
        }
        new.someday = false
        if kind == .event {
            guard let from, let days = calendar.dateComponents([.day], from: from, to: to).day,
                  let date = calendar.date(byAdding: .day, value: days, to: date) else { return nil }
            new.date = date
        } else {
            let time = calendar.dateComponents([.hour, .minute], from: date)
            new.date = timed ? calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: to) ?? to : to
        }
        return new
    }
}

/// The Mac's own holiday calendars: only the one of the country its time zone is in counts.
enum HolidayCalendars {
    enum Kind { case none, here, elsewhere }

    /// Asked for only when it's there: macOS says which are holiday calendars, but not in its public interface.
    static func kind(of calendar: EKCalendar, here: String?) -> Kind {
        guard !calendar.allowsContentModifications else { return .none }
        func ask(_ key: String) -> Any? { calendar.responds(to: NSSelectorFromString(key)) ? calendar.value(forKey: key) : nil }
        let address = (ask("subcalURL") as? URL)?.absoluteString ?? ask("subcalURL") as? String
        return kind(title: calendar.title, address: address, marked: ask("isHolidayCalendar") as? Bool ?? false, here: here)
    }

    static func kind(title: String, address: String?, marked: Bool, here: String?) -> Kind {
        guard marked || address?.contains("/holidays/") == true || title.localizedCaseInsensitiveContains("holidays in") else { return .none }
        return HolidayCalendar.country(title: title, address: address) == here ? .here : .elsewhere
    }

    /// The time zone's country; the region setting's for a zone that has none (GMT).
    static func here() -> String? {
        let table = (try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)) ?? ""
        return HolidayCalendar.country(of: TimeZone.current.identifier, table: table) ?? Locale.current.region?.identifier
    }

    /// Every calendar but other countries' holidays, and which of them are this one's.
    static func shown(in store: EKEventStore) -> (all: [EKCalendar], holidays: Set<String>) {
        let country = here(), kinds = store.calendars(for: .event).map { ($0, kind(of: $0, here: country)) }
        return (kinds.filter { $0.1 != .elsewhere }.map(\.0), Set(kinds.filter { $0.1 == .here }.map(\.0.calendarIdentifier)))
    }
}

/// Changes to the user's own events and reminders, only from a click on Home's list (user's ask,
/// 2026-12-25). Of a repeating event, only the day shown changes.
enum AgendaStore {
    enum Failure: LocalizedError {
        case gone, notAllowed, noCalendar, repeats

        var errorDescription: String? {
            switch self {
            case .gone: "That isn't there any more."
            case .notAllowed: "Deckhand isn't allowed to add events. Turn it on in System Settings → Privacy & Security → Calendars."
            case .repeats: "A repeating reminder needs a day."
            case .noCalendar: "There's no calendar to add to. Open Calendar once to set one up."
            }
        }
    }

    static func save(_ old: AgendaEntry, as new: AgendaEntry) async throws {
        let store = EKEventStore()
        switch old.kind {
        case .event:
            let event = try event(old, in: store)
            apply(new, to: event)
            try store.save(event, span: .thisEvent, commit: true)
        case .reminder:
            let reminder = try reminder(old, in: store)
            if new.someday, reminder.hasRecurrenceRules { throw Failure.repeats }
            apply(new, to: reminder, moved: new.date != old.date || new.timed != old.timed || new.someday != old.someday)
            try store.save(reminder, commit: true)
        }
    }

    static func delete(_ entry: AgendaEntry) async throws {
        let store = EKEventStore()
        switch entry.kind {
        case .event: try store.remove(try event(entry, in: store), span: .thisEvent, commit: true)
        case .reminder: try store.remove(try reminder(entry, in: store), commit: true)
        }
    }

    static func finish(_ entry: AgendaEntry) async throws {
        let store = EKEventStore(), reminder = try reminder(entry, in: store)
        reminder.isCompleted = true
        try store.save(reminder, commit: true)
    }

    /// All day, or an hour from the time said.
    static func addEvent(_ title: String, on day: Date, timed: Bool) async throws {
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw Failure.notAllowed }
        guard let calendar = store.defaultCalendarForNewEvents else { throw Failure.noCalendar }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = title
        (event.startDate, event.endDate, event.isAllDay) = (day, timed ? day.addingTimeInterval(3600) : day, !timed)
        try store.save(event, span: .thisEvent, commit: true)
    }

    // MARK: What changes

    /// It keeps its length; one that was all day gets an hour.
    static func apply(_ new: AgendaEntry, to event: EKEvent) {
        event.title = new.title
        let start: Date = event.startDate, length = event.endDate.timeIntervalSince(start), wasAllDay = event.isAllDay
        guard new.timed == wasAllDay || new.date != start else { return }  // only its name
        event.isAllDay = !new.timed
        event.startDate = new.date
        event.endDate = new.date.addingTimeInterval(new.timed && wasAllDay ? 3600 : new.timed == wasAllDay ? 0 : length)
    }

    /// With a time it alerts then, as one made in Reminders does.
    static func apply(_ new: AgendaEntry, to reminder: EKReminder, moved: Bool) {
        reminder.title = new.title
        guard moved else { return }
        let parts: Set<Calendar.Component> = new.timed ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
        reminder.dueDateComponents = new.someday ? nil : Calendar.current.dateComponents(parts, from: new.date)
        for alarm in reminder.alarms ?? [] where alarm.absoluteDate != nil { reminder.removeAlarm(alarm) }
        if new.timed { reminder.addAlarm(EKAlarm(absoluteDate: new.date)) }
    }

    // MARK: Finding it again

    private static func event(_ entry: AgendaEntry, in store: EKEventStore) throws -> EKEvent {
        // By its key alone, a repeating event is its first day.
        let span = store.predicateForEvents(withStart: entry.date.addingTimeInterval(-1), end: entry.date.addingTimeInterval(86400), calendars: nil)
        guard let found = store.events(matching: span).first(where: { $0.eventIdentifier == entry.key && $0.startDate == entry.date }) else { throw Failure.gone }
        return found
    }

    private static func reminder(_ entry: AgendaEntry, in store: EKEventStore) throws -> EKReminder {
        guard let found = store.calendarItem(withIdentifier: entry.key) as? EKReminder else { throw Failure.gone }
        return found
    }
}
