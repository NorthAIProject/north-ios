import SwiftUI

/// What the person set out to do and what was written down about it, above the
/// numbers.
struct ProgressLinks: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        Section {
            link(.goals, "Goals", "What you are working towards", systemImage: "target")
            link(.progressCheck, "Progress check", "Photos, measurements and how they change", systemImage: "ruler")
            link(.reports, "Reports", "Your weeks, written up by the coach", systemImage: "doc.text")
            link(.checkIns, "Check-in history", "Mood, energy and wins, day by day", systemImage: "checkmark.circle")
            Button { router.open(.horizon) } label: {
                SubtitledLabel("Horizon", "Where your training is heading", systemImage: "binoculars", opensSheet: true)
            }
            .tint(.primary)
            .accessibilityIdentifier("insights-horizon")
        }
    }

    private func link(
        _ section: ProgressSection, _ title: LocalizedStringKey, _ subtitle: LocalizedStringKey, systemImage: String
    ) -> some View {
        NavigationLink(value: section) { SubtitledLabel(title, subtitle, systemImage: systemImage) }
            .accessibilityIdentifier("progress-\(section.rawValue)")
    }
}
