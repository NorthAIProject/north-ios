import NorthAPI
import NorthKit
import SwiftUI

/// The day on one screen: where it stands, what gets logged most, the workout
/// and four numbers, all from one snapshot. The slower, wider view of the same
/// day follows below the fold.
struct TodayView: View {
    let live: DaySnapshot
    /// What only GET /today knows: the first steps and, until My Day is in,
    /// what happened recently.
    let today: TodaySnapshot?
    let store: DayStore

    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fitness = FitnessStore()
    @State private var recovery = RecoveryStore()
    @State private var lighter = LighterDayStore()
    @State private var outreach = OutreachStore()
    @State private var firstWeek = FirstWeekStore()
    @State private var recap = RecapStore()
    @State private var sheet: Sheet?
    /// The cards that load after the snapshot arrive together, so the page
    /// shifts once rather than once per card.
    @State private var cardsReady = false
    /// The date those cards were loaded for.
    @State private var cardsDate: String?

    private enum Sheet: Identifiable, Hashable {
        case meal, logSleep, sleep, weight, more, recovery, recap
        case briefing(String)
        var id: Self { self }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                TodayHeader(title: title, live: live) { sheet = .recovery } onBriefing: { sheet = .briefing($0) }
                if live.isToday {
                    QuickLogStrip(waterMl: live.water.incrementMl, onTap: quickLog)
                    if cardsReady {
                        TodaySlot(firstWeek: firstWeek, outreach: outreach, lighter: lighter, nextStep: today?.nextStep)
                    }
                }
                if let error = store.actionError {
                    Text(error).font(.north(.footnote)).foregroundStyle(.red).padding(.horizontal, 4)
                }
                TodayWorkoutCard(live: live)
                TodayTiles(
                    live: live, waterMl: store.waterMl,
                    onWater: { Task { await store.drinkWater() } },
                    onSleep: { sheet = live.sleep == nil && live.isToday ? .logSleep : .sleep }
                )
                .anchorGuidedTour(.today)

                below
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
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
        .onChange(of: outreach.message?.action) { changed() }
        // A lighter day is fewer sets on the workout card.
        .onChange(of: lighter.day?.tookItLighter) { old, _ in if old != nil { changed() } }
        // The review sheet closes the week; a log may have done today's action.
        .onChange(of: router.dataVersion) { Task { await firstWeek.load() } }
        // The breakdown behind the pill says what the pill says.
        .onChange(of: live.recovery) { if live.isToday { Task { await recovery.load() } } }
        // Left open past midnight: these cards are about one day too.
        .onChange(of: live.date) { _, date in
            guard live.isToday, date != cardsDate else { return }
            Task { await loadCards() }
        }
        .sheet(item: $sheet) { sheetContent($0) }
    }

    /// Below the fold, in the order it is looked for.
    @ViewBuilder
    private var below: some View {
        if let goal = live.goal { TodayGoalRow(goal: goal) }
        if !live.habits.isEmpty {
            TodayHabits(habits: live.habits, canChange: live.isToday) { id, done in
                await store.perform { try await $0.setHabit(id: id, done: done) }
            }
        }
        TodayConsistency(consistency: live.consistency)

        if let day = store.day {
            DayDashboard(day: day, store: store) {
                if fitness.isHealthAvailable {
                    NavigationLink(value: FitnessRoute()) { FitnessWeekCard(week: fitness.week, compact: true) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens Fitness")
                }
            }
        } else if let timeline = today?.timeline, !timeline.isEmpty {
            // My Day draws its own timeline; this is the fallback while it loads.
            VStack(alignment: .leading, spacing: 4) {
                NorthCardHeader(String(localized: "Recently"))
                ForEach(Array(timeline.enumerated()), id: \.offset) { index, entry in
                    if index > 0 { Divider().padding(.leading, 58) }
                    TimelineRow(entry: entry)
                }
            }
            .northSurfaceCard(padding: 16)
        }
        if cardsReady, let week = recap.recaps[.week] {
            YourWeekCard(recap: week) { sheet = .recap }
        }
        NewsSection()
    }

    private var title: String {
        if live.isToday { return String(localized: "Today") }
        if store.isYesterday { return String(localized: "Yesterday") }
        let date = store.date ?? store.today
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    private func quickLog(_ kind: QuickLogStrip.Kind) {
        switch kind {
        case .meal: sheet = .meal
        case .water: Task { await store.drinkWater() }
        case .sleep: sheet = .logSleep
        case .weight: sheet = .weight
        case .more: sheet = .more
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case .meal:
            LogFoodSheet(service: NutritionService()) { _ in changed() }
        case .logSleep:
            SleepSheet { request in await store.perform { try await $0.logSleep(request) } }
        case .sleep:
            NavigationStack {
                ScrollView {
                    if let day = store.day { DayCardDetail(kind: .sleep, day: day, store: store).padding(16) }
                }
                .navigationTitle(DayCardKind.sleep.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { self.sheet = nil } } }
            }
            .presentationDetents([.medium, .large])
        case .weight:
            WeightSheet(onSaved: changed)
        case .more:
            QuickAddSheet(store: store)
        case .recovery:
            RecoverySheet(recovery: recovery.recovery)
        case .recap:
            RecapScreen(store: recap)
        case .briefing(let id):
            NavigationStack {
                ReportDetailView(id: id, service: ReportsService(), onChange: changed)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { self.sheet = nil } } }
            }
        }
    }

    /// Something above changed the day; every screen showing it reloads.
    private func changed() { router.dataChanged() }
}

extension TodayView {
    private func loadCards() async {
        if live.isToday { cardsDate = live.date }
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
