import NorthAPI
import NorthKit
import SwiftUI

/// The day at a glance: the briefing, the day's numbers, the one next step,
/// the week's movement, goals, and what happened recently.
struct TodayView: View {
    let snapshot: TodaySnapshot
    var dayStore: DayStore?
    @Environment(AppRouter.self) private var router
    @State private var fitness = FitnessStore()
    @State private var recovery = RecoveryStore()
    @State private var lighter = LighterDayStore()
    @State private var outreach = OutreachStore()
    @State private var firstWeek = FirstWeekStore()
    @State private var recap = RecapStore()
    @State private var showingRecap = false
    /// The cards that load after the snapshot arrive together, so the page
    /// shifts once rather than once per card.
    @State private var cardsReady = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Header(briefing: snapshot.briefing)

                // A new person's first seven days: today's one action, first.
                if cardsReady { FirstWeekCard(store: firstWeek) }

                StatGrid(snapshot: snapshot) { router.open(.checkInFlow) }
                    // Without a next step, the tour points at the day's numbers.
                    .modifier(TourAnchorIf(step: .today, when: snapshot.nextStep == nil))

                if let nextStep = snapshot.nextStep {
                    NextStepCard(step: nextStep) {
                        if nextStep.kind == "check_in" {
                            router.open(.checkInFlow)
                        } else if let url = URL(string: nextStep.href) {
                            router.open(url: url)
                        }
                    }
                    .anchorGuidedTour(.today)
                }

                // Today's recovery against the usual; nothing without a watch.
                if cardsReady, let today = recovery.recovery {
                    RecoveryCard(recovery: today)
                }

                // The coach's one unprompted message, on a day it spoke first.
                if cardsReady { OutreachCard(store: outreach) }

                // Only on a low-recovery morning with a session still to do,
                // and only when the coach's message has not already covered it.
                if cardsReady, outreach.message?.coversRecovery != true {
                    LighterDayCard(store: lighter)
                }

                if cardsReady, let week = recap.recaps[.week] {
                    YourWeekCard(recap: week) { showingRecap = true }
                }

                if fitness.isHealthAvailable {
                    NavigationLink(value: FitnessRoute()) {
                        FitnessWeekCard(week: fitness.week, compact: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens Fitness")
                }

                if let day = dayStore?.day {
                    DayDashboard(day: day, store: dayStore)
                }

                GoalsCard(goals: snapshot.goals)

                // My Day draws its own timeline; this is the fallback while it loads.
                if dayStore?.day == nil, !snapshot.timeline.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        NorthCardHeader(String(localized: "Recently"))
                        ForEach(Array(snapshot.timeline.enumerated()), id: \.offset) { index, entry in
                            if index > 0 { Divider().padding(.leading, 58) }
                            TimelineRow(entry: entry)
                        }
                    }
                    .northSurfaceCard(padding: 16)
                }

                NewsSection()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .animation(reduceMotion ? nil : .snappy, value: fitness.snapshot)
        }
        .northWash(height: 260)
        .task {
            // A slow answer does not hold the rest back for long.
            let patience = Task {
                try? await Task.sleep(for: .seconds(2))
                revealCards()
            }
            await loadCards()
            patience.cancel()
            revealCards()
        }
        // Done under the coach's first-week message marks the day too.
        .onChange(of: outreach.message?.action) {
            Task { await firstWeek.load() }
        }
        // The review sheet closes the week; the card follows.
        .onChange(of: router.dataVersion) {
            Task { await firstWeek.load() }
        }
        .sheet(isPresented: $showingRecap) {
            RecapScreen(store: recap)
        }
    }
}

extension TodayView {
    private func loadCards() async {
        async let activity: Void = fitness.loadActivity()
        async let recoveryLoad: Void = recovery.load()
        async let lighterLoad: Void = lighter.load()
        async let outreachLoad: Void = outreach.load()
        async let firstWeekLoad: Void = firstWeek.load()
        async let recapLoad: Void = recap.load(.week)
        _ = await (activity, recoveryLoad, lighterLoad, outreachLoad, firstWeekLoad, recapLoad)
    }

    private func revealCards() {
        guard !cardsReady else { return }
        withAnimation(reduceMotion ? nil : .snappy) { cardsReady = true }
    }
}

/// The date and the coach's line for the day.
private struct Header: View {
    let briefing: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                .northEyebrow(NorthColor.mutedForeground)
            if let briefing, !briefing.isEmpty {
                Text(briefing)
                    .font(.north(.title3).weight(.medium))
                    .lineSpacing(2)
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }
}

/// Streak, check-in, water and sleep as four tiles.
private struct StatGrid: View {
    let snapshot: TodaySnapshot
    let checkIn: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 12) {
                streakTile
                checkInTile
                waterTile
                sleepTile
            }
        } else {
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    streakTile
                    checkInTile
                }
                GridRow {
                    waterTile
                    sleepTile
                }
            }
        }
    }

    private var streakTile: some View {
        StatTile(title: String(localized: "Streak"), systemImage: "flame.fill", tint: NorthColor.ember,
                 value: snapshot.streak.formatted(),
                 unit: snapshot.streak == 1
                    ? String(localized: "day", comment: "Streak unit, one day")
                    : String(localized: "days", comment: "Streak unit, several days"))
    }

    @ViewBuilder
    private var checkInTile: some View {
        if let today = snapshot.todayCheckIn {
            // Tapping shows the check-in, where it can be edited.
            Button(action: checkIn) {
                StatTile(title: String(localized: "Check-in"), systemImage: "checkmark.circle.fill", tint: NorthColor.signal,
                         value: "\(today.mood) · \(today.energy)",
                         caption: String(localized: "Mood · Energy · \(Self.time(today))"),
                         showsChevron: true)
                    .accessibilityLabel(Self.accessibilityLabel(today))
            }
            .buttonStyle(.plain)
        } else if snapshot.checkedInToday {
            // An older server says only that today is done.
            StatTile(title: String(localized: "Check-in"), systemImage: "checkmark.circle.fill", tint: NorthColor.signal,
                     value: String(localized: "Done", comment: "Today's check-in is done"))
        } else {
            Button(action: checkIn) {
                StatTile(title: String(localized: "Check-in"), systemImage: "circle.dashed", tint: NorthColor.signal,
                         value: String(localized: "Open", comment: "Today's check-in is still to do"), showsChevron: true)
            }
            .buttonStyle(.plain)
        }
    }

    private var waterTile: some View {
        StatTile(title: String(localized: "Water"), systemImage: "drop.fill", tint: NorthColor.Day.water,
                 value: (Double(snapshot.hydration.todayML) / 1000).formatted(.number.precision(.fractionLength(1))),
                 unit: String(localized: "of \(waterTarget) L", comment: "Water drunk today out of the target, in litres"),
                 progress: snapshot.hydration.targetML > 0 ? Double(snapshot.hydration.todayML) / Double(snapshot.hydration.targetML) : nil)
    }

    private var sleepTile: some View {
        StatTile(title: String(localized: "Sleep"), systemImage: "moon.fill", tint: NorthColor.Day.sleep,
                 value: snapshot.sleep.logged ? sleepHours : "–",
                 unit: snapshot.sleep.logged
                    ? String(localized: "h", comment: "Unit: hours of sleep")
                    : String(localized: "not logged", comment: "Sleep not logged today"))
    }

    private var waterTarget: String {
        (Double(snapshot.hydration.targetML) / 1000).formatted(.number.precision(.fractionLength(0...1)))
    }

    private var sleepHours: String {
        (Double(snapshot.sleep.durationMinutes) / 60).formatted(.number.precision(.fractionLength(1)))
    }

    private static func time(_ checkIn: TodayCheckIn) -> String {
        checkIn.at.formatted(date: .omitted, time: .shortened)
    }

    private static func accessibilityLabel(_ checkIn: TodayCheckIn) -> String {
        String(localized: "Check-in at \(time(checkIn)): mood \(checkIn.mood), energy \(checkIn.energy)")
    }
}

private struct StatTile: View {
    let title: String
    let systemImage: String
    let tint: Color
    let value: String
    var unit: String?
    /// A small line under the value, saying what the value means.
    var caption: String?
    var progress: Double?
    var showsChevron = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title).northEyebrow()
                Spacer(minLength: 0)
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            NorthBigValue(value, unit: unit, style: .title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let caption {
                Text(caption)
                    .font(.north(.caption))
                    .foregroundStyle(NorthColor.mutedForeground)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let progress {
                ProgressView(value: min(max(progress, 0), 1))
                    .tint(tint)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .northSurfaceCard(padding: 16)
        .accessibilityElement(children: .combine)
    }
}

private struct GoalsCard: View {
    let goals: [TodayGoal]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NorthCardHeader(String(localized: "Goals"), detail: goals.isEmpty ? nil : String(localized: "\(goals.count) active"))
            if goals.isEmpty {
                Text("No active goals yet.")
                    .font(.north(.subheadline))
                    .foregroundStyle(NorthColor.mutedForeground)
            } else {
                NorthInsetList(goals, id: \.id) { GoalRow(goal: $0) }
            }
        }
        .northSurfaceCard()
    }
}

private struct TourAnchorIf: ViewModifier {
    let step: TourStep
    let when: Bool

    func body(content: Content) -> some View {
        if when { content.anchorGuidedTour(step) } else { content }
    }
}

private struct NextStepCard: View {
    let step: TodayNextStep
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(step.eyebrow)
                .northEyebrow(NorthColor.signal)
            Text(step.title)
                .font(.north(.title2).weight(.bold))
            Text(step.body)
                .font(.north(.subheadline))
                .foregroundStyle(NorthColor.mutedForeground)
            Button(step.cta, action: action)
                .northProminentButton()
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .padding(.top, 6)
        }
        .northSurfaceCard()
    }
}

private struct GoalRow: View {
    let goal: TodayGoal

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(goal.title)
                    .font(.north(.body).weight(.medium))
                Text(FocusArea(rawValue: goal.category)?.title ?? goal.category.capitalized)
                    .font(.north(.caption))
                    .foregroundStyle(NorthColor.mutedForeground)
            }
            Spacer()
            if let progress = goal.progress {
                Gauge(value: Double(progress), in: 0...100) {
                    Text(goal.title)
                } currentValueLabel: {
                    Text("\(progress)")
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(NorthColor.signal)
                .scaleEffect(0.7)
                .frame(width: 40, height: 40)
                .accessibilityLabel("Progress")
                .accessibilityValue(Text(Double(progress) / 100, format: .percent))
            } else if goal.milestoneTotal > 0 {
                Text("\(goal.milestoneDone)/\(goal.milestoneTotal)")
                    .font(.north(.subheadline))
                    .foregroundStyle(NorthColor.mutedForeground)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TimelineRow: View {
    let entry: TodayTimelineEntry

    var body: some View {
        HStack(spacing: 14) {
            IconBadge(systemImage: symbol, tint: .secondary)
                .scaleEffect(0.9)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.north(.body).weight(.medium))
                if let detail = entry.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.north(.subheadline))
                        .foregroundStyle(NorthColor.mutedForeground)
                }
            }
            Spacer(minLength: 8)
            Text(entry.at, style: .time)
                .font(.north(.subheadline).monospacedDigit())
                .foregroundStyle(NorthColor.mutedForeground)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    /// The web sends its own icon names; the kind is steadier to map.
    private var symbol: String {
        let kind = entry.kind.lowercased()
        let symbols: [(String, String)] = [
            ("check", "checkmark.circle"), ("workout", "figure.run"), ("activity", "figure.run"),
            ("session", "figure.run"), ("meal", "fork.knife"), ("food", "fork.knife"),
            ("nutrition", "fork.knife"), ("water", "drop"), ("hydration", "drop"), ("sleep", "moon"),
            ("goal", "target"), ("milestone", "target"), ("memory", "brain"),
            ("decision", "arrow.triangle.branch"), ("mood", "face.smiling"), ("journal", "book"),
        ]
        return symbols.first { kind.contains($0.0) }?.1 ?? "clock"
    }
}
