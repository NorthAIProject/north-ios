import Charts
import NorthAPI
import NorthKit
import SwiftUI

/// Where the sets went: each muscle against the range the plan gave it, push
/// against pull, upper against lower, and each week against a usual one.
struct TrainingBalanceSections: View {
    let store: TrainingStatsStore

    var body: some View {
        if store.balance.phase == .ready, let balance = store.balance.value {
            MuscleDoseSection(balance: balance)
            Section("Balance") {
                ForEach(balance.pairs, id: \.key) { PairRow(pair: $0) }
            }
            LoadSection(load: balance.load)
        } else {
            Section("Sets Against the Plan") {
                TrainingStatsPlaceholder(block: store.balance) {
                    TrainingStatsMissing(needs: $0.needs, read: $0.read)
                } retry: { await store.loadBalance() }
            }
        }
    }
}

// MARK: Muscles

private struct MuscleDoseSection: View {
    typealias Dose = Components.Schemas.TrainingStatsMuscleDose

    let balance: TrainingStatsBalance
    @State private var showsRunningWeek = false

    var body: some View {
        Section {
            // About the last finished week, whichever week is picked below.
            Text(balance.read).font(.subheadline)
            if balance.weeks.count > 1 {
                Picker("Week", selection: $showsRunningWeek) {
                    Text("Last Week").tag(false)
                    Text("This Week So Far").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden, edges: .top)
            }
            if doses.isEmpty {
                Text("Nothing planned or trained in this week.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                TrainingStatsKeys {
                    TrainingStatsKey(mark: .bar(NorthColor.signal.opacity(isRunning ? MuscleDoseRow.unfinished : 1)), label: "Sets done")
                    if doses.contains(where: { ($0.planned ?? 0) > 0 }) {
                        TrainingStatsKey(mark: .bar(MuscleDoseRow.band), label: "Planned range")
                    }
                    TrainingStatsKey(mark: .tick, label: "Week before")
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                .listRowSeparator(.hidden, edges: .top)
                ForEach(doses, id: \.muscle) { MuscleDoseRow(dose: $0, most: most, isRunning: isRunning) }
            }
        } header: {
            Text("Sets Against the Plan")
        } footer: {
            Text("A muscle that assists a lift counts as part of a set, planned and done alike. Sets per Muscle counts main muscles only, so its numbers differ.")
        }
    }

    /// With one week returned, that week is the running one.
    private var isRunning: Bool { showsRunningWeek || balance.weeks.count < 2 }

    /// The server ends the list with the running week.
    private var doses: [Dose] {
        let week = isRunning ? balance.weeks.last : balance.weeks.dropLast().last
        return (week?.muscles ?? []).filter { $0.sets > 0 || ($0.planned ?? 0) > 0 || $0.previousSets > 0 }
    }

    private var most: Double {
        max(doses.map { max($0.sets, $0.plannedHigh ?? 0, $0.previousSets) }.max() ?? 1, 1)
    }
}

/// One muscle: sets done as a bar over the planned range, with the week
/// before as a tick. Drawn as a row rather than one tall chart, so names keep
/// their size at every text size and VoiceOver reads a muscle at a time.
private struct MuscleDoseRow: View {
    static let band = Color.secondary.opacity(0.3)
    static let unfinished = 0.45

    let dose: Components.Schemas.TrainingStatsMuscleDose
    let most: Double
    let isRunning: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(dose.label)
                    Spacer(minLength: 12)
                    numbers
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(dose.label)
                    numbers
                }
            }
            .font(.subheadline)
            GeometryReader { proxy in
                let scale = proxy.size.width / most
                ZStack(alignment: .leading) {
                    if let low = dose.plannedLow, let high = dose.plannedHigh, high > 0 {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Self.band)
                            .frame(width: max((high - low) * scale, 2), height: 16)
                            .offset(x: low * scale)
                    }
                    Capsule()
                        .fill(NorthColor.signal.opacity(isRunning ? Self.unfinished : 1))
                        .frame(width: dose.sets * scale, height: 6)
                    if dose.previousSets > 0 {
                        Rectangle()
                            .fill(.primary)
                            .frame(width: 2, height: 16)
                            .offset(x: min(dose.previousSets * scale, proxy.size.width - 2))
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 16)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    private var numbers: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Self.number(dose.sets)).monospacedDigit()
            if let range { Text(range).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
        }
    }

    /// Nil in a week with no plan at all.
    private var range: String? {
        guard let planned = dose.planned, let low = dose.plannedLow, let high = dose.plannedHigh else { return nil }
        return planned > 0
            ? String(localized: "plan \(Self.number(low))–\(Self.number(high))")
            : String(localized: "not in the plan")
    }

    private var spoken: String {
        var parts = [dose.label, String(localized: "Sets done: \(Self.number(dose.sets))")]
        if let range { parts.append(range) }
        parts.append(String(localized: "Week before: \(Self.number(dose.previousSets))"))
        return parts.joined(separator: ". ")
    }

    static func number(_ sets: Double) -> String { sets.formatted(.number.precision(.fractionLength(0...1))) }
}

// MARK: Pairs

/// Two sides of the body as a pair of bars on one scale.
private struct PairRow: View {
    let pair: Components.Schemas.TrainingStatsPair

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach([pair.a, pair.b], id: \.key) { side in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(side.label)
                        Spacer(minLength: 12)
                        Text("\(side.sets) sets").monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    GeometryReader { proxy in
                        Capsule().fill(NorthColor.signal)
                            .frame(width: proxy.size.width * CGFloat(side.sets) / CGFloat(max(pair.a.sets, pair.b.sets, 1)))
                    }
                    .frame(height: 6)
                    .accessibilityHidden(true)
                }
            }
            Text(pair.read).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Load

private struct LoadSection: View {
    let load: Components.Schemas.TrainingStatsLoad

    var body: some View {
        Section("Sets per Week") {
            if trainingStatsIsShort(load.state) {
                TrainingStatsMissing(needs: load.needs, read: load.read)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(load.read).font(.subheadline)
                    UsualChip(state: load.position == "steady" ? "usual" : load.position)
                }
                VStack(alignment: .leading, spacing: 12) {
                    LoadChart(load: load).frame(height: 180)
                    TrainingStatsKeys {
                        TrainingStatsKey(mark: .bar(NorthColor.signal), label: "Working sets")
                        TrainingStatsKey(mark: .bar(NorthColor.signal.opacity(MuscleDoseRow.unfinished)), label: "This week, so far")
                        TrainingStatsKey(mark: .line(.primary), label: "Your usual week")
                    }
                }
                .trainingStatsChartRow()
            }
        }
    }
}

private struct LoadChart: View {
    let load: Components.Schemas.TrainingStatsLoad

    var body: some View {
        let running = load.weekly.last?.weekStart
        Chart {
            ForEach(load.weekly, id: \.weekStart) { week in
                BarMark(x: .value("Week", week.weekStart), y: .value("Sets", week.sets), width: .ratio(0.6))
                    .foregroundStyle(NorthColor.signal.opacity(week.weekStart == running ? MuscleDoseRow.unfinished : 1))
                    .cornerRadius(2)
            }
            ForEach(load.usualWeeks, id: \.weekStart) { week in
                LineMark(x: .value("Week", week.weekStart), y: .value("Sets", week.baseline))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color.primary)
            }
        }
        .chartXScale(domain: load.weekly.map(\.weekStart))
        .trainingStatsWeekAxis(load.weekly.map(\.weekStart))
        .trainingStatsValueAxis()
        .trainingStatsChart(.init(
            title: String(localized: "Working sets by week"),
            summary: load.read,
            unit: "",
            series: [
                .init(name: String(localized: "Working sets"), values: load.weekly.map { (label($0.weekStart, running), Double($0.sets)) }),
                .init(name: String(localized: "Your usual week"), isLine: true,
                      values: load.usualWeeks.map { (label($0.weekStart, running), $0.baseline) })
            ]
        ))
    }

    private func label(_ week: String, _ running: String?) -> String {
        week == running ? String(localized: "This week, so far") : TrainingStatsDay.short(week)
    }
}
