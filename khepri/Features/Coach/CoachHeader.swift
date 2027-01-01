import NorthKit
import SwiftUI

/// The middle of the navigation bar on the Coach tab and in a thread: what is
/// open, and a dot with what the coach is doing.
struct CoachTitle: View {
    let title: String
    let activity: CoachActivity

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 1) {
            Text(verbatim: title)
                .font(.north(.subheadline).weight(.semibold))
                .lineLimit(1)
            HStack(spacing: 5) {
                Circle()
                    .fill(activity.mood.dot)
                    .frame(width: 6, height: 6)
                Text(verbatim: activity.status)
                    .font(.north(.caption))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .contentTransition(reduceMotion ? .identity : .opacity)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: activity)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("coach-header")
    }
}

extension CoachMood {
    /// The status dot. Ready is the quiet state, at work the accent, and amber
    /// when the person has something to do.
    var dot: Color {
        switch self {
        case .idle, .celebrating: NorthColor.success
        case .listening, .working: NorthColor.signal
        case .waiting: NorthColor.warning
        }
    }
}

/// Starts a chat. Held, it offers a reflection too.
struct NewChatButton: View {
    let identifier: String
    let onNew: (_ reflection: Bool) -> Void

    var body: some View {
        Menu {
            Button("New Conversation", systemImage: "bubble.left") { onNew(false) }
            Button("New Reflection", systemImage: "text.book.closed") { onNew(true) }
        } label: {
            Label("New chat", systemImage: "square.and.pencil")
        } primaryAction: {
            onNew(false)
        }
        .accessibilityIdentifier(identifier)
    }
}

enum CoachHeaderMetrics {
    static let ringWidth: CGFloat = 3
    static let idleRingWidth: CGFloat = 2
    static let ringInset: CGFloat = 5
    /// The plate behind the quick coach's mark: a fill that reads on both the
    /// plain and the grouped background.
    static let pill = Color(.secondarySystemFill)
}

/// The ring around the quick coach's mark. Working: an arc going round (a full
/// static ring under Reduce Motion). Listening: a faint full ring.
/// Celebrating: a full ring. Otherwise a thinner ring in the logo's ribbon.
struct CoachRing: View {
    let mood: CoachMood

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch mood {
            case .idle, .waiting:
                Circle().stroke(NorthRibbon.ring, lineWidth: CoachHeaderMetrics.idleRingWidth)
            case .listening:
                Circle().stroke(NorthColor.signal.opacity(0.45), lineWidth: CoachHeaderMetrics.ringWidth)
            case .celebrating:
                Circle().stroke(NorthColor.signal, lineWidth: CoachHeaderMetrics.ringWidth)
            case .working:
                if reduceMotion {
                    Circle().stroke(NorthColor.signal, lineWidth: CoachHeaderMetrics.ringWidth)
                } else {
                    spinningArc
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: mood)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// One turn every 1.4s, driven by the frame clock so it never snaps back.
    private var spinningArc: some View {
        TimelineView(.animation) { context in
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
            ZStack {
                Circle().stroke(NorthColor.signal.opacity(0.18), lineWidth: CoachHeaderMetrics.ringWidth)
                Circle()
                    .trim(from: 0, to: 0.32)
                    .stroke(
                        AngularGradient(colors: [NorthColor.signal.opacity(0), NorthColor.signal], center: .center, startAngle: .degrees(0), endAngle: .degrees(115)),
                        style: StrokeStyle(lineWidth: CoachHeaderMetrics.ringWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(turn * 360))
            }
        }
        .transition(.opacity)
    }
}

extension View {
    /// Holds the flash a reply earns when it ends, then clears it after its
    /// duration so the header settles on Ready.
    func coachFlash(_ flash: Binding<CoachActivity.Flash?>) -> some View {
        task(id: flash.wrappedValue) {
            guard let current = flash.wrappedValue else { return }
            try? await Task.sleep(for: current.duration)
            if !Task.isCancelled, flash.wrappedValue == current { flash.wrappedValue = nil }
        }
    }
}

#Preview("Header states") {
    VStack(spacing: 24) {
        CoachTitle(title: "Coach", activity: .ready)
        CoachTitle(title: "Shoulder pain", activity: .resolve(phase: .replying))
        CoachTitle(title: "Shoulder pain", activity: .resolve(phase: .ready, isListening: true))
        CoachTitle(title: "Shoulder pain", activity: .resolve(phase: .ready, awaitingApproval: true))
    }
}
