import NorthAPI
import SwiftUI

/// Records a plan day that was trained without the app: how long it took, and
/// the server counts the day done.
struct MarkDoneSheet: View {
    let session: WeekSession
    var service: ActivityServicing = ActivityService()
    let onDone: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 60
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("\(minutes) min", value: $minutes, in: 5...300, step: 5)
                } header: {
                    Text("How long did it take?")
                } footer: {
                    Text("Counts the day as done, without sets or weights. The time is used to estimate calories.")
                }
                if let error { ErrorRow(error) }
            }
            .navigationTitle("Mark as Done")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .interactiveDismissDisabled(saving)
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            guard let request = session.doneRequest(minutes: minutes, now: .now, timeZone: AppTimeZone.current) else {
                throw APIError.invalidResponse
            }
            _ = try await service.log(request)
            await onDone()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension WeekSession {
    /// Whether the day has come and is still open: only then can it be marked
    /// done.
    func canMarkDone(now: Date, timeZone: TimeZone) -> Bool {
        guard !completed, let start = startOfDay(in: timeZone) else { return false }
        return start <= now
    }

    /// The day as a finished strength session, which is what completes it: the
    /// server counts one for the weekday it started on. A past day starts at
    /// its planned time, or noon; today's has just ended.
    func doneRequest(minutes: Int, now: Date, timeZone: TimeZone) -> Components.Schemas.LogActivityRequest? {
        guard canMarkDone(now: now, timeZone: timeZone), let day = startOfDay(in: timeZone) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        var minutes = minutes
        let startedAt: Date
        if calendar.isDate(day, inSameDayAs: now) {
            // Just after midnight a full session would have begun yesterday.
            startedAt = max(day, now.addingTimeInterval(-Double(minutes) * 60))
            minutes = max(1, min(minutes, Int(now.timeIntervalSince(startedAt) / 60)))
        } else {
            let clock = startTime.flatMap(WorkoutReminders.clock) ?? (12, 0)
            guard let planned = calendar.date(
                bySettingHour: clock.0, minute: clock.1, second: 0, of: day
            ) else { return nil }
            startedAt = planned
        }
        return .init(activityCode: WorkoutSession.activityCode, startedAt: startedAt, durationMinutes: minutes)
    }

    private func startOfDay(in timeZone: TimeZone) -> Date? {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
