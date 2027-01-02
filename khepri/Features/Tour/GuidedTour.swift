import Foundation
import Observation

/// One stop on the tour: a tab, and what to say about it.
enum TourStep: Int, CaseIterable, Identifiable {
    case today, plan, coach

    var id: Int { rawValue }

    var tab: AppTab {
        switch self {
        case .today: .today
        case .plan: .plan
        case .coach: .coach
        }
    }

    var title: String {
        switch self {
        case .today: String(localized: "Your day, at a glance")
        case .coach: String(localized: "Your coach")
        case .plan: String(localized: "Your plan")
        }
    }

    var message: String {
        switch self {
        case .today: String(localized: "Your workout, your food, water and sleep as they stand now. Log from here, or hold the microphone and say it.")
        case .coach: String(localized: "Every chat in one place. Ask about today, your plan or how your week went. Same coach as Telegram, with more room.")
        case .plan: String(localized: "Your workouts, your meals and the week ahead, in one place.")
        }
    }
}

/// Where a person is on the three-step tour of the app.
///
/// Logic only: the spotlight overlay renders `current`, and nothing here
/// knows about views, so the rules are testable without a screen. Progress is
/// kept per device in `defaults`; the tour describes this app's layout, which
/// the web does not share.
@MainActor
@Observable
final class GuidedTour {
    /// The step being shown, or nil when the tour is not running.
    private(set) var current: TourStep?

    private let defaults: UserDefaults
    private static let finishedKey = "guidedTour.finished"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isFinished: Bool { defaults.bool(forKey: Self.finishedKey) }

    /// Starts the tour for someone who has not finished or skipped it.
    func startIfNeeded() {
        guard !isFinished, current == nil else { return }
        current = TourStep.allCases.first
    }

    /// Replays from the first step, e.g. from Settings → Show me around.
    func restart() async {
        defaults.removeObject(forKey: Self.finishedKey)
        current = TourStep.allCases.first
    }

    func advance() {
        guard let current else { return }
        if let next = TourStep(rawValue: current.rawValue + 1) {
            self.current = next
        } else {
            finish()
        }
    }

    /// Skipping ends the tour for good; Settings can bring it back.
    func skip() {
        finish()
    }

    /// "2 of 3"
    var progressLabel: String? {
        guard let current else { return nil }
        return String(localized: "\(current.rawValue + 1) of \(TourStep.allCases.count)", comment: "Tour progress, e.g. 1 of 3")
    }

    private func finish() {
        current = nil
        defaults.set(true, forKey: Self.finishedKey)
    }
}
