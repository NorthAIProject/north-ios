import NorthAPI
import SwiftUI

/// Plan → Week: which days train this week, and the review that sets the next.
struct WeekScreen: View {
    let store: TrainingStore
    @Environment(AppRouter.self) private var router
    @State private var editing = false

    var body: some View {
        List {
            if let week = store.week, let plan = store.plan {
                WeekSection(week: week, followedPlanID: plan.id) { editing = true }
            } else if store.phase == .loading {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            } else {
                Section {
                    Text("Follow a training plan and its week shows here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                // A sheet rather than a pushed screen: the Sunday nudge opens
                // the same flow over whatever tab is showing.
                Button { router.open(.weeklyReview) } label: {
                    SubtitledLabel(
                        "Plan the week", "Look back, pick priorities, set the load",
                        systemImage: "calendar.badge.checkmark", opensSheet: true
                    )
                }
                .foregroundStyle(.primary)
                .accessibilityIdentifier("plan-the-week")
            }
        }
        .refreshable { await store.load() }
        .sheet(isPresented: $editing) { WeekEditorSheet(store: store) }
    }
}
