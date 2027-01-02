import NorthAPI
import NorthKit
import SwiftUI

/// The one thing asking for an answer today, in a slim row: the first week's
/// action, the coach's message, a lighter day, or a first step not yet taken.
/// Only the first of them shows, and a tap opens it whole.
struct TodaySlot: View {
    let firstWeek: FirstWeekStore
    let outreach: OutreachStore
    let lighter: LighterDayStore
    let nextStep: TodayNextStep?
    @State private var opened: Kind?
    @Environment(AppRouter.self) private var router

    enum Kind: String, Identifiable {
        case firstWeek, coach, lighter, step
        var id: String { rawValue }
    }

    var body: some View {
        Group {
            switch kind {
            case .firstWeek: firstWeekRow
            case .coach: coachRow
            case .lighter: lighterRow
            case .step: stepRow
            case nil: EmptyView()
            }
        }
        .sheet(item: $opened) { kind in
            NavigationStack {
                ScrollView {
                    Group {
                        switch kind {
                        case .firstWeek: FirstWeekCard(store: firstWeek)
                        case .coach: OutreachCard(store: outreach)
                        case .lighter: LighterDayCard(store: lighter)
                        case .step: EmptyView()
                        }
                    }
                    .padding(16)
                }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { opened = nil } } }
            }
            .presentationDetents([.medium, .large])
        }
        // The review opens as a sheet of its own, over the tab.
        .onChange(of: router.showsFirstWeekReview) { _, shown in if shown { opened = nil } }
    }

    private var kind: Kind? {
        // A message already answered has said its piece; what it did is on the
        // workout card.
        if firstWeek.week?.showsCard == true, firstWeek.week?.done != true || firstWeek.week?.reviewReady == true { return .firstWeek }
        if outreach.message?.actions.isEmpty == false { return .coach }
        if outreach.message?.coversRecovery != true, let day = lighter.day, day.offered || day.tookItLighter { return .lighter }
        // The check-in has its own tile.
        if let nextStep, nextStep.kind != "checkin" { return .step }
        return nil
    }

    @ViewBuilder
    private var firstWeekRow: some View {
        if let week = firstWeek.week {
            SlotRow(
                systemImage: "flag",
                title: week.isOver ? String(localized: "Your first week is done")
                    : String(localized: "Day \(week.day) of \(week.totalDays)", comment: "Title of the first-week card on Today"),
                detail: week.isOver ? String(localized: "See how it went.") : week.action ?? "",
                open: { opened = .firstWeek }
            )
        }
    }

    @ViewBuilder
    private var coachRow: some View {
        if let message = outreach.message {
            SlotRow(
                systemImage: "bubble.left", tint: NorthColor.agent,
                title: String(localized: "From your coach"), detail: message.body, open: { opened = .coach }
            )
            .accessibilityIdentifier("coach-outreach")
        }
    }

    @ViewBuilder
    private var lighterRow: some View {
        if let day = lighter.day {
            SlotRow(
                systemImage: "leaf",
                title: day.offered ? String(localized: "Take today lighter?") : String(localized: "Lighter today"),
                detail: day.offered ? String(localized: "Your recovery is under your usual.") : String(localized: "About 60% of the sets, today only."),
                open: { opened = .lighter }
            )
        }
    }

    @ViewBuilder
    private var stepRow: some View {
        if let nextStep {
            SlotRow(systemImage: "arrow.forward.circle", title: nextStep.title, detail: nextStep.body) {
                if let url = URL(string: nextStep.href) { router.open(url: url) }
            }
        }
    }
}

private struct SlotRow: View {
    let systemImage: String
    var tint: Color = .accentColor
    let title: String
    let detail: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: systemImage).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(.north(.subheadline).weight(.semibold))
                    if !detail.isEmpty {
                        Text(verbatim: detail)
                            .font(.north(.footnote))
                            .foregroundStyle(NorthColor.mutedForeground)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
            .northSurfaceCard(padding: 12)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
