import Accessibility
import Charts
import NorthAPI
import NorthKit
import SwiftUI

/// A part of the training stats that has nothing to draw: still loading, not
/// on the server yet, failed, or short of data.
struct TrainingStatsPlaceholder<Value: Sendable>: View {
    let block: TrainingStatsBlock<Value>
    let missing: (Value) -> TrainingStatsMissing
    let retry: () async -> Void

    var body: some View {
        switch block.phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity)
        case .unavailable:
            Text("Not available yet. It will show up here by itself.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text("This did not load").font(.subheadline)
                Text(message).font(.caption).foregroundStyle(.secondary)
                Button("Try Again") { Task { await retry() } }
                    .frame(minHeight: 44)
            }
        case .needsData, .ready:
            if let value = block.value { missing(value) }
        }
    }
}

/// What is missing before a chart says anything, in the server's words.
struct TrainingStatsMissing: View {
    var needs: [Components.Schemas.HorizonNeed] = []
    let read: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(line == lines.first ? .primary : .secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The needs, then the sentence. A need the sentence already spells out
    /// is not said twice.
    private var lines: [String] {
        needs.map(\.text).filter { !read.contains($0) } + (read.isEmpty ? [] : [read])
    }
}

/// The days the plan changed, under a chart that marks them.
struct TrainingStatsRevisions: View {
    let revisions: [TrainingStatsRevision]

    var body: some View {
        ForEach(Array(revisions.enumerated()), id: \.offset) { _, revision in
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(revision.text)
                    Spacer(minLength: 12)
                    Text(TrainingStatsDay.short(revision.date)).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(revision.text)
                    Text(TrainingStatsDay.short(revision.date)).foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .accessibilityElement(children: .combine)
        }
    }
}

/// What a mark on a chart stands for.
struct TrainingStatsKey: View {
    enum Mark { case bar(Color), line(Color), dashed, dot(Color), tick }

    let mark: Mark
    let label: LocalizedStringKey

    var body: some View {
        HStack(spacing: 6) {
            symbol.frame(width: 14, height: 14)
            Text(label)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var symbol: some View {
        switch mark {
        case .bar(let color): RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
        case .line(let color): Capsule().fill(color).frame(width: 14, height: 3)
        case .dashed:
            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { _ in Rectangle().fill(.secondary).frame(width: 3, height: 1.5) }
            }
        case .dot(let color): Circle().fill(color).frame(width: 8, height: 8)
        case .tick: Rectangle().fill(.primary).frame(width: 2, height: 14)
        }
    }
}

/// Keys side by side while they fit, one under another when they do not.
struct TrainingStatsKeys<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { content }
            VStack(alignment: .leading, spacing: 6) { content }
        }
    }
}

/// A chart for VoiceOver: one stop that says what it shows, with the values
/// one by one behind it.
struct TrainingStatsChartDescription: AXChartDescriptorRepresentable {
    struct Series {
        let name: String
        var isLine = false
        /// In the order drawn; `label` is the day or week the value belongs to.
        let values: [(label: String, value: Double)]
    }

    let title: String
    let summary: String
    let unit: String
    let series: [Series]

    func makeChartDescriptor() -> AXChartDescriptor {
        let values = series.flatMap { $0.values.map(\.value) }
        let low = values.min() ?? 0, high = values.max() ?? 1
        var order: [String] = []
        for label in series.flatMap({ $0.values.map(\.label) }) where !order.contains(label) { order.append(label) }
        return AXChartDescriptor(
            title: title,
            summary: summary,
            xAxis: AXCategoricalDataAxisDescriptor(title: String(localized: "Day"), categoryOrder: order),
            yAxis: AXNumericDataAxisDescriptor(title: title, range: low...max(high, low + 1), gridlinePositions: []) { value in
                "\(value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"
            },
            additionalAxes: [],
            series: series.map { line in
                AXDataSeriesDescriptor(name: line.name, isContinuous: line.isLine,
                                       dataPoints: line.values.map { AXDataPoint(x: $0.label, y: $0.value) })
            }
        )
    }
}

extension View {
    /// Makes a chart one VoiceOver element that reads its title and summary.
    func trainingStatsChart(_ description: TrainingStatsChartDescription) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(description.title). \(description.summary)"))
            .accessibilityChartDescriptor(description)
    }
}

extension View {
    /// Dates along the bottom with ticks rather than grid lines, which are
    /// dashed and would pass for the rules marking a change of plan. The
    /// first and last day keep clear of the edges.
    func trainingStatsDayAxis() -> some View { modifier(TrainingStatsDayAxis()) }

    /// Fewer values up the side at the accessibility text sizes, where the
    /// usual ones run into each other.
    func trainingStatsValueAxis() -> some View { modifier(TrainingStatsValueAxis()) }

    /// Starts the row's separator at the row's edge: beside a chart's keys it
    /// would otherwise start at the first key's text.
    func trainingStatsChartRow() -> some View {
        padding(.vertical, 8).alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

private struct TrainingStatsDayAxis: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content
            .chartXScale(range: .plotDimension(startPadding: 8, endPadding: 12))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: typeSize.isAccessibilitySize ? 2 : 3)) { _ in
                    AxisTick()
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated), collisionResolution: .greedy)
                }
            }
            .trainingStatsValueAxis()
    }
}

private struct TrainingStatsValueAxis: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content.chartYAxis {
            AxisMarks(values: .automatic(desiredCount: typeSize.isAccessibilitySize ? 2 : 4)) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
    }
}

/// A y axis that leaves room around the values instead of starting at zero,
/// and does not blow a flat line up to full height.
func trainingStatsDomain(_ values: [Double]) -> ClosedRange<Double> {
    guard let low = values.min(), let high = values.max() else { return 0...1 }
    let room = max((high - low) * 0.15, high * 0.02, 0.5)
    return (low - room)...(high + room)
}
