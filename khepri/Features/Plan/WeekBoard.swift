import Foundation
import NorthAPI

/// A training week laid out Monday to Sunday: what each day holds, which days
/// are free, and what was missed.
struct WeekBoard {
    struct Day: Identifiable {
        let weekday: String
        /// The day as the server writes it, YYYY-MM-DD, which also sorts.
        let date: String
        let sessions: [WeekSession]
        /// Anything else finished that day: a run, a class.
        let activities: [ActivitySession]
        let isToday: Bool
        let isPast: Bool
        var id: String { date }

        /// Free to take a session: today or later, with none of its own.
        var isOpen: Bool { !isPast && sessions.allSatisfy(\.sessionState.leftItsDay) }
    }

    let days: [Day]

    init(week: TrainingWeek, activities: [ActivitySession] = [], today: Date = .now, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let todayKey = Self.key(today, calendar)
        let sessions = Dictionary(grouping: week.sessions ?? week.days, by: \.date)
        let done = Dictionary(grouping: activities.filter { $0.status == .completed }) { Self.key($0.startedAt, calendar) }
        let monday = Self.date(week.weekStart, calendar)
        days = WeekEditorSheet.allWeekdays.enumerated().compactMap { offset, weekday in
            guard let monday, let day = calendar.date(byAdding: .day, value: offset, to: monday) else { return nil }
            let key = Self.key(day, calendar)
            return Day(
                weekday: weekday, date: key, sessions: sessions[key] ?? [], activities: done[key] ?? [],
                isToday: key == todayKey, isPast: key < todayKey
            )
        }
    }

    var missed: [WeekSession] { days.flatMap(\.sessions).filter { $0.sessionState == .missed } }
    var openDays: [Day] { days.filter(\.isOpen) }

    private static func key(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func date(_ key: String, _ calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
