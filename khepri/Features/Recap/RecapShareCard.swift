import NorthAPI
import NorthKit
import SwiftUI

/// The image a recap is shared as: a fixed navy card at 4:5, the size a
/// feed post or a message preview shows whole. It ignores the app's
/// appearance and text size so every shared image looks the same.
struct RecapShareCard: View {
    let recap: Recap
    let range: RecapRange

    /// Points; rendered at 3× for 1080 × 1350.
    static let size = CGSize(width: 360, height: 450)
    /// The light ink on navy: the cards are always drawn in dark.
    static let ink = NorthColor.foreground

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                NorthBrand.markSmall
                    .resizable()
                    .scaledToFit()
                    .frame(width: 22, height: 22)
                Text(verbatim: "Rumosol")
                    .font(.northDisplay(size: 17, relativeTo: .headline))
                    .tracking(1)
                    .foregroundStyle(Self.ink)
            }
            Text(range.heading)
                .font(.northDisplay(size: 32, relativeTo: .title))
                .foregroundStyle(Self.ink)
                .padding(.top, 12)
            Text(recap.period)
                .font(.system(size: 15))
                .foregroundStyle(Self.ink.opacity(0.75))
                .padding(.top, 2)

            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                GridRow {
                    Figure(value: recap.totals.activeDays, label: String(localized: "Active days"))
                    Figure(value: recap.totals.workouts, label: String(localized: "Workouts"))
                }
                GridRow {
                    Figure(value: recap.totals.checkIns, label: String(localized: "Check-ins"))
                    Figure(value: recap.totals.sets, label: String(localized: "Sets"))
                }
            }
            .padding(.top, 18)

            Spacer(minLength: 16)

            RecapBars(days: recap.days, height: 64, showsLabels: range == .week, palette: .share)
            RecapLegend(palette: .share)
                .padding(.top, 10)

            Text(verbatim: "kheprios.com")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Self.ink.opacity(0.7))
                .padding(.top, 14)
        }
        .padding(28)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(
            LinearGradient(colors: [NorthColor.secondary, NorthColor.background],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .overlay(alignment: .top) { NorthRibbon.line.frame(height: 5) }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }

    /// The card as an image, or nil if it could not be drawn.
    @MainActor
    static func render(_ recap: Recap, range: RecapRange) -> UIImage? {
        let renderer = ImageRenderer(content: RecapShareCard(recap: recap, range: range))
        renderer.scale = 3
        return renderer.uiImage
    }
}

private struct Figure: View {
    let value: Int
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value, format: .number)
                .font(.system(size: 32, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(RecapShareCard.ink)
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(RecapShareCard.ink.opacity(0.75))
        }
        .frame(minWidth: 130, alignment: .leading)
    }
}
