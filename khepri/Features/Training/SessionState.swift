import NorthAPI
import NorthKit
import SwiftUI

typealias SessionReceipt = Components.Schemas.SessionReceipt

/// Where a session of the week stands. The server decides, so the phone, the
/// web and the coach always agree; a value this build does not know reads as
/// planned.
enum SessionState: String {
    case planned, active, completed, missed, skipped, moved

    init(_ raw: String?) { self = raw.flatMap(Self.init(rawValue:)) ?? .planned }

    var title: String {
        switch self {
        case .planned: String(localized: "Planned")
        case .active: String(localized: "In progress", comment: "A training session under way")
        case .completed: String(localized: "Completed", comment: "A training session that was done")
        case .missed: String(localized: "Missed", comment: "A training session whose day passed")
        case .skipped: String(localized: "Skipped", comment: "A training session let go on purpose")
        case .moved: String(localized: "Moved", comment: "A training session put on another day")
        }
    }

    var tint: Color {
        switch self {
        case .completed: NorthColor.success
        case .missed: NorthColor.warning
        case .active: NorthColor.signal
        case .planned, .skipped, .moved: NorthColor.mutedForeground
        }
    }

    /// The session has left its day, so the day can take another.
    var leftItsDay: Bool { self == .skipped || self == .moved }
}

extension WeekSession {
    var sessionState: SessionState {
        // A server from before states says only whether it is done.
        state == nil && completed ? .completed : SessionState(state)
    }

    /// The name to show; edits still go by `focus`.
    var displayName: String { label ?? focus }

    /// One line on what it is, or what it came to.
    var summary: String {
        switch sessionState {
        case .completed:
            return receipt?.summary ?? ""
        case .moved:
            return movedTo.map { String(localized: "To \(WeekdayName.display($0))", comment: "Where a training session was moved, e.g. To Saturday") } ?? ""
        default:
            return [
                String(localized: "\(exerciseCount) exercises"),
                startTime.map { ClockTime.date(from: $0).formatted(date: .omitted, time: .shortened) },
            ].compactMap(\.self).joined(separator: " · ")
        }
    }
}

extension TrainingDay {
    var displayName: String { label ?? focus }
}

extension SessionReceipt {
    /// "58 min · 14 of 16 sets". A workout timed without logging sets has only
    /// its time.
    var summary: String {
        var parts: [String] = []
        if minutes > 0 { parts.append(String(localized: "\(minutes) min")) }
        if setsDone > 0 { parts.append(String(localized: "\(setsDone) of \(setsPlanned) sets")) }
        return parts.joined(separator: " · ")
    }
}
