import Charts
import NorthAPI
import NorthKit
import SwiftUI

/// Body weight with the trend under its day-to-day noise, and each girth from
/// the progress checks. Loads on its own, so the rest of the Body page shows
/// even when this fails or the server does not have it yet.
struct BodyTrendSections: View {
    let range: String
    var service: any TrainingStatsServicing = TrainingStatsService()

    @State private var block = TrainingStatsBlock<TrainingStatsBody>()

    var body: some View {
        Group {
            if block.phase == .ready, let model = block.value {
                let units = TrainingStatsUnits(model.units)
                Section("Weight Trend") { WeightTrend(weight: model.weight, units: units) }
                if !model.measurements.isEmpty {
                    Section("Measurements") {
                        ForEach(model.measurements, id: \.key) { MeasurementRow(measurement: $0, units: units) }
                    }
                }
            } else {
                Section("Weight Trend") {
                    TrainingStatsPlaceholder(block: block) { _ in TrainingStatsMissing(read: "") } retry: { await load() }
                }
            }
        }
        .task(id: range) { await load() }
    }

    private func load() async {
        let next = await block.reloaded { try await service.body(range: range) }
        if !Task.isCancelled { block = next }
    }
}

private struct WeightTrend: View {
    let weight: Components.Schemas.TrainingStatsWeight
    let units: TrainingStatsUnits

    var body: some View {
        if trainingStatsIsShort(weight.state) {
            TrainingStatsMissing(needs: weight.needs, read: weight.read)
        } else {
            Text(weight.read).font(.subheadline)
            // The state is the same whatever the window, so a short window
            // can hold too few of the points to draw.
            if weight.trend.count > 1 {
                VStack(alignment: .leading, spacing: 12) {
                    WeightTrendChart(weight: weight, units: units).frame(height: 200)
                    TrainingStatsKeys {
                        TrainingStatsKey(mark: .line(NorthColor.signal), label: "Trend")
                        TrainingStatsKey(mark: .dot(WeightTrendChart.reading), label: "Each day's weight")
                    }
                }
                .trainingStatsChartRow()
            }
        }
    }
}

private struct WeightTrendChart: View {
    static let reading = Color.secondary.opacity(0.4)

    let weight: Components.Schemas.TrainingStatsWeight
    let units: TrainingStatsUnits

    var body: some View {
        let raw = days(weight.raw), trend = days(weight.trend)
        Chart {
            ForEach(raw, id: \.date) { day in
                PointMark(x: .value("Day", day.date), y: .value("Weight", day.value))
                    .symbolSize(24)
                    .foregroundStyle(Self.reading)
            }
            ForEach(trend, id: \.date) { day in
                LineMark(x: .value("Day", day.date), y: .value("Weight", day.value))
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(NorthColor.signal)
            }
        }
        .chartYScale(domain: trainingStatsDomain((raw + trend).map(\.value)))
        .chartYAxisLabel(units.weightUnit)
        .trainingStatsDayAxis()
        .trainingStatsChart(.init(
            title: String(localized: "Body weight by day"),
            summary: weight.read,
            unit: units.weightUnit,
            series: [
                line(String(localized: "Trend"), weight.trend),
                line(String(localized: "Each day's weight"), weight.raw)
            ]
        ))
    }

    private func days(_ points: [Components.Schemas.TrainingStatsWeightPoint]) -> [(date: Date, value: Double)] {
        points.compactMap { point in TrainingStatsDay.date(point.date).map { ($0, units.plottedWeight(point.kg)) } }
    }

    private func line(_ name: String, _ points: [Components.Schemas.TrainingStatsWeightPoint]) -> TrainingStatsChartDescription.Series {
        .init(name: name, isLine: true, values: points.map { (TrainingStatsDay.long($0.date), units.weight($0.kg)) })
    }
}

/// One girth: the latest, how far it has moved over the window, and its shape.
private struct MeasurementRow: View {
    let measurement: Components.Schemas.TrainingStatsMeasurement
    let units: TrainingStatsUnits

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(measurement.label).font(.subheadline)
                if let last = measurement.points.last {
                    Text(units.lengthText(last.cm)).northDisplayNumber(.title3)
                }
                if let change { Text(change).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            if measurement.points.count > 1 {
                ValuesSparkline(values: measurement.points.map(\.cm))
                    .chartYScale(domain: trainingStatsDomain(measurement.points.map(\.cm)))
                    .frame(width: 96, height: 36)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// "−1.5 cm since 25 Oct". The move is converted before it is rounded.
    private var change: String? {
        guard measurement.points.count > 1, let first = measurement.points.first, let last = measurement.points.last else { return nil }
        let moved = units.length(last.cm - first.cm)
        let amount = moved.formatted(.number.precision(.fractionLength(0...1)).sign(strategy: .always(includingZero: false)))
        return String(localized: "\(amount) \(units.lengthUnit) since \(TrainingStatsDay.short(first.date))")
    }
}
