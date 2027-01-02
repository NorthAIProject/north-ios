import NorthAPI
import NorthKit
import SwiftUI

/// A chat nobody has written in yet: where the day stands, and what might be
/// worth asking about it, both from the server's live day.
struct NewChatView: View {
    let isReflection: Bool
    let day: DayServicing
    let ask: (String) -> Void

    @State private var live: DaySnapshot?

    init(isReflection: Bool, day: DayServicing = DayService(), ask: @escaping (String) -> Void) {
        self.isReflection = isReflection
        self.day = day
        self.ask = ask
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(isReflection ? "What is on your mind?" : "What do you need?")
                        .font(.north(.title2).weight(.semibold))
                    if isReflection {
                        Text("Say it as it comes. Your coach asks, and sums it up when you are done.")
                            .foregroundStyle(.secondary)
                    } else if let summary = live?.summary, !summary.isEmpty {
                        Text(verbatim: summary)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("coach-day")
                    }
                }
                if !isReflection, let prompts = live?.coachPrompts, !prompts.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(prompts, id: \.self) { prompt in
                            Button { ask(prompt) } label: {
                                Text(verbatim: prompt)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: NorthRadius.medium, style: .continuous))
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("coach-prompt")
                        }
                    }
                }
            }
            .font(.north(.subheadline))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        // A day that does not load leaves the question alone: asking still works.
        .task { if !isReflection { live = try? await day.live(nil) } }
    }
}
