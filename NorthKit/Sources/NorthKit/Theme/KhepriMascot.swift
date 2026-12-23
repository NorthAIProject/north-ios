#if canImport(UIKit)
import SwiftUI

/// The Rumosol companion: a small navy robot with gold trim, a solar core in
/// its chest and a glowing orb above its head.
///
/// Only the idle pose is drawn. The other moods are the same art moved and lit
/// differently. The orb washes out on a light ground, so place the mascot on
/// `plate` wherever the background can be light.
///
/// Motion is a slow hover and a pulse of warm light. Both stop under Reduce
/// Motion. The view is decorative: every surface it appears on already says
/// what is happening.
public struct KhepriMascot: View {
    public enum Mood: Sendable, CaseIterable {
        case idle, listening, thinking, success, encouragement, notification, error, sleeping
    }

    /// The dark ground the mascot stands on, the same in light and dark mode:
    /// Midnight to Obsidian, as on the app icon.
    public static let plate = LinearGradient(
        colors: [Color(red: 0.071, green: 0.110, blue: 0.169), Color(red: 0.043, green: 0.067, blue: 0.110)],
        startPoint: .top, endPoint: .bottom
    )

    private let mood: Mood
    private let hovers: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameter hovers: the idle float. Off for small, repeated placements
    ///   such as a list row, where steady motion would distract.
    public init(_ mood: Mood = .idle, hovers: Bool = true) {
        self.mood = mood
        self.hovers = hovers
    }

    public var body: some View {
        image
            .resizable()
            .scaledToFit()
            .rotationEffect(tilt, anchor: .bottom)
            .saturation(mood == .error ? 0.35 : 1)
            .brightness(dimming)
            // Without a trigger the phases cycle for as long as the view is on
            // screen; one phase means it holds still.
            .phaseAnimator(animates ? MascotPhase.allCases : [.rest]) { content, phase in
                content
                    .offset(y: phase.lift)
                    .shadow(color: Self.solarCore.opacity(phase.glow * glowStrength), radius: 14)
            } animation: { _ in
                .easeInOut(duration: 3)
            }
            .accessibilityHidden(true)
    }

    private var image: Image { Image("KhepriMascotIdle", bundle: .module) }

    private var animates: Bool { hovers && !reduceMotion && mood != .sleeping }

    private var tilt: Angle {
        switch mood {
        case .thinking: .degrees(-6)
        case .listening: .degrees(-3)
        case .encouragement: .degrees(4)
        case .error: .degrees(-2)
        default: .zero
        }
    }

    private var dimming: Double {
        switch mood {
        case .sleeping: -0.18
        case .error: -0.1
        default: 0
        }
    }

    private var glowStrength: Double {
        switch mood {
        case .success, .notification: 0.55
        case .listening, .thinking: 0.35
        case .sleeping, .error: 0
        default: 0.2
        }
    }

    /// Solar Core, #FFE0A1.
    private static let solarCore = Color(red: 1, green: 0.878, blue: 0.631)
}

private enum MascotPhase: CaseIterable {
    case rest, rise

    var lift: CGFloat { self == .rise ? -4 : 0 }
    var glow: Double { self == .rise ? 1 : 0.55 }
}

#Preview("Moods") {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))]) {
        ForEach(KhepriMascot.Mood.allCases, id: \.self) { mood in
            VStack {
                KhepriMascot(mood).frame(width: 96, height: 96)
                    .background(KhepriMascot.plate, in: Circle())
                Text(String(describing: mood)).font(.caption)
            }
        }
    }
    .padding()
}
#endif
