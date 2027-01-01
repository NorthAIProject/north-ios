import NorthAPI
import NorthKit
import SwiftUI

/// Food, water, sleep and the check-in, each with its own way in.
struct TodayTiles: View {
    let live: DaySnapshot
    /// Water already tapped in but not yet in `live`.
    let waterMl: Int
    let onWater: () -> Void
    let onSleep: () -> Void
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            if columns == 2 {
                GridRow { nutrition; water }
                GridRow { sleep; checkIn }
            } else {
                nutrition
                water
                sleep
                checkIn
            }
        }
    }

    private var nutrition: some View {
        Tile(title: "Nutrition", systemImage: "fork.knife", tint: NorthColor.Day.food, action: live.isToday ? { router.open(.plan(.meals)) } : nil) {
            if live.nutrition.logged {
                TileValue(whole(live.nutrition.calories), unit: live.nutrition.goal.map { String(localized: "of \(whole($0.calories)) kcal") } ?? String(localized: "kcal"))
                // A day that is over has no screen behind it, so it says it all here.
                TileCaption(!live.isToday ? String(localized: "P \(whole(live.nutrition.proteinG)) · F \(whole(live.nutrition.fatG)) · C \(whole(live.nutrition.carbG)) g", comment: "Protein, fat and carbs eaten that day, in grams")
                    : live.nutrition.goal.map { String(localized: "Protein \(whole(live.nutrition.proteinG)) of \(whole($0.proteinG)) g") }
                    ?? String(localized: "Protein \(whole(live.nutrition.proteinG)) g"))
            } else {
                TileValue("—")
                TileCaption(live.nutrition.goal.map { String(localized: "Target \(whole($0.calories)) kcal") } ?? String(localized: "Nothing logged"))
            }
            TileBar(live.nutrition.calories, of: live.nutrition.goal?.calories, tint: NorthColor.Day.food)
        }
        .accessibilityIdentifier("tile-nutrition")
    }

    private var water: some View {
        Tile(title: "Water", systemImage: "drop.fill", tint: NorthColor.Day.water, action: live.isToday ? { router.open(.section("care")) } : nil) {
            TileValue(litres(waterMl), unit: String(localized: "of \(litres(live.water.targetMl)) L", comment: "Water drunk today out of the target, in litres"))
                .contentTransition(.numericText())
            TileCaption(waterCaption)
            TileBar(Double(waterMl), of: Double(live.water.targetMl), tint: NorthColor.Day.water)
        }
        .accessibilityIdentifier("tile-water")
        // Beside the tile's own button, not inside it: two targets, two taps.
        .overlay(alignment: .topTrailing) {
            if live.isToday {
                Button("Add \(live.water.incrementMl) ml", systemImage: "plus", action: onWater)
                    .labelStyle(.iconOnly)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(NorthColor.Day.waterText)
                    .frame(width: 30, height: 30)
                    .background(NorthColor.Day.water.opacity(0.16), in: .circle)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                    .padding(4)
                    .accessibilityIdentifier("tile-water-add")
            }
        }
        .sensoryFeedback(.increase, trigger: waterMl)
    }

    private var waterCaption: String {
        if waterMl >= live.water.targetMl { return String(localized: "Target reached") }
        // A day that is over has nothing left to go.
        return live.isToday ? String(localized: "\(live.water.targetMl - waterMl) ml to go") : String(localized: "Under target")
    }

    private var sleep: some View {
        Tile(title: "Sleep", systemImage: "moon.fill", tint: NorthColor.Day.sleep, action: onSleep) {
            if let sleep = live.sleep {
                TileValue(DayMath.duration(sleep.totalMinutes))
                TileCaption(sleep.quality.map { String(localized: "Quality \($0)/5") } ?? String(localized: "Last night"))
            } else {
                TileValue("—")
                TileCaption(live.isToday ? String(localized: "Tap to log") : String(localized: "Not logged"))
            }
        }
        .accessibilityIdentifier("tile-sleep")
    }

    private var checkIn: some View {
        Tile(title: "Check-in", systemImage: live.checkIn == nil ? "circle.dashed" : "checkmark.circle.fill", tint: NorthColor.signal,
             action: { router.open(live.isToday ? .checkInFlow : .progress(.checkIns)) }) {
            if let checkIn = live.checkIn {
                TileValue(String(localized: "Mood \(checkIn.mood)/5"))
                TileCaption(String(localized: "Energy \(checkIn.energy)/5"))
            } else {
                TileValue("—")
                TileCaption(live.isToday ? String(localized: "Tap to check in") : String(localized: "No check-in"))
            }
        }
        .accessibilityIdentifier("tile-check-in")
    }

    private func whole(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) }
    private func litres(_ ml: Int) -> String {
        (Double(ml) / 1000).formatted(.number.precision(.fractionLength(0...2)))
    }
}

private struct Tile<Content: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    let tint: Color
    /// Where a tap leads; nil leaves the tile to be read.
    let action: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        if let action {
            Button(action: action) { card }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
        } else {
            card.accessibilityElement(children: .combine)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: systemImage).font(.footnote.weight(.semibold)).foregroundStyle(tint)
                Text(title).northEyebrow()
            }
            .padding(.bottom, 2)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .northSurfaceCard(padding: 14)
        .contentShape(.rect)
    }
}

private struct TileValue: View {
    let value: String
    let unit: String?

    init(_ value: String, unit: String? = nil) {
        self.value = value
        self.unit = unit
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(verbatim: value).font(.north(.title2).weight(.semibold)).monospacedDigit()
            if let unit { Text(verbatim: unit).font(.north(.caption)).foregroundStyle(NorthColor.mutedForeground) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

private struct TileCaption: View {
    let text: String
    init(_ text: String) { self.text = text }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Text(verbatim: text)
            .font(.north(.caption))
            .foregroundStyle(NorthColor.mutedForeground)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.8)
    }
}

private struct TileBar: View {
    let value: Double
    let target: Double?
    let tint: Color

    init(_ value: Double, of target: Double?, tint: Color) {
        self.value = value
        self.target = target
        self.tint = tint
    }

    var body: some View {
        if let target, target > 0 {
            ProgressView(value: min(max(value / target, 0), 1))
                .tint(tint)
                .padding(.top, 2)
                .accessibilityHidden(true)
        }
    }
}
