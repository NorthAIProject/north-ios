import Charts
import NorthAPI
import NorthKit
import SwiftUI

/// Lifting for the window the Progress tab shows: volume, records, each
/// exercise's best and estimated max, and sets per muscle. Loads on its own
/// so the rest of Training shows even when this fails.
struct LiftingSections: View {
    let range: String
    var service: LiftServicing = LiftService()

    @State private var stats: LiftStats?
    @State private var failed = false
    @State private var imperial = false

    var body: some View {
        Group {
            if let stats {
                if stats.sets == 0 {
                    Section("Lifting") {
                        Text("No sets logged in this window. Enter the weight of each set during a workout and it shows up here.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    content(stats)
                }
            } else if failed {
                Section("Lifting") {
                    Text("Lifting stats did not load.").foregroundStyle(.secondary)
                }
            } else {
                Section("Lifting") { ProgressView() }
            }
        }
        .task(id: range) {
            imperial = (try? await SettingsService().preferences().unitsSystem) == .imperial
            do {
                stats = try await service.stats(range: range)
                failed = false
            } catch {
                failed = stats == nil
            }
        }
    }

    private func weight(_ kg: Double) -> String { LiftMath.weight(kg, imperial: imperial) }

    @ViewBuilder
    private func content(_ stats: LiftStats) -> some View {
        Section("Lifting") {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    stat("Volume", weight(stats.volumeKg))
                    stat("Sets", "\(stats.sets)")
                }
                GridRow {
                    stat("Workouts", "\(stats.workouts)")
                    stat("Reps", "\(stats.reps)")
                }
            }
            .padding(.vertical, 4)
            if stats.priorVolumeKg > 0 {
                let pct = (stats.volumeKg - stats.priorVolumeKg) / stats.priorVolumeKg * 100
                let change = abs(pct).formatted(.number.precision(.fractionLength(0)))
                (pct >= 0
                    ? Text("Up \(change)% in volume on the window before")
                    : Text("Down \(change)% in volume on the window before"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            NavigationLink {
                TrainingStatsScreen()
            } label: {
                Label("Training Stats", systemImage: "chart.bar.xaxis")
            }
            .accessibilityIdentifier("lifting-training-stats")
        }

        if !stats.records.isEmpty {
            Section("Records") {
                ForEach(Array(stats.records.enumerated()), id: \.offset) { _, record in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.exerciseName)
                            Text("\(weight(record.weightKg)) × \(record.reps) · \(record.date)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("+\(weight(record.e1rmKg - record.previousE1rmKg))")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(NorthColor.signal)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }

        if stats.weekly.count > 1 {
            Section("Weekly Volume") {
                Chart(stats.weekly, id: \.date) { week in
                    BarMark(x: .value("Week", String(week.date.suffix(5))),
                            y: .value("Volume", LiftMath.display(week.value, imperial: imperial)))
                        .foregroundStyle(NorthColor.signal)
                }
                .frame(height: 160)
                .padding(.vertical, 8)
            }
        }

        Section("Exercises") {
            ForEach(stats.exercises, id: \.key) { exercise in
                NavigationLink {
                    LiftExerciseDetail(exercise: exercise, imperial: imperial)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exercise.name)
                            Text("\(exercise.sets) sets · best \(weight(exercise.bestWeightKg))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            EstimatedMaxText(kg: exercise.bestE1rmKg, imperial: imperial)
                                .font(.subheadline.monospacedDigit())
                            Text("est. 1RM").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }

        if !stats.muscles.isEmpty {
            let most = stats.muscles.map(\.sets).max() ?? 1
            Section("Sets per Muscle") {
                ForEach(stats.muscles, id: \.muscle) { muscle in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(muscle.muscle.replacingOccurrences(of: "_", with: " ").capitalized)
                            Spacer()
                            Text("\(muscle.sets)").monospacedDigit().foregroundStyle(.secondary)
                        }
                        GeometryReader { proxy in
                            Capsule().fill(NorthColor.signal)
                                .frame(width: proxy.size.width * CGFloat(muscle.sets) / CGFloat(most))
                        }
                        .frame(height: 5)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func stat(_ label: LocalizedStringResource, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: label).uppercased()).northEyebrow()
            Text(value).northDisplayNumber(.title2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// An estimated max from the server, or a dash: it sends 0 when no set gives
/// an estimate, and "0 kg" would read as a measurement.
struct EstimatedMaxText: View {
    let kg: Double
    let imperial: Bool

    var body: some View {
        if kg > 0 {
            Text(LiftMath.weight(kg, imperial: imperial))
        } else {
            Text(verbatim: "–").accessibilityLabel("No estimate")
        }
    }
}

/// How an estimated max is worked out, under every chart of one.
struct EstimatedMaxNote: View {
    var body: some View {
        Text("The best set of each day, estimated from its weight and reps. Reps you had left count, up to 4. Sets of more than 12 reps give no estimate.")
    }
}

/// One exercise over the window: its estimated max day by day.
struct LiftExerciseDetail: View {
    let exercise: Components.Schemas.LiftExerciseStats
    let imperial: Bool

    private func weight(_ kg: Double) -> String { LiftMath.weight(kg, imperial: imperial) }

    var body: some View {
        List {
            Section {
                LabeledContent("Estimated 1RM") {
                    EstimatedMaxText(kg: exercise.bestE1rmKg, imperial: imperial)
                }
                LabeledContent("Heaviest set", value: weight(exercise.bestWeightKg))
                LabeledContent("Sets", value: "\(exercise.sets)")
                LabeledContent("Reps", value: "\(exercise.reps)")
                LabeledContent("Volume", value: weight(exercise.volumeKg))
                LabeledContent("Last trained", value: exercise.lastOn)
            } footer: {
                if exercise.bestE1rmKg <= 0 { EstimatedMaxNote() }
            }
            if exercise.trend.count > 1 {
                Section {
                    Chart(exercise.trend, id: \.date) { point in
                        LineMark(x: .value("Day", String(point.date.suffix(5))),
                                 y: .value("Est. 1RM", LiftMath.display(point.value, imperial: imperial)))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(NorthColor.signal)
                        PointMark(x: .value("Day", String(point.date.suffix(5))),
                                  y: .value("Est. 1RM", LiftMath.display(point.value, imperial: imperial)))
                            .foregroundStyle(NorthColor.signal)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 200)
                    .padding(.vertical, 8)
                } header: {
                    Text("Estimated 1RM")
                } footer: {
                    EstimatedMaxNote()
                }
            }
        }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
