import NorthAPI
import SwiftUI

/// The Plan tab: training, meals and the week, under one switch. It owns the
/// stack and the training data, so a link to a workout lands whichever segment
/// was showing, and switching does not load again.
struct PlanScreen: View {
    @State private var store = TrainingStore(timeZone: { AppTimeZone.current })
    @State private var path = NavigationPath()
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $path) {
            Group {
                switch router.planSegment {
                case .training: TrainingScreen(store: store)
                case .meals: NutritionScreen()
                case .week: WeekScreen(store: store)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaBar(edge: .top) {
                Picker("Plan", selection: $router.planSegment) {
                    ForEach(PlanSegment.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            .navigationTitle("Plan")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: DayRoute.self) { route in
                switch route {
                case .day(let index): DayView(store: store, dayIndex: index)
                case .session(let planID, let index, let weekday):
                    DayView(store: store, dayIndex: index, planID: planID, scheduledWeekday: weekday)
                case .library: ExerciseLibrary(service: store.service)
                case .muscles: MusclesScreen()
                case .formCheck: FormCheckScreen()
                case .history: ActivityHistoryScreen()
                }
            }
            .navigationDestination(for: MealsRoute.self) { route in
                let service = NutritionService()
                switch route {
                case .plans: MealPlansView(service: service)
                case .ingredients: IngredientsView(service: service)
                case .goal: BodyAndGoalScreen()
                case .plan(let id): MealPlanView(store: MealPlanStore(id: id, service: service), service: service)
                }
            }
        }
        .task { await store.load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.load() } }
        }
        // A plan imported here, or anything else saved: the server follows an
        // imported plan, so it is the one load shows.
        .onChange(of: router.dataVersion) { Task { await store.load() } }
        // Back from a day, possibly from finishing its workout: the server
        // now counts that day done, so read the plan again.
        .onChange(of: path.isEmpty) { _, atRoot in
            if atRoot { Task { await store.load() } }
        }
        // A reminder's Start Workout, or a khepri://training link, lands here.
        .onChange(of: router.openTrainingDay, initial: true) { _, day in
            guard let day else { return }
            router.openTrainingDay = nil
            path = NavigationPath([DayRoute.day(day)])
        }
        // A link to Meals or Week shows it, not the workout left open here.
        .onChange(of: router.planLinks) { path = NavigationPath() }
        // Start Today's Workout names no day; the week decides which is next,
        // and the plan's own days when there is no week. The week is read
        // first: a session moved a moment ago, or a new day, changes which one
        // it is, and the workout is credited to the weekday it starts under.
        .task(id: router.opensNextWorkout) {
            guard router.opensNextWorkout != nil else { return }
            await store.load()
            guard !Task.isCancelled, let start = router.opensNextWorkout else { return }
            router.opensNextWorkout = nil
            if let next = store.week?.next {
                router.startsWorkout = start
                path = NavigationPath([DayRoute.session(planID: next.planId, dayIndex: next.dayIndex, weekday: next.weekday)])
            } else if let day = store.plan?.nextDayIndex {
                router.startsWorkout = start
                path = NavigationPath([DayRoute.day(day)])
            }
        }
    }
}

extension PlanSegment {
    var title: String {
        switch self {
        case .training: String(localized: "Training")
        case .meals: String(localized: "Meals", comment: "Segment of the Plan tab")
        case .week: String(localized: "Week", comment: "Segment of the Plan tab")
        }
    }
}
