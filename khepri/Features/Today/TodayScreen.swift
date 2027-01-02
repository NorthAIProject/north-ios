import NorthAPI
import NorthKit
import SwiftUI

/// Loads Today and keeps it fresh: on appear, on pull-to-refresh, when the
/// app returns to the foreground or the tab is picked again, since the web or
/// Telegram may have changed it meanwhile, and after any write on this device.
struct TodayScreen: View {
    @State private var today: TodaySnapshot?
    @State private var dayStore: DayStore
    @State private var pickingDate = false
    /// The router's data version the last load started at, so a change this
    /// screen has already caught up with does not load twice.
    @State private var loadedVersion: Int?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @Environment(QuickCoachSession.self) private var quickCoach
    @Environment(AIConsentCenter.self) private var aiConsent

    private let auth: AuthServicing

    init(auth: AuthServicing = AuthService.shared, day: DayServicing = DayService()) {
        self.auth = auth
        _dayStore = State(initialValue: DayStore(service: day, timeZone: { AppTimeZone.current }))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let live = dayStore.live {
                    TodayView(live: live, today: today, store: dayStore)
                } else if let error = dayStore.error {
                    ContentUnavailableView {
                        Label("Today did not load", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Try Again") { Task { await load() } }
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("Today")
            .navigationBarTitleDisplayMode(.inline)
            // The page says its own name, beside the recovery number.
            .toolbar(removing: .title)
            .toolbar { toolbar }
            .navigationDestination(for: FitnessRoute.self) { _ in FitnessScreen() }
            .refreshable { await load() }
        }
        .task(id: router.dataVersion) {
            guard loadedVersion != router.dataVersion else { return }
            await load()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        // The tab bar keeps Today alive, so coming back to it loads nothing
        // by itself.
        .onChange(of: router.selectedTab) { _, tab in
            if tab == .today { Task { await load() } }
        }
        // A write from this screen already reloaded the day; every other
        // screen showing it follows.
        .onChange(of: dayStore.writes) {
            router.dataChanged()
            loadedVersion = router.dataVersion
            Task { await loadToday() }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button { Task { await dayStore.step(-1) } } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Previous day")
            Button { pickingDate = true } label: { Image(systemName: "calendar") }
                .accessibilityLabel("Choose a day")
                .accessibilityIdentifier("today-calendar")
                .popover(isPresented: $pickingDate) {
                    DayPicker(date: dayStore.date ?? dayStore.today) { date in
                        pickingDate = false
                        Task {
                            if let date { await dayStore.go(to: date) } else { await dayStore.goToToday() }
                        }
                    }
                }
            Button { Task { await dayStore.step(1) } } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Next day")
        }
        if aiConsent.choice != .declined {
            ToolbarItem(placement: .topBarTrailing) {
                HoldToTalkButton(
                    onHoldBegan: { quickCoach.holdBegan() },
                    onHoldEnded: { Task { await quickCoach.holdEnded() } },
                    onTap: { quickCoach.openForTyping() }
                )
            }
        }
        ToolbarItem(placement: .topBarTrailing) { NudgesBellButton() }
        ToolbarItem(placement: .topBarTrailing) {
            Button { router.showsSettings = true } label: { Image(systemName: "gearshape") }
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("today-settings")
        }
    }

    private func load() async {
        loadedVersion = router.dataVersion
        // The two load side by side; neither waits for the other.
        async let day: Void = dayStore.load()
        await loadToday()
        await day
    }

    /// Keeps what is on screen if a refresh fails: the day's own numbers do
    /// not depend on it.
    private func loadToday() async {
        if let fresh = try? await auth.today().snapshot { today = fresh }
    }
}

/// A month to jump to a day in, and the way back to today.
private struct DayPicker: View {
    @State var date: Date
    /// Nil goes back to today.
    let onPick: (Date?) -> Void

    var body: some View {
        VStack(spacing: 8) {
            DatePicker("Day", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .onChange(of: date) { _, picked in onPick(picked) }
            Button("Today") { onPick(nil) }
                .buttonStyle(.bordered)
        }
        .padding(16)
        .frame(minWidth: 320)
        .presentationCompactAdaptation(.popover)
    }
}
