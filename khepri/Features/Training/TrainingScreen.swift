import NorthAPI
import NorthKit
import SwiftUI

/// Plan → Training: this week's sessions, then the plan being followed day by
/// day, each marked done this week or next as the server counts them.
struct TrainingScreen: View {
    let store: TrainingStore
    @State private var creating = false
    @State private var editingWeek = false
    @State private var importing = false

    var body: some View {
        content
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        NavigationLink(value: DayRoute.library) {
                            Label("Exercise Library", systemImage: "books.vertical")
                        }
                        NavigationLink(value: DayRoute.muscles) {
                            Label("Muscles This Week", systemImage: "figure.stand")
                        }
                        NavigationLink(value: DayRoute.history) {
                            Label("Activity History", systemImage: "clock.arrow.circlepath")
                        }
                        if !store.otherPlans.isEmpty {
                            Menu("Follow Another Plan", systemImage: "arrow.triangle.swap") {
                                ForEach(store.otherPlans, id: \.id) { other in
                                    Button(other.name) { Task { await store.follow(other.id) } }
                                }
                            }
                        }
                        Button("New Plan", systemImage: "plus") { creating = true }
                        Button("Import Plan", systemImage: "doc.badge.plus") { importing = true }
                    } label: {
                        Label("Training Options", systemImage: "ellipsis.circle")
                    }
                }
            }
            .refreshable { await store.load() }
            .sheet(isPresented: $creating) {
                IntakeSheet(service: store.service) { plan in
                    Task { await store.show(plan) }
                }
            }
            .sheet(isPresented: $editingWeek) {
                WeekEditorSheet(store: store)
            }
            .sheet(isPresented: $importing) {
                PlanImportSheet(expecting: .workout)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView {
                Label("Training did not load", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await store.load() } }
            }
        case .empty:
            ContentUnavailableView {
                Label("No plan yet", systemImage: "figure.strengthtraining.traditional")
            } description: {
                Text("Tell your coach what you're training for, how often, and with what. You'll get a plan to follow and adjust.")
            } actions: {
                Button("Create a Plan") { creating = true }
                    .northProminentButton()
                Button("Import a Plan") { importing = true }
            }
            .anchorGuidedTour(.plan)
        case .ready:
            if let plan = store.plan {
                PlanOverview(plan: plan, week: store.week, notice: store.notice) { editingWeek = true }
            }
        }
    }
}

enum DayRoute: Hashable {
    case day(Int)
    /// A session of the week: a day of any saved plan, trained on weekday.
    case session(planID: String, dayIndex: Int, weekday: String)
    case library
    case muscles
    case formCheck
    case history
}

/// This week, then the plan: why it suits the person, then each day.
private struct PlanOverview: View {
    let plan: PlanDetail
    let week: TrainingWeek?
    let notice: String?
    let editWeek: () -> Void

    var body: some View {
        List {
            if let notice {
                Section { Label(notice, systemImage: "arrow.triangle.2.circlepath").font(.subheadline) }
            }

            if let week {
                WeekSection(week: week, followedPlanID: plan.id, edit: editWeek)
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(plan.name)
                        .font(.north(.title2).weight(.semibold))
                    Text("\(plan.weeksTotal) weeks · \(plan.days.count) days a week")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if !plan.rationale.isEmpty {
                        Text(plan.rationale)
                            .font(.subheadline)
                    }
                }
                .padding(.vertical, 4)
                .anchorGuidedTour(.plan)
            }

            Section(week == nil ? String(localized: "Days") : String(localized: "Plan Days")) {
                ForEach(Array(plan.days.enumerated()), id: \.offset) { index, day in
                    NavigationLink(value: DayRoute.day(index)) {
                        TrainingSessionRow(
                            weekday: day.weekday,
                            status: day.status,
                            detail: day.focus,
                            startTime: day.startTime,
                            exerciseCount: day.exercises.count
                        )
                    }
                }
            }

            if !plan.problems.isEmpty {
                Section {
                    ForEach(plan.problems, id: \.self) { problem in
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                    }
                } header: {
                    Text("Worth a look")
                } footer: {
                    Text("Where the plan no longer matches what you asked for. Edits are yours to make; nothing is changed for you.")
                }
            }
        }
    }
}

/// Where a plan day stands this week. The server decides both, from the
/// sessions it has recorded, so the phone and the web always agree.
enum DayStatus: Equatable {
    case completed
    case next
}

extension TrainingDay {
    var status: DayStatus? {
        if completedThisWeek { return .completed }
        if isNext { return .next }
        return nil
    }
}

extension PlanDetail {
    /// The day to train next: the first one not yet done this week, or next
    /// week's first once everything is.
    var nextDayIndex: Int? { days.firstIndex(where: \.isNext) }
}

/// The account's time zone, for scheduling. Kept here rather than read from
/// the device, because plans and reminders follow the account.
enum AppTimeZone {
    @MainActor static var current: TimeZone = .current
}
