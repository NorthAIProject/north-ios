import NorthAPI
import NorthKit
import SwiftUI

/// The goal the day serves. The rest are in Progress.
struct TodayGoalRow: View {
    let goal: Components.Schemas.DaySnapshotGoal
    @Environment(AppRouter.self) private var router

    var body: some View {
        Button { router.open(.goal(goal.id)) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Goal").northEyebrow()
                    Spacer(minLength: 8)
                    if let date = goal.targetDate.flatMap(CalendarDay.date(from:)) {
                        Text("by \(date.formatted(.dateTime.day().month(.abbreviated).year()))", comment: "A goal's target date")
                            .font(.north(.caption))
                            .foregroundStyle(NorthColor.mutedForeground)
                    }
                }
                Text(verbatim: goal.title)
                    .font(.north(.body).weight(.medium))
                    .multilineTextAlignment(.leading)
                if let progress = goal.progress {
                    ProgressView(value: Double(min(max(progress, 0), 100)), total: 100)
                        .accessibilityLabel("Progress")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .northSurfaceCard(padding: 16)
        }
        .buttonStyle(.plain)
    }
}

/// The day's habits, ticked where they stand.
struct TodayHabits: View {
    let habits: [Components.Schemas.DaySnapshotHabit]
    let canChange: Bool
    let onSet: (_ id: String, _ done: Bool) async -> Void
    /// Habits with a tap still on its way to the server.
    @State private var saving: [String: Bool] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            NorthCardHeader(
                String(localized: "Habits"),
                detail: String(localized: "\(habits.count { isDone($0) }) of \(habits.count)", comment: "Habits done today out of those due")
            )
            ForEach(habits, id: \.id) { habit in
                Button {
                    let done = !isDone(habit)
                    saving[habit.id] = done
                    Task {
                        await onSet(habit.id, done)
                        saving[habit.id] = nil
                    }
                } label: {
                    Label {
                        Text(verbatim: habit.name).foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: isDone(habit) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isDone(habit) ? NorthColor.success : NorthColor.mutedForeground)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!canChange || saving[habit.id] != nil)
                .accessibilityValue(isDone(habit) ? Text("Done") : Text("Not done"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .northSurfaceCard(padding: 16)
        .sensoryFeedback(.selection, trigger: saving.count) { old, new in new > old }
    }

    private func isDone(_ habit: Components.Schemas.DaySnapshotHabit) -> Bool { saving[habit.id] ?? habit.done }
}

/// Streak and training week in one line.
struct TodayConsistency: View {
    let consistency: Components.Schemas.DaySnapshotConsistency

    var body: some View {
        if consistency.checkInStreak > 0 || consistency.sessionsPlanned > 0 {
            Label {
                Text(verbatim: parts.joined(separator: " · "))
            } icon: {
                Image(systemName: "calendar")
            }
            .font(.north(.subheadline))
            .foregroundStyle(NorthColor.mutedForeground)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("today-consistency")
        }
    }

    private var parts: [String] {
        var out: [String] = []
        if consistency.checkInStreak > 0 { out.append(String(localized: "Check-in streak: \(consistency.checkInStreak)")) }
        if consistency.sessionsPlanned > 0 {
            out.append(String(localized: "\(consistency.sessionsDone) of \(consistency.sessionsPlanned) workouts this week"))
        }
        return out
    }
}

/// Today's recovery with the readings behind it, or why there is no number.
struct RecoverySheet: View {
    let recovery: InsightsRecovery?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let recovery {
                    ScrollView { RecoveryCard(recovery: recovery).padding(16) }
                } else {
                    ContentUnavailableView(
                        "No recovery yet", systemImage: "heart.text.square",
                        description: Text("It is worked out from heart rate and sleep readings that reach Apple Health, such as an Apple Watch's.")
                    )
                }
            }
            .navigationTitle("Recovery")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Today's weight and nothing else, for someone whose measurements are known;
/// the whole form the first time.
struct WeightSheet: View {
    var service: CalculatorServicing = CalculatorService()
    var settings: SettingsServicing = SettingsService()
    let onSaved: () -> Void

    @State private var known: Components.Schemas.BiometricsRequest?
    @State private var loaded = false
    @State private var imperial = false
    @State private var weight: Double?
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if !loaded {
                    ProgressView()
                } else if known == nil {
                    BodyAndGoalScreen().onDisappear(perform: onSaved)
                } else {
                    form
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents(known == nil ? [.large] : [.medium])
        .task { await load() }
    }

    private var form: some View {
        Form {
            if let error { ErrorRow(error) }
            LabeledContent {
                TextField("Weight", value: $weight, format: .number.precision(.fractionLength(0...1)))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focused)
                    .accessibilityIdentifier("weight-field")
            } label: {
                imperial ? Text("Weight (lb)") : Text("Weight (kg)")
            }
        }
        .navigationTitle("Weight")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }.disabled(saving || (weight ?? 0) <= 0)
            }
        }
        .onAppear { focused = true }
    }

    private func load() async {
        defer { loaded = true }
        imperial = (try? await settings.preferences().unitsSystem) == .imperial
        do {
            guard let bio = try await service.calculator().biometrics else { return }
            known = .init(weightKg: bio.weightKg, heightCm: bio.heightCm, dateOfBirth: bio.dateOfBirth, sex: bio.sex)
            weight = imperial ? (bio.weightKg * Self.poundsPerKilo).rounded() : bio.weightKg
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() async {
        guard var request = known, let weight else { return }
        saving = true
        defer { saving = false }
        request.weightKg = imperial ? weight / Self.poundsPerKilo : weight
        do {
            _ = try await service.record(request)
            onSaved()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private static let poundsPerKilo = 2.20462
}
