import NorthAPI
import NorthKit
import SwiftUI

/// The coach wants to change something and waits for a yes.
struct ApprovalCard: View {
    let approval: ToolApproval
    /// The answer is on its way; both buttons wait until it lands.
    let isBusy: Bool
    let onDecide: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // A plate is an answer to their photo, so it isn't put as a request.
            if !approval.isMeal {
                HStack(spacing: 6) {
                    CoachMark()
                    Text("Your coach suggests")
                }
                .font(.subheadline.weight(.semibold))
            }
            ForEach(approval.calls, id: \.summary) { call in
                if let meal = call.meal {
                    MealEstimateSummary(meal: meal)
                } else if let move = call.move {
                    MoveSummary(move: move)
                } else {
                    Text(call.summary)
                        .font(.subheadline)
                }
            }
            if approval.isMeal {
                Text("Something off? Say so, like “the rice was 200 g”.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Dismiss") { onDecide(false) }
                    .buttonStyle(.bordered)
                Button { onDecide(true) } label: {
                    if isBusy {
                        ProgressView().accessibilityLabel(approval.isMeal ? "Adding…" : "Applying…")
                    } else {
                        Text(approval.isMeal ? "Add to Today" : "Apply change")
                    }
                }
                .northProminentButton()
            }
            .disabled(isBusy)
        }
        .northCard()
    }
}

/// One session of this week on a new day: the day it is on, and the day it
/// would move to.
private struct MoveSummary: View {
    let move: Components.Schemas.MoveProposal

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: move.session).font(.north(.headline))
            HStack(spacing: 8) {
                Text(verbatim: WeekdayName.display(move.from)).foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("to")
                Text(verbatim: WeekdayName.display(move.to)).fontWeight(.semibold)
            }
            .accessibilityElement(children: .combine)
            Text("Only this week changes. Your plan stays as it is.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("move-card")
    }
}
