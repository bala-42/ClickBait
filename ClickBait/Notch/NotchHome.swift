import ClickBaitCore
import EventKit
import SwiftUI

/// Today's events and reminders for Home, read on this Mac when the notch opens, only if allowed.
@MainActor @Observable
final class HomeDay {
    static let shared = HomeDay()
    private(set) var events: [MorningCards.Item] = []
    private(set) var reminders: [MorningCards.Item] = []
    private(set) var allowed = HomeDay.isAllowed

    private static var isAllowed: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess || EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }

    func refresh() async {
        allowed = Self.isAllowed
        guard allowed else { return }
        (reminders, events) = await MorningBrief.todayItems()
    }

    /// Asks once; macOS doesn't ask again after a no, so then it opens System Settings.
    func allow() async {
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined || EKEventStore.authorizationStatus(for: .reminder) == .notDetermined {
            await MorningBrief.askAccess()
        } else if let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(page)
        }
        await refresh()
    }
}

/// Home's list: what's on today, then what's due.
struct HomeAgenda: View {
    let model: NotchController.Model
    @State private var day = HomeDay.shared
    private static let most = 3

    var body: some View {
        let rows = day.events.map { ("calendar", $0) } + day.reminders.map { ("circle", $0) }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Today").font(.system(size: 12, weight: .semibold))
                Spacer()
                if rows.count > Self.most {
                    Text("+\(rows.count - Self.most) more").font(.system(size: 11)).foregroundStyle(NotchPalette.secondary)
                }
            }
            if !day.allowed {
                Text("See today's events and reminders here. They stay on this Mac.")
                    .font(.system(size: 11)).foregroundStyle(NotchPalette.secondary)
                NotchTextButton("Allow access") { Task { await day.allow() } }
            } else if rows.isEmpty {
                Text("Nothing left today").font(.system(size: 11)).foregroundStyle(NotchPalette.secondary)
            } else {
                ForEach(Array(rows.prefix(Self.most).enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 8) {
                        Image(systemName: row.0).font(.system(size: 10)).foregroundStyle(NotchPalette.secondary).frame(width: 12)
                            .accessibilityLabel(row.0 == "calendar" ? "Event" : "Reminder")
                        Text(row.1.title).font(.system(size: 12)).lineLimit(1)
                        Spacer(minLength: 8)
                        if let time = row.1.time {
                            Text(time, format: .dateTime.hour().minute()).font(.system(size: 11)).foregroundStyle(NotchPalette.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: model.state == .expanded) { if model.state == .expanded { await day.refresh() } }
    }
}

/// Home's clock over this month, today ringed.
struct HomeCalendar: View {
    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let now = timeline.date, calendar = Calendar.current
            let today = calendar.component(.day, from: now)
            VStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(now, format: .dateTime.hour().minute()).font(.system(size: 26, weight: .semibold)).monospacedDigit()
                    Spacer()
                    Text(now, format: .dateTime.weekday(.abbreviated).day().month(.wide))
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(NotchPalette.secondary)
                }
                .accessibilityElement(children: .combine)
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(Array(MonthGrid.letters(calendar: calendar).enumerated()), id: \.offset) { _, letter in
                            cell(letter, NotchPalette.tertiary)
                        }
                    }
                    ForEach(Array(MonthGrid.weeks(of: now, calendar: calendar).enumerated()), id: \.offset) { _, week in
                        GridRow {
                            ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                                cell(day.map(String.init) ?? "", day == today ? NotchPalette.ink : NotchPalette.text)
                                    .background { if day == today { Circle().fill(NotchPalette.text).frame(width: 20, height: 20) } }
                            }
                        }
                    }
                }
                .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
    }

    private func cell(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(color)
            .frame(maxWidth: .infinity).frame(height: 21)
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
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(NotchPalette.text)
                .padding(.horizontal, 12)
                .frame(height: 24)
                .background(Color.white.opacity(0.12), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
