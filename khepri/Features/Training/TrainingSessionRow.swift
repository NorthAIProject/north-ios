import NorthKit
import SwiftUI

/// One of a plan's days in a list: the weekday with its Completed or Next badge and
/// what it trains, then its reminder time and exercise count. The trailing
/// column moves under the text at accessibility sizes.
struct TrainingSessionRow: View {
    /// The server's English weekday name; shown in the reader's language.
    let weekday: String
    let status: DayStatus?
    let detail: String
    let startTime: String?
    let exerciseCount: Int

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                heading
                facts(alignment: .leading)
            }
        } else {
            HStack(spacing: 12) {
                heading
                Spacer()
                facts(alignment: .trailing)
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(WeekdayName.display(weekday)).font(.headline)
                switch status {
                case .completed:
                    Label("Completed", systemImage: "checkmark.circle.fill")
                        .labelStyle(.titleAndIcon)
                        .northEyebrow()
                case .next:
                    Text("Next", comment: "Badge on the next session to train")
                        .northEyebrow(NorthColor.signal)
                case nil:
                    EmptyView()
                }
            }
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func facts(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            if let startTime {
                Label {
                    Text(ClockTime.date(from: startTime), style: .time)
                } icon: {
                    Image(systemName: "bell")
                }
                .font(.subheadline.monospacedDigit())
                .labelStyle(.titleAndIcon)
            }
            Text("\(exerciseCount) exercises")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
