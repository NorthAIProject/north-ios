import Charts
import NorthAPI
import NorthKit
import SwiftUI

/// One lift looking back: its estimated max day by day with the records and
/// the plan's changes marked, and the heaviest set at each rep count. Horizon
/// has the same lift looking ahead.
struct TrainingStatsLiftScreen: View {
    let name: String
    /// False when Horizon's page of the same lift opened this one, so the two
    /// do not stack up on each other.
    let linksToHorizon: Bool

    @State private var store: TrainingStatsLiftStore
    @State private var showsRecords = false

    init(key: String, name: String, linksToHorizon: Bool = true,
         service: any TrainingStatsServicing = TrainingStatsService()) {
        self.name = name
        self.linksToHorizon = linksToHorizon
        _store = State(initialValue: TrainingStatsLiftStore(key: key, service: service))
    }

    var body: some View {
        List {
            Section {
                if store.strength.phase == .ready, let strength = store.strength.value {
                    if let lift = store.lift {
                        LiftHistory(lift: lift, revisions: strength.revisions, units: .init(strength.units), window: $store.window)
                    } else {
                        TrainingStatsMissing(read: String(localized: "Only your most trained lifts have a line here, and this one is not among them yet."))
                    }
                } else {
                    TrainingStatsPlaceholder(block: store.strength) { _ in TrainingStatsMissing(read: "") }
                        retry: { await store.load() }
                }
            } footer: {
                if store.strength.phase == .ready {
                    VStack(alignment: .leading, spacing: 8) {
                        EstimatedMaxNote()
                        TrainingStatsStatusNote()
                    }
                }
            }

            if store.strength.phase == .ready {
                Section {
                    DisclosureGroup("Rep Records", isExpanded: $showsRecords) {
                        RepRecords(store: store)
                    }
                    .frame(minHeight: 28)
                    .accessibilityIdentifier("rep-records")
                } footer: {
                    Text("The heaviest set you have done for each number of reps, over everything logged.")
                }
            }

            if linksToHorizon {
                Section {
                    NavigationLink {
                        HorizonLiftDetailScreen(key: store.key, name: name, linksToStats: false)
                    } label: {
                        Label("Where This Lift Is Heading", systemImage: "binoculars")
                    }
                }
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.window) { await store.load() }
        .refreshable { await store.load() }
        .onChange(of: showsRecords) { _, opened in
            if opened { Task { await store.openRecords() } }
        }
    }
}

private struct LiftHistory: View {
    let lift: TrainingStatsLift
    let revisions: [TrainingStatsRevision]
    let units: TrainingStatsUnits
    @Binding var window: TrainingStatsLiftStore.Window

    var body: some View {
        if lift.hasLine {
            VStack(alignment: .leading, spacing: 6) {
                TrainingStatsStatus(status: lift.status, text: lift.statusText)
                if let last = lift.points.last {
                    LabeledContent("est. 1RM") {
                        EstimatedMaxText(kg: last.e1rmKg, imperial: units.imperial).monospacedDigit()
                    }
                    .font(.subheadline)
                }
                Text(lift.read).font(.subheadline)
            }
        } else {
            TrainingStatsMissing(needs: lift.needs, read: lift.read)
        }
        // Stays without a line too: a longer window may hold enough points.
        Picker("Range", selection: $window) {
            Text("Month").tag(TrainingStatsLiftStore.Window.month)
            Text("3 Months").tag(TrainingStatsLiftStore.Window.quarter)
            Text("Year").tag(TrainingStatsLiftStore.Window.year)
        }
        .pickerStyle(.segmented)
        .listRowSeparator(.hidden, edges: .top)
        if lift.hasLine {
            if lift.points.count > 1 {
                VStack(alignment: .leading, spacing: 12) {
                    StrengthChart(lift: lift, revisions: revisions, units: units).frame(height: 220)
                    TrainingStatsKeys {
                        TrainingStatsKey(mark: .dot(NorthColor.signal), label: "Record day")
                        if !revisions.isEmpty { TrainingStatsKey(mark: .dashed, label: "Plan changed") }
                    }
                }
                .trainingStatsChartRow()
                TrainingStatsRevisions(revisions: revisions)
            } else {
                Text("Too few sessions in this window to draw a line. Pick a longer one.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The best estimated max of each training day, a dot on the days that hold a
/// record, and a dashed rule on the days the plan changed.
private struct StrengthChart: View {
    let lift: TrainingStatsLift
    let revisions: [TrainingStatsRevision]
    let units: TrainingStatsUnits

    private struct Day: Identifiable {
        let id: Int
        let date: Date
        let value: Double
        let record: Bool
    }

    var body: some View {
        let days = lift.points.enumerated().compactMap { index, point in
            TrainingStatsDay.date(point.date).map {
                Day(id: index, date: $0, value: units.plottedWeight(point.e1rmKg), record: point.pr)
            }
        }
        Chart {
            ForEach(Array(revisions.compactMap { TrainingStatsDay.date($0.date) }.enumerated()), id: \.offset) { _, date in
                RuleMark(x: .value("Day", date))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .foregroundStyle(Color.secondary)
            }
            ForEach(days) { day in
                LineMark(x: .value("Day", day.date), y: .value("Est. 1RM", day.value))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(NorthColor.signal)
            }
            ForEach(days.filter(\.record)) { day in
                PointMark(x: .value("Day", day.date), y: .value("Est. 1RM", day.value))
                    .symbolSize(60)
                    .foregroundStyle(NorthColor.signal)
            }
        }
        .chartYScale(domain: trainingStatsDomain(days.map(\.value)))
        .chartYAxisLabel(units.weightUnit)
        .trainingStatsDayAxis()
        .trainingStatsChart(.init(
            title: String(localized: "Estimated max by day"),
            summary: lift.read,
            unit: units.weightUnit,
            series: [
                line(String(localized: "Est. 1RM"), lift.points),
                line(String(localized: "Record day"), lift.points.filter(\.pr))
            ]
        ))
    }

    private func line(_ name: String, _ points: [Components.Schemas.TrainingStatsStrengthPoint]) -> TrainingStatsChartDescription.Series {
        .init(name: name, isLine: true, values: points.map { (TrainingStatsDay.long($0.date), units.weight($0.e1rmKg)) })
    }
}

private struct RepRecords: View {
    let store: TrainingStatsLiftStore

    var body: some View {
        if store.records.phase == .ready, let records = store.records.value {
            let units = TrainingStatsUnits(records.units)
            ForEach(records.rows, id: \.reps) { row in
                HStack(alignment: .firstTextBaseline) {
                    Text("\(row.reps) reps")
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(units.weightText(row.weightKg)).monospacedDigit()
                        Text(TrainingStatsDay.long(row.date)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
        } else {
            TrainingStatsPlaceholder(block: store.records) { _ in
                TrainingStatsMissing(read: String(localized: "No loaded set of 12 reps or fewer yet."))
            } retry: { await store.openRecords() }
        }
    }
}
