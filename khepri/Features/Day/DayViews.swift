import NorthAPI
import NorthKit
import SwiftUI

/// My Day: the vitals strip, the card grid, the body and the day's timeline.
/// Every card opens its detail in a sheet.
struct DayDashboard: View {
    let day: DayResponse
    var store: DayStore?
    @State private var detail: DayCardKind?
    @State private var editingBody = false
    @State private var soreRegion: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VitalsStrip(day: day)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(DayCardKind.allCases) { kind in
                    Button { detail = kind } label: { DayCardView(kind: kind, day: day) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("day-card-\(kind.rawValue)")
                }
            }
            BodyCard(
                measurements: day.body, bodyMap: store?.bodyMap, shape: store?.bodyShape ?? .modelled,
                soreness: store?.sorenessFigure
            ) { region in
                soreRegion = region
                editingBody = true
            }
            DayTimeline(day: day)
            if let trends = store?.trends, !trends.series.isEmpty || !trends.fasts.isEmpty {
                TrendsSection(trends: trends)
            }
        }
        .sheet(item: $detail) { kind in
            NavigationStack {
                ScrollView { DayCardDetail(kind: kind, day: day, store: store).padding(16) }
                    .navigationTitle(kind.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { detail = nil } } }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $editingBody) {
            if let store { BodySheet(day: day, store: store, startingRegion: soreRegion) }
        }
    }
}

enum DayCardKind: String, CaseIterable, Identifiable {
    case fast, food, water, activity, sleep, workouts, nutrients, streak
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .fast: "Fasting"
        case .nutrients: "Nutrients"
        case .food: "Food"
        case .water: "Water"
        case .activity: "Activity"
        case .sleep: "Sleep"
        case .workouts: "Workouts"
        case .streak: "Streak"
        }
    }

    var symbol: String {
        switch self {
        case .fast: "timer"
        case .nutrients: "leaf"
        case .food: "fork.knife"
        case .water: "drop"
        case .activity: "waveform.path.ecg"
        case .sleep: "moon"
        case .workouts: "figure.run"
        case .streak: "flame"
        }
    }

    var color: Color {
        switch self {
        case .fast: NorthColor.Day.food
        case .nutrients: NorthColor.Day.food
        case .food: NorthColor.Day.food
        case .water: NorthColor.Day.water
        case .activity: NorthColor.Day.move
        case .sleep: NorthColor.Day.sleep
        case .workouts: NorthColor.train
        case .streak: NorthColor.ember
        }
    }

    /// The same hue for the card's title, which is small text.
    var textColor: Color {
        switch self {
        case .fast, .nutrients, .food: NorthColor.Day.foodText
        case .water: NorthColor.Day.waterText
        case .activity: NorthColor.Day.moveText
        case .sleep: NorthColor.Day.sleepText
        case .workouts: NorthColor.trainText
        case .streak: NorthColor.ember
        }
    }
}

// MARK: - Vitals

struct VitalsStrip: View {
    let day: DayResponse

    var body: some View {
        HStack(spacing: 6) {
            VitalTile(label: "Caffeine", value: String(day.caffeine.activeMg), unit: String(localized: "mg", comment: "Milligrams, unit"),
                      fraction: DayMath.fraction(Double(day.caffeine.totalMg), Double(day.caffeine.limitMg)), color: NorthColor.Day.caffeine)
            VitalTile(label: "Energy", value: day.vitals.energyPercent.map(String.init), unit: "%",
                      fraction: Double(day.vitals.energyPercent ?? 0) / 100, color: NorthColor.Day.move)
            VitalTile(label: "Sunlight", value: day.vitals.daylightMinutes.map(String.init), unit: String(localized: "min", comment: "Minutes, unit"),
                      fraction: Double(day.vitals.daylightMinutes ?? 0) / 60, color: NorthColor.Day.sun)
            VitalTile(label: "Screen", value: day.vitals.screenMinutes.map(DayMath.duration), unit: "",
                      fraction: Double(day.vitals.screenMinutes ?? 0) / 240, color: NorthColor.Day.screen)
            if let tracker = day.milestones.first {
                VitalTile(label: LocalizedStringKey(tracker.name), value: String(tracker.monthsSince), unit: String(localized: "mo", comment: "Months, unit"),
                          fraction: tracker.fraction, color: tracker.due ? NorthColor.Day.move : NorthColor.Day.stand)
            } else {
                VitalTile(label: "Streak", value: String(day.streak), unit: String(localized: "d", comment: "Days, unit"),
                          fraction: Double(day.streak % 7) / 7, color: NorthColor.ember)
            }
        }
    }
}

private struct VitalTile: View {
    let label: LocalizedStringKey
    let value: String?
    let unit: String
    let fraction: Double
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            ArcGauge(fraction: value == nil ? 0 : fraction, color: color, lineWidth: 4)
                .frame(width: 34, height: 34)
            Group {
                if let value {
                    Text(value).font(.subheadline.weight(.semibold).monospacedDigit())
                        + Text(" \(unit)").font(.caption2).foregroundStyle(NorthColor.mutedForeground)
                } else {
                    Text("—").font(.subheadline.weight(.semibold))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Text(label).font(.caption2).foregroundStyle(NorthColor.mutedForeground).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(NorthColor.surface, in: .rect(cornerRadius: NorthRadius.medium))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Cards

private struct DayCardView: View {
    let kind: DayCardKind
    let day: DayResponse

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(kind.title, systemImage: kind.symbol)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(kind.textColor)
                Spacer(minLength: 4)
                Text(meta).font(.caption.monospacedDigit()).foregroundStyle(NorthColor.mutedForeground)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(minHeight: 150, alignment: .top)
        .background(NorthColor.surface, in: .rect(cornerRadius: NorthRadius.large))
        .contentShape(.rect)
    }

    private var meta: String {
        switch kind {
        case .food: String(localized: "\(Int(day.food.calories.rounded())) kcal")
        case .workouts: String(day.workouts.count)
        case .sleep: day.sleep?.quality.map { "\($0)/5" } ?? ""
        case .fast: day.fast.map { DayMath.phaseName($0.phase) } ?? ""
        case .streak: String(localized: "Level \(day.level)")
        default: ""
        }
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case .fast:
            if let fast = day.fast {
                ZStack {
                    RingView(fraction: fast.fraction, color: NorthColor.Day.food, lineWidth: 7)
                    Text(DayMath.clock(fast.elapsedMinutes)).font(.title3.weight(.semibold).monospacedDigit())
                }
                .frame(width: 84, height: 84)
                .frame(maxWidth: .infinity)
            } else {
                Text("Not fasting.").font(.subheadline).foregroundStyle(NorthColor.mutedForeground)
            }
        case .nutrients:
            VStack(alignment: .leading, spacing: 4) {
                (Text(day.nutrients.covered.count, format: .number) + Text("/\(day.nutrients.total)").font(.subheadline).foregroundStyle(NorthColor.mutedForeground))
                    .font(.title.weight(.semibold).monospacedDigit())
                if !day.nutrients.missing.isEmpty {
                    Text(day.nutrients.missing.prefix(3).map(DayMath.nutrientName).joined(separator: ", "))
                        .font(.caption).foregroundStyle(NorthColor.warning).lineLimit(2)
                }
            }
        case .food:
            HStack {
                MultiRingView(rings: DayMath.macroRings(day.food), lineWidth: 6)
                    .frame(width: 64, height: 64)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    MacroLine(letter: String(localized: "P", comment: "Protein, one-letter abbreviation"), grams: day.food.proteinG, color: NorthColor.Day.protein)
                    MacroLine(letter: String(localized: "C", comment: "Carbohydrates, one-letter abbreviation"), grams: day.food.carbG, color: NorthColor.Day.carb)
                    MacroLine(letter: String(localized: "F", comment: "Fat, one-letter abbreviation"), grams: day.food.fatG, color: NorthColor.Day.fat)
                }
            }
        case .water:
            HStack(alignment: .bottom) {
                VStack(alignment: .leading) {
                    Text(day.water.totalMl, format: .number).font(.title.weight(.semibold).monospacedDigit())
                    Text("ml today").font(.caption).foregroundStyle(NorthColor.mutedForeground)
                }
                Spacer()
                WaterGlass(fraction: DayMath.fraction(Double(day.water.totalMl), Double(day.water.targetMl)))
                    .frame(width: 34, height: 48)
            }
        case .activity:
            HStack {
                MultiRingView(rings: DayMath.activityRings(day.activity), lineWidth: 7)
                    .frame(width: 64, height: 64)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    RingValueLine(value: day.activity.move.value, color: NorthColor.Day.move)
                    RingValueLine(value: day.activity.exercise.value, color: NorthColor.Day.exercise)
                    RingValueLine(value: day.activity.stand.value, color: NorthColor.Day.stand)
                }
                .font(.subheadline.weight(.semibold).monospacedDigit())
            }
        case .sleep:
            if let sleep = day.sleep {
                VStack(alignment: .leading, spacing: 6) {
                    Text(DayMath.duration(sleep.totalMinutes)).font(.title.weight(.semibold).monospacedDigit())
                    if !sleep.blocks.isEmpty {
                        Hypnogram(blocks: DayMath.hypnogram(sleep)).frame(height: 32)
                    }
                }
            } else {
                Text("Not logged").font(.subheadline).foregroundStyle(NorthColor.mutedForeground)
            }
        case .workouts:
            VStack(alignment: .leading, spacing: 4) {
                (Text(day.workouts.minutes, format: .number) + Text(" min").font(.subheadline).foregroundStyle(NorthColor.mutedForeground))
                    .font(.title.weight(.semibold).monospacedDigit())
                if !day.workouts.labels.isEmpty {
                    Text(day.workouts.labels.joined(separator: " · ")).font(.caption).foregroundStyle(NorthColor.mutedForeground).lineLimit(1)
                }
            }
        case .streak:
            Label { Text(day.streak, format: .number) } icon: { Image(systemName: "flame.fill") }
                .font(.largeTitle.weight(.semibold).monospacedDigit())
                .foregroundStyle(NorthColor.ember)
        }
    }
}

/// Ties a number to its ring. The number itself stays in the label colour:
/// ring colours are 3:1 marks, too light for small text.
private struct RingKey: View {
    let color: Color

    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
    }
}

private struct RingValueLine: View {
    let value: Double
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            RingKey(color: color)
            Text(value, format: .number.precision(.fractionLength(0)))
        }
    }
}

private struct MacroLine: View {
    let letter: String
    let grams: Double
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            RingKey(color: color)
            Text(letter).font(.caption2).foregroundStyle(NorthColor.mutedForeground)
            Text(grams, format: .number.precision(.fractionLength(0))).font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }
}

private struct WaterGlass: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6)
                    .fill(NorthColor.Day.water.opacity(0.15))
                UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6)
                    .fill(NorthColor.Day.water)
                    .frame(height: proxy.size.height * fraction)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Details

private struct DayCardDetail: View {
    let kind: DayCardKind
    let day: DayResponse
    var store: DayStore?
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch kind {
            case .fast:
                if let fast = day.fast {
                    Text(DayMath.clock(fast.elapsedMinutes)).font(.largeTitle.weight(.semibold).monospacedDigit())
                    Text("\(DayMath.phaseName(fast.phase)) · target \(fast.targetHours)h").foregroundStyle(NorthColor.mutedForeground)
                }
                if let store {
                    if day.fast?.endedAt == nil && day.fast != nil && day.isToday {
                        Button("End the fast") { Task { await store.perform { try await $0.stopFast() } } }
                            .northProminentButton()
                    } else {
                        HStack {
                            ForEach([12, 16, 18, 24], id: \.self) { hours in
                                Button("\(hours)h") { Task { await store.perform { try await $0.startFast(hours: hours) } } }
                                    .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            case .nutrients:
                Text("\(day.nutrients.covered.count) of \(day.nutrients.total) tracked nutrients covered today.")
                if !day.nutrients.missing.isEmpty {
                    Text("Still missing").northEyebrow()
                    Text(day.nutrients.missing.map(DayMath.nutrientName).joined(separator: " · "))
                        .foregroundStyle(NorthColor.mutedForeground)
                }
            case .food:
                Grid(alignment: .leading, verticalSpacing: 8) {
                    FoodRow(label: "Energy", value: day.food.calories, goal: day.food.goal?.calories, unit: String(localized: "kcal"))
                    FoodRow(label: "Protein", value: day.food.proteinG, goal: day.food.goal?.proteinG, unit: String(localized: "g", comment: "Grams, unit"), color: NorthColor.Day.protein)
                    FoodRow(label: "Carbs", value: day.food.carbG, goal: day.food.goal?.carbG, unit: String(localized: "g", comment: "Grams, unit"), color: NorthColor.Day.carb)
                    FoodRow(label: "Fat", value: day.food.fatG, goal: day.food.goal?.fatG, unit: String(localized: "g", comment: "Grams, unit"), color: NorthColor.Day.fat)
                }
                if day.food.goal == nil {
                    Text("Set a calorie goal in Body and goal to see how today compares.").font(.subheadline).foregroundStyle(NorthColor.mutedForeground)
                }
            case .water:
                (Text(Double(day.water.totalMl) / 1000, format: .number.precision(.fractionLength(1))) + Text(" L"))
                    .font(.largeTitle.weight(.semibold).monospacedDigit())
                Text("of \(day.water.targetMl) ml").foregroundStyle(NorthColor.mutedForeground)
            case .activity:
                Grid(alignment: .leading, verticalSpacing: 8) {
                    RingRow(label: "Move", ring: day.activity.move, unit: String(localized: "kcal"), color: NorthColor.Day.move)
                    RingRow(label: "Exercise", ring: day.activity.exercise, unit: String(localized: "min", comment: "Minutes, unit"), color: NorthColor.Day.exercise)
                    RingRow(label: "Stand", ring: day.activity.stand, unit: String(localized: "h", comment: "Hours, unit"), color: NorthColor.Day.stand)
                }
            case .sleep:
                if let sleep = day.sleep {
                    Text(DayMath.duration(sleep.totalMinutes)).font(.largeTitle.weight(.semibold).monospacedDigit())
                    if let start = sleep.start, let end = sleep.end {
                        Text("\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))")
                            .foregroundStyle(NorthColor.mutedForeground)
                    }
                    if !sleep.blocks.isEmpty {
                        Hypnogram(blocks: DayMath.hypnogram(sleep)).frame(height: 64)
                        Grid(alignment: .leading, verticalSpacing: 8) {
                            ForEach(DayMath.stageOrder, id: \.self) { stage in
                                GridRow {
                                    Label(DayMath.stageName(stage), systemImage: "circle.fill")
                                        .labelStyle(StageLabelStyle(color: DayMath.stageColor(stage)))
                                    Text("\(sleep.stages.additionalProperties[stage] ?? 0) min")
                                        .foregroundStyle(NorthColor.mutedForeground).gridColumnAlignment(.trailing)
                                }
                            }
                        }
                    }
                } else {
                    Text("No sleep recorded for last night.").foregroundStyle(NorthColor.mutedForeground)
                }
            case .workouts:
                if day.workouts.labels.isEmpty {
                    Text("No workouts on this day.").foregroundStyle(NorthColor.mutedForeground)
                } else {
                    ForEach(Array(day.workouts.labels.enumerated()), id: \.offset) { _, label in Text(label) }
                }
            case .streak:
                Text("\(day.streak) days in a row with a check-in.")
                Button("Check in") { router.open(.checkInFlow) }.northProminentButton()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StageLabelStyle: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.font(.system(size: 8)).foregroundStyle(color)
            configuration.title
        }
    }
}

private struct FoodRow: View {
    let label: LocalizedStringKey
    let value: Double
    let goal: Double?
    let unit: String
    var color: Color?

    var body: some View {
        GridRow {
            HStack(spacing: 6) {
                if let color { RingKey(color: color) }
                Text(label).foregroundStyle(NorthColor.mutedForeground)
            }
            Text("\(value, format: .number.precision(.fractionLength(0))) \(unit)").monospacedDigit()
            Text(goal.map { "\($0.formatted(.number.precision(.fractionLength(0)))) \(unit)" } ?? "")
                .foregroundStyle(NorthColor.mutedForeground).gridColumnAlignment(.trailing)
        }
    }
}

private struct RingRow: View {
    let label: LocalizedStringKey
    let ring: DayRing
    let unit: String
    let color: Color

    var body: some View {
        GridRow {
            HStack(spacing: 6) {
                RingKey(color: color)
                Text(label).foregroundStyle(NorthColor.mutedForeground)
            }
            Text("\(ring.value, format: .number.precision(.fractionLength(0))) / \(ring.goal, format: .number.precision(.fractionLength(0))) \(unit)")
                .monospacedDigit()
            Text("\(ring.percent)%").gridColumnAlignment(.trailing)
        }
    }
}

// MARK: - Body and timeline

private struct BodyCard: View {
    let measurements: Components.Schemas.DayBody
    let bodyMap: BodyMap?
    let shape: BodyShape
    /// Nil when the server does not say which muscles a sore region covers;
    /// the figure then shows training only.
    let soreness: SorenessFigure?
    /// Opens the body sheet, on a soreness region when a muscle was tapped.
    let edit: (String?) -> Void
    @State private var selected: String?
    @State private var mode = BodyRamp.training
    @Environment(AppRouter.self) private var router

    private var showsSoreness: Bool { mode == .soreness && soreness != nil }

    var body: some View {
        VStack(spacing: 10) {
            if soreness != nil {
                Picker("Figure shows", selection: $mode) {
                    Text("Training").tag(BodyRamp.training)
                    Text("Soreness").tag(BodyRamp.soreness)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("body-mode")
            }
            figure
            if let soreness, showsSoreness {
                Text("Reported soreness. Tap a muscle to log it.").font(.caption).foregroundStyle(NorthColor.mutedForeground)
                if !soreness.strip.isEmpty { SorenessStrip(figure: soreness) }
            } else if let caption {
                Text(caption).font(.caption).foregroundStyle(NorthColor.mutedForeground)
            }
            chips
            if !measurements.soreness.isEmpty {
                FlowTags(tags: measurements.soreness.map { "\(DayMath.regionName($0.region)) · \(DayMath.severityName($0.severity))" })
            }
            Button("Update body") { edit(nil) }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            Button("See where this is heading") { router.open(.horizon) }
                .font(.north(.footnote))
                .foregroundStyle(NorthColor.mutedForeground)
                .accessibilityIdentifier("body-horizon")
        }
        .padding(16)
        .background(NorthColor.surface, in: .rect(cornerRadius: NorthRadius.large))
    }

    /// The figure across the card. In soreness mode a tap opens the sheet on
    /// the muscle's region; in training mode it shows when it was last trained.
    private var figure: some View {
        BodyMapView(
            heat: showsSoreness ? soreness?.heat ?? [:] : bodyMap?.heat ?? [:],
            shape: shape,
            ramp: showsSoreness ? .soreness : .training
        ) { muscle in
            if showsSoreness {
                if let region = soreness?.regionOf[muscle] { edit(region) }
            } else {
                selected = muscle
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 380)
        .popover(item: Binding(get: { selected.map(MuscleRoute.init(id:)) }, set: { selected = $0?.id })) { route in
            MuscleCallout(id: route.id, lastTrainedOn: bodyMap?.muscle(route.id)?.lastTrainedOn) {
                selected = nil
                router.open(.muscle(route.id))
            }
            .presentationCompactAdaptation(.popover)
        }
        .accessibilityIdentifier("body-map")
    }

    private var chips: some View {
        HStack(alignment: .top, spacing: 8) {
            if let weight = measurements.weightKg {
                Chip {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(weight, format: .number.precision(.fractionLength(1))) + Text(" kg").font(.caption).foregroundStyle(NorthColor.mutedForeground)
                        if let toGoal = measurements.toGoalKg {
                            Text("\(toGoal.formatted(.number.precision(.fractionLength(1)))) kg to goal")
                                .font(.caption).foregroundStyle(NorthColor.mutedForeground)
                        }
                    }
                }
            }
            if let bmi = measurements.bmi {
                Chip {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("BMI ").font(.caption).foregroundStyle(NorthColor.mutedForeground) + Text(bmi, format: .number.precision(.fractionLength(1)))
                        if let category = measurements.bmiCategory {
                            Text(DayMath.bmiName(category)).font(.caption.weight(.medium)).foregroundStyle(DayMath.bmiColor(category))
                        }
                    }
                }
            } else if measurements.weightKg != nil, measurements.heightCm == nil {
                // A weight from Apple Health with no height: no BMI to show,
                // so say what would make one rather than guess.
                Button { edit(nil) } label: {
                    Chip { Text("BMI ").font(.caption).foregroundStyle(NorthColor.mutedForeground) + Text("Add height") }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("body-add-height")
            }
            if let bp = measurements.bloodPressure {
                Chip { Text("\(bp.systolic)/\(bp.diastolic)") + Text(" mmHg").font(.caption).foregroundStyle(NorthColor.mutedForeground) }
            }
            if measurements.weightKg == nil {
                Text("No weight recorded yet.").font(.subheadline).foregroundStyle(NorthColor.mutedForeground)
            }
            Spacer(minLength: 0)
        }
    }

    /// Why the figure is cold, when it is: never trained, or not lately.
    private var caption: String? {
        guard let bodyMap else { return nil }
        if bodyMap.lastSessionOn == nil { return String(localized: "No session yet") }
        if bodyMap.heat.values.allSatisfy({ $0 <= 0 }) { return String(localized: "Nothing in the last \(bodyMap.days) days") }
        return nil
    }
}

/// The last two weeks of reported soreness, a cell a day, oldest first.
private struct SorenessStrip: View {
    let figure: SorenessFigure

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(figure.strip) { day in
                    RoundedRectangle(cornerRadius: 2).fill(color(day.severity)).frame(height: 8)
                }
            }
            Text("Sore on \(figure.soreDays) of the last \(figure.strip.count) days")
                .font(.caption2).foregroundStyle(NorthColor.mutedForeground)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("soreness-strip")
    }

    private func color(_ severity: Int) -> Color {
        switch severity {
        case 3...: NorthColor.Day.move
        case 2: NorthColor.Day.move.opacity(0.55)
        case 1: NorthColor.Day.move.opacity(0.25)
        default: Color.secondary.opacity(0.15)
        }
    }
}

private struct MuscleRoute: Identifiable {
    let id: String
}

/// What a tap on the figure shows: the region, when it was last trained, and
/// the way to its exercises.
private struct MuscleCallout: View {
    let id: String
    let lastTrainedOn: String?
    let openInTraining: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(BodyMapText.name(id)).font(.headline)
            Text(BodyMapText.lastTrained(lastTrainedOn)).font(.subheadline).foregroundStyle(NorthColor.mutedForeground)
            Button("Open in Training", action: openInTraining)
                .northProminentButton()
                .accessibilityIdentifier("body-open-training")
        }
        .padding(16)
        .frame(minWidth: 220, alignment: .leading)
    }
}

/// Soreness chips, wrapping onto as many lines as they need.
private struct FlowTags: View {
    let tags: [String]
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { chips }
            VStack(alignment: .trailing, spacing: 6) { chips }
        }
    }
    @ViewBuilder private var chips: some View {
        ForEach(tags, id: \.self) { tag in
            Text(tag)
                .font(.caption.weight(.medium))
                .foregroundStyle(NorthColor.Day.moveText)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(NorthColor.Day.move.opacity(0.15), in: .capsule)
        }
    }
}

private struct Chip<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .font(.title3.weight(.semibold).monospacedDigit())
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.background.opacity(0.8), in: .rect(cornerRadius: NorthRadius.medium))
    }
}

/// The day's timeline, latest first, with the day rules as dashed markers and
/// a "now" line on today.
struct DayTimeline: View {
    let day: DayResponse

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Timeline").northEyebrow()
                .padding(.bottom, 8)
            if rows.isEmpty {
                Text("Nothing logged on this day yet.").font(.subheadline).foregroundStyle(NorthColor.mutedForeground)
            }
            ForEach(rows) { row in
                HStack(alignment: .center, spacing: 8) {
                    Text(row.at, format: .dateTime.hour().minute())
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(isNow(row) ? NorthColor.Day.nowText : NorthColor.mutedForeground)
                        .frame(width: 40, alignment: .trailing)
                    BandGutter(bands: row.bands)
                    content(row)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(NorthColor.surface, in: .rect(cornerRadius: NorthRadius.large))
    }

    private var rows: [DayMath.TimelineRow] { DayMath.timeline(day) }

    private func isNow(_ row: DayMath.TimelineRow) -> Bool {
        if case .now = row.kind { true } else { false }
    }

    @ViewBuilder
    private func content(_ row: DayMath.TimelineRow) -> some View {
        switch row.kind {
        case .entry(let entry):
            let color = DayMath.kindColor(entry.kind)
            HStack(spacing: 10) {
                Image(systemName: DayMath.kindSymbol(entry.kind))
                    .font(.subheadline)
                    .foregroundStyle(color)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.title).font(.subheadline.weight(.medium)).lineLimit(1)
                    if let detail = entry.detail, !detail.isEmpty {
                        Text(detail).font(.caption).foregroundStyle(NorthColor.mutedForeground).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(color.opacity(0.12), in: .rect(cornerRadius: NorthRadius.control))
            .overlay(RoundedRectangle(cornerRadius: NorthRadius.control).strokeBorder(color.opacity(0.22)))
            .padding(.vertical, 3)
            .accessibilityElement(children: .combine)
        case .marker(let marker):
            HStack(spacing: 8) {
                Line().stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(NorthColor.mutedForeground).frame(height: 1)
                Text(marker.label).font(.caption2).foregroundStyle(NorthColor.mutedForeground)
            }
            .opacity(marker.passed ? 0.5 : 1)
            .padding(.vertical, 6)
        case .now:
            HStack(spacing: 0) {
                Circle().fill(NorthColor.Day.now).frame(width: 7, height: 7)
                Rectangle().fill(NorthColor.Day.now).frame(height: 1)
            }
            .padding(.vertical, 6)
            .accessibilityLabel("Now")
        case .bandEdge(let band, let starts):
            Text(bandLabel(band, starts: starts))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(band.color)
                .padding(.vertical, 5)
        }
    }

    private func bandLabel(_ band: DayMath.Band, starts: Bool) -> String {
        switch (band.kind, starts) {
        case ("sleep", true): String(localized: "Fell asleep")
        case ("sleep", false): String(localized: "Woke up")
        case (_, true): band.open
            ? String(localized: "Fast started · \(DayMath.clock(Int(day.now.timeIntervalSince(band.start) / 60))) so far")
            : String(localized: "Fast started")
        default: String(localized: "Fast ended")
        }
    }
}

/// The bands running at a row's time: a dashed stripe per band, so a fast
/// or the night reads as one line down the timeline.
private struct BandGutter: View {
    let bands: [DayMath.Band]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(bands.enumerated()), id: \.offset) { _, band in
                VLine()
                    .stroke(style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    .foregroundStyle(band.color)
                    .frame(width: 2)
            }
        }
        .frame(width: 8)
        .frame(maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

private struct VLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: rect.midX, y: 0)); p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY)) }
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: 0, y: rect.midY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
    }
}
