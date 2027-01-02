import Charts
import NorthAPI
import NorthKit
import SwiftUI

/// The checks over time, one metric at a time, with real scans as points of
/// their own.
struct ProgressTrendsScreen: View {
    let store: ProgressCheckStore

    @State private var metric = ProgressMetric.fat
    @State private var pose = ProgressPoseState.relaxed
    @State private var showsTable = false
    @State private var deleting: BodyScan?

    var body: some View {
        let trend = ProgressTrend(store.checks, metric: metric, pose: pose, units: store.units)
        let scans = metric == .fat ? store.scans : []
        List {
            Section {
                Picker("What to show", selection: $metric) {
                    ForEach(ProgressMetric.allCases) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("trend-metric")
                if hasFlexed, metric.dependsOnPose {
                    Picker("Pose", selection: $pose) {
                        ForEach(ProgressPoseState.allCases) { Text($0.title).tag($0) }
                    }
                }
                if trend.points.isEmpty, scans.isEmpty {
                    Text("Nothing to show here yet. Each check that has this number adds a point.")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("trend-empty")
                } else {
                    ProgressTrendChart(trend: trend, scans: scans, metric: metric, units: store.units)
                    DisclosureGroup("Show as a table", isExpanded: $showsTable) { table(trend, scans) }
                        .accessibilityIdentifier("trend-table")
                }
            } footer: {
                if hasFlexed, metric.dependsOnPose {
                    Text("Flexed checks have their own trend, because flexing changes how photos read.")
                }
            }
            BodyScansSection(store: store) { deleting = $0 }
        }
        .navigationTitle("Trends")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Delete this scan?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { scan in
            Button("Delete", role: .destructive) { Task { await store.deleteScan(scan) } }
        } message: { _ in
            Text("It is removed from your trend. This cannot be undone.")
        }
    }

    private var hasFlexed: Bool { store.checks.contains(where: \.wasFlexed) }

    @ViewBuilder private func table(_ trend: ProgressTrend, _ scans: [BodyScan]) -> some View {
        ForEach(trend.points.reversed()) { point in
            LabeledContent(
                point.day.formatted(.dateTime.day().month(.abbreviated).year()),
                value: ProgressCheckText.value(point, metric, store.units)
            )
        }
        ForEach(scans, id: \.id) { scan in
            LabeledContent(
                "\(ProgressCheckText.date(scan.scannedOn)) · \(ProgressCheckText.scanMethod(scan.method))",
                value: "\(ProgressCheckText.tenths(scan.bodyFatPct))%"
            )
        }
    }
}

struct ProgressTrendChart: View {
    let trend: ProgressTrend
    let scans: [BodyScan]
    let metric: ProgressMetric
    let units: TrainingStatsUnits
    /// Small and without axes, for the summary.
    var compact = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(trend.breaks, id: \.self) { day in
                    RuleMark(x: .value("Day", day))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .foregroundStyle(Color.secondary)
                }
                ForEach(trend.points) { point in
                    AreaMark(
                        x: .value("Day", point.day), yStart: .value("Low", point.low), yEnd: .value("High", point.high),
                        series: .value("Stretch", point.stretch)
                    )
                    .foregroundStyle(NorthColor.signal.opacity(0.2))
                    LineMark(
                        x: .value("Day", point.day), y: .value("Middle", point.middle),
                        series: .value("Stretch", point.stretch)
                    )
                    .foregroundStyle(NorthColor.signal)
                    // A check on its own has no band, so its range is a bar.
                    RuleMark(
                        x: .value("Day", point.day), yStart: .value("Low", point.low), yEnd: .value("High", point.high)
                    )
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .foregroundStyle(NorthColor.signal)
                    if point.low == point.high {
                        PointMark(x: .value("Day", point.day), y: .value("Middle", point.middle))
                            .foregroundStyle(NorthColor.signal)
                    }
                }
                ForEach(scans, id: \.id) { scan in
                    if let day = TrainingStatsDay.date(scan.scannedOn) {
                        PointMark(x: .value("Day", day), y: .value("Scan", scan.bodyFatPct))
                            .symbol(.diamond)
                            .symbolSize(90)
                            .foregroundStyle(Color.primary)
                    }
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxisLabel(compact ? "" : metric.unit(units))
            .chartXAxis {
                if !compact {
                    AxisMarks(values: .automatic(desiredCount: typeSize.isAccessibilitySize ? 2 : 4))
                }
            }
            .chartYAxis(compact ? .hidden : .automatic)
            .chartLegend(.hidden)
            .frame(height: compact ? 64 : 220)
            // The table under the chart carries every number.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(metric.title)
            .accessibilityValue(trend.points.last.map { ProgressCheckText.value($0, metric, units) } ?? "")
            .accessibilityIdentifier("trend-chart")
            if !trend.breaks.isEmpty, !compact {
                key("Worked out differently from here", systemImage: "line.diagonal")
            }
            if !scans.isEmpty, !compact { key("Scan", systemImage: "diamond.fill") }
        }
        .padding(.vertical, 8)
    }

    private func key(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage).font(.caption).foregroundStyle(.secondary)
    }
}

/// Results from a real scan. Each is its own dated point: it moves no
/// estimate, and is not shown to whatever reads the photos.
private struct BodyScansSection: View {
    let store: ProgressCheckStore
    let onDelete: (BodyScan) -> Void

    @State private var day = Date.now
    @State private var method = ProgressCheckText.scanMethods[0]
    @State private var percent = ""
    @State private var problem: String?
    @State private var adding = false

    /// What the server accepts.
    private static let bounds = 1.0...75.0

    var body: some View {
        Section {
            ForEach(store.scans, id: \.id) { scan in
                LabeledContent {
                    Text("\(ProgressCheckText.tenths(scan.bodyFatPct))%").foregroundStyle(.primary).monospacedDigit()
                } label: {
                    Text(ProgressCheckText.date(scan.scannedOn))
                    Text(ProgressCheckText.scanMethod(scan.method))
                }
                .accessibilityIdentifier("progress-scan")
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { onDelete(scan) }
                }
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) { onDelete(scan) }
                }
            }
            DatePicker("Date", selection: $day, in: ...Date.now, displayedComponents: .date)
            Picker("Kind of scan", selection: $method) {
                ForEach(ProgressCheckText.scanMethods, id: \.self) { Text(ProgressCheckText.scanMethod($0)).tag($0) }
            }
            HStack {
                Text("Body fat")
                TextField("Body fat", text: $percent, prompt: Text(verbatim: ""))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("scan-percent")
                Text(verbatim: "%").foregroundStyle(.secondary)
            }
            if let error = problem ?? store.scanError { ErrorRow(error) }
            Button("Add scan") { Task { await add() } }
                .disabled(adding)
                .accessibilityIdentifier("scan-add")
        } header: {
            Text("Scans")
        } footer: {
            Text("Had a DEXA or similar? Add the result as its own point on the trend. It doesn't change your estimates.")
        }
    }

    private func add() async {
        guard let value = ProgressCheckDraft.number(percent) else {
            problem = String(localized: "Enter a number.")
            return
        }
        guard Self.bounds.contains(value) else {
            problem = String(localized: "Enter a number from \(1.formatted()) to \(75.formatted()).")
            return
        }
        problem = nil
        adding = true
        defer { adding = false }
        if await store.addScan(on: day, method: method, percent: value) { percent = "" }
    }
}
