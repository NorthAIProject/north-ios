import Charts
import NorthAPI
import NorthKit
import SwiftUI

/// Opens Training Stats from Progress.
struct TrainingStatsRoute: Hashable {}

/// Whether the plan was done and whether it worked: what changed this month,
/// the plan week by week, each lift's estimated max, and how the sets spread
/// over the body. Every part loads on its own.
struct TrainingStatsScreen: View {
    @State private var store: TrainingStatsStore

    init(service: any TrainingStatsServicing = TrainingStatsService()) {
        _store = State(initialValue: TrainingStatsStore(service: service))
    }

    var body: some View {
        Group {
            if store.isUnavailable {
                ContentUnavailableView(
                    "Training Stats Are on Their Way",
                    systemImage: "chart.bar.xaxis",
                    description: Text("They are not available yet. Everything else in Progress works as usual.")
                )
            } else {
                List {
                    ChangesSection(store: store)
                    PlanSection(store: store)
                    StrengthSection(store: store)
                    TrainingBalanceSections(store: store)
                }
            }
        }
        .navigationTitle("Training Stats")
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.load() }
        .refreshable { await store.load() }
    }
}

// MARK: What changed

private struct ChangesSection: View {
    let store: TrainingStatsStore

    var body: some View {
        Section {
            if store.changes.phase == .ready, let changes = store.changes.value {
                ForEach(Array(changes.items.enumerated()), id: \.offset) { _, item in
                    Label {
                        Text(item.text).font(.subheadline)
                    } icon: {
                        // A direction, not a verdict: up and down look alike.
                        Image(systemName: Self.symbol(item.direction))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                Text(changes.read).font(changes.items.isEmpty ? .subheadline : .caption).foregroundStyle(.secondary)
            } else {
                TrainingStatsPlaceholder(block: store.changes) {
                    TrainingStatsMissing(needs: $0.needs, read: $0.read)
                } retry: { await store.loadChanges() }
            }
        } header: {
            if let month = store.changes.value?.month {
                Text("What Changed · \(TrainingStatsDay.month(month))")
            } else {
                Text("What Changed")
            }
        }
    }

    /// A direction this build does not know gets a plain dot.
    static func symbol(_ direction: String) -> String {
        switch direction {
        case "up": "arrow.up"
        case "down": "arrow.down"
        default: "circlebadge.fill"
        }
    }
}

// MARK: Plan

private struct PlanSection: View {
    let store: TrainingStatsStore

    var body: some View {
        Section("Plan and Done") {
            if store.plan.phase == .ready, let plan = store.plan.value {
                Text(plan.read).font(.subheadline)
                VStack(alignment: .leading, spacing: 12) {
                    PlanWeeksChart(plan: plan).frame(height: 180)
                    TrainingStatsKeys {
                        TrainingStatsKey(mark: .bar(PlanWeeksChart.planned), label: "Planned sessions")
                        TrainingStatsKey(mark: .bar(NorthColor.train), label: "Done")
                        TrainingStatsKey(mark: .bar(NorthColor.train.opacity(PlanWeeksChart.unfinished)), label: "This week, so far")
                    }
                }
                .trainingStatsChartRow()
                if !plan.revisions.isEmpty {
                    TrainingStatsRevisions(revisions: plan.revisions)
                }
            } else {
                TrainingStatsPlaceholder(block: store.plan) {
                    TrainingStatsMissing(needs: $0.needs, read: $0.read)
                } retry: { await store.loadPlan() }
            }
        }
    }
}

/// Planned and done sessions side by side, a pair a week. A week nothing was
/// planned in stays empty, and the running week is drawn faint: it has not
/// failed at anything yet.
private struct PlanWeeksChart: View {
    static let planned = Color.secondary.opacity(0.35)
    static let unfinished = 0.4

    let plan: TrainingStatsPlan

    var body: some View {
        // The server ends the list with the running week.
        let running = plan.weeks.last?.weekStart
        Chart {
            ForEach(plan.weeks.filter { $0.planned > 0 }, id: \.weekStart) { week in
                BarMark(x: .value("Week", week.weekStart), y: .value("Sessions", week.planned))
                    .position(by: .value("Kind", "planned"))
                    .foregroundStyle(Self.planned)
                    .cornerRadius(2)
                BarMark(x: .value("Week", week.weekStart), y: .value("Sessions", week.done))
                    .position(by: .value("Kind", "done"))
                    .foregroundStyle(NorthColor.train.opacity(week.weekStart == running ? Self.unfinished : 1))
                    .cornerRadius(2)
            }
        }
        .chartXScale(domain: plan.weeks.map(\.weekStart))
        .trainingStatsWeekAxis(plan.weeks.map(\.weekStart))
        .chartYAxis {
            AxisMarks(values: .stride(by: 1)) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .trainingStatsChart(.init(
            title: String(localized: "Planned and done sessions by week"),
            summary: plan.read,
            unit: "",
            series: [
                .init(name: String(localized: "Planned sessions"), values: plan.weeks.map { (label($0.weekStart, running), Double($0.planned)) }),
                .init(name: String(localized: "Done"), values: plan.weeks.map { (label($0.weekStart, running), Double($0.done)) })
            ]
        ))
    }

    private func label(_ week: String, _ running: String?) -> String {
        week == running ? String(localized: "This week, so far") : TrainingStatsDay.short(week)
    }
}

extension View {
    /// Labels a chart of weeks keyed by their Monday, about four of them, so
    /// the dates never run into each other.
    func trainingStatsWeekAxis(_ weeks: [String]) -> some View {
        modifier(TrainingStatsWeekAxis(weeks: weeks))
    }
}

private struct TrainingStatsWeekAxis: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    let weeks: [String]

    func body(content: Content) -> some View {
        let labels = typeSize.isAccessibilitySize ? 2 : 4
        let step = max((weeks.count + labels - 1) / labels, 1)
        // Counted back from the running week, which always keeps its label.
        // Every week is an axis value and only some get text: with some of the
        // values alone, Charts labels all of them anyway.
        let shown = Set(weeks.indices.filter { (weeks.count - 1 - $0).isMultiple(of: step) }.map { weeks[$0] })
        content.chartXAxis {
            AxisMarks(values: weeks) { value in
                AxisValueLabel(anchor: typeSize.isAccessibilitySize ? .topTrailing : nil) {
                    if let week = value.as(String.self), shown.contains(week) {
                        Text(TrainingStatsDay.short(week)).fixedSize()
                    }
                }
            }
        }
    }
}

// MARK: Strength

private struct StrengthSection: View {
    let store: TrainingStatsStore

    var body: some View {
        Section {
            if store.strength.phase == .ready, let strength = store.strength.value {
                let units = TrainingStatsUnits(strength.units)
                ForEach(strength.lifts, id: \.key) { lift in
                    NavigationLink {
                        TrainingStatsLiftScreen(key: lift.key, name: lift.name, service: store.service)
                    } label: {
                        LiftRow(lift: lift, units: units)
                    }
                }
            } else {
                TrainingStatsPlaceholder(block: store.strength) { _ in
                    TrainingStatsMissing(read: String(localized: "No lifts logged yet. Enter the weight of each set during a workout and each lift's estimated max shows up here."))
                } retry: { await store.loadStrength() }
            }
        } header: {
            Text("Strength")
        } footer: {
            if store.strength.phase == .ready {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Each lift's estimated max over the last three months. Open one for its records.")
                    TrainingStatsStatusNote()
                }
            }
        }
    }
}

private struct LiftRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let lift: TrainingStatsLift
    let units: TrainingStatsUnits

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 16))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(lift.name)
                TrainingStatsStatus(status: lift.status, text: lift.statusText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if lift.hasLine {
                if lift.points.count > 1 {
                    ValuesSparkline(values: lift.points.map(\.e1rmKg), color: NorthColor.train)
                        .chartYScale(domain: trainingStatsDomain(lift.points.map(\.e1rmKg)))
                        .frame(width: 72, height: 32)
                        .accessibilityHidden(true)
                }
                if let last = lift.points.last {
                    VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                        EstimatedMaxText(kg: last.e1rmKg, imperial: units.imperial)
                            .font(.subheadline.monospacedDigit())
                        Text("est. 1RM").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Which weeks a lift's state looks at, whatever window its line shows.
struct TrainingStatsStatusNote: View {
    var body: some View {
        Text("The trend is read over the last eight weeks and needs six sessions in the last six weeks.")
    }
}

/// The lift's state in the server's words. The symbol only repeats it, and
/// none of them is coloured as good or bad; one this build does not know
/// goes without.
struct TrainingStatsStatus: View {
    let status: String
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            if let symbol = Self.symbol(status) {
                Image(systemName: symbol).accessibilityHidden(true)
            }
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    static func symbol(_ status: String) -> String? {
        switch status {
        case "progressing": "arrow.up.right"
        case "holding", "plateau": "arrow.right"
        case "sliding": "arrow.down.right"
        default: nil
        }
    }
}
