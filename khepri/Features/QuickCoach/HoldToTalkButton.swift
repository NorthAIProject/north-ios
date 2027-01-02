import SwiftUI

/// The microphone in Today's top bar. Held, it opens the quick coach and
/// listens until the finger comes up. A tap opens it to type in.
struct HoldToTalkButton: View {
    let onHoldBegan: () -> Void
    let onHoldEnded: () -> Void
    /// Also VoiceOver's way in: it cannot hold and speak.
    let onTap: () -> Void

    /// Long enough that a tap never opens the microphone.
    private static let holdThreshold: Duration = .milliseconds(350)
    /// A finger that slid this far was not tapping.
    private static let tapSlop: CGFloat = 12

    // Resets when a gesture is cancelled as well as when it ends. `onEnded` does
    // not run on a cancel (a call, Control Center), which would leave the
    // microphone on. It can't be the only signal: a quick tap begins and ends
    // within one update, so it is never seen to change.
    @GestureState private var touching = false
    @State private var pressed = false
    @State private var slid = false
    @State private var holding = false
    @State private var holdTimer: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: touching ? "mic.fill" : "mic")
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .scaleEffect(touching && !reduceMotion ? 0.92 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.4), value: touching)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { value in
                        if !pressed { touchBegan() }
                        if abs(value.translation.width) > Self.tapSlop || abs(value.translation.height) > Self.tapSlop {
                            slid = true
                        }
                    }
                    .onEnded { _ in touchEnded() }
            )
            .onChange(of: touching) { _, touching in
                if !touching { touchEnded() }
            }
            .onDisappear { touchEnded() }
            .accessibilityElement()
            .accessibilityLabel("Ask your coach")
            .accessibilityHint("Touch and hold to speak")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }
            .accessibilityIdentifier("hold-to-talk")
    }

    private func touchBegan() {
        pressed = true
        slid = false
        holdTimer = Task {
            guard (try? await Task.sleep(for: Self.holdThreshold)) != nil else { return }
            holding = true
            onHoldBegan()
        }
    }

    private func touchEnded() {
        guard pressed else { return }
        pressed = false
        holdTimer?.cancel()
        holdTimer = nil
        if holding {
            holding = false
            onHoldEnded()
        } else if !slid {
            onTap()
        }
    }
}
