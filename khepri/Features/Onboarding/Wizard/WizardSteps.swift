import NorthAPI
import NorthKit
import SwiftUI

struct WelcomeStep: View {
    let model: WizardModel
    let next: () -> Void

    var body: some View {
        WizardChrome(
            headline: model.user.displayName.isEmpty
                ? String(localized: "Welcome to Rumosol")
                : String(localized: "Welcome, \(model.user.displayName)"),
            subhead: String(localized: "A coach that remembers, across your goals, training, health and days. Four questions, then you are in."),
            primary: String(localized: "Get Started"),
            onPrimary: next
        ) {
            // The first meeting: the companion, not the logo.
            KhepriMascot(.idle)
                .frame(width: 180, height: 180)
                .padding(28)
                .background(KhepriMascot.plate, in: Circle())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        }
    }
}

struct FocusAreasStep: View {
    let model: WizardModel
    let next: () -> Void

    var body: some View {
        WizardChrome(
            headline: String(localized: "What should your coach keep in view?"),
            subhead: String(localized: "Pick any. You can change these later."),
            primary: String(localized: "Continue"),
            primaryEnabled: model.canContinue,
            onPrimary: next
        ) {
            VStack(spacing: 0) {
                ForEach(Array(FocusArea.allCases.enumerated()), id: \.element) { index, area in
                    if index > 0 { Divider().padding(.leading, 52) }
                    let selected = model.draft.focusAreas.contains(area)
                    Button {
                        model.toggle(area)
                    } label: {
                        HStack(spacing: 16) {
                            Image(systemName: area.systemImage)
                                .frame(width: 20)
                                .foregroundStyle(NorthColor.signal)
                            Text(area.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected ? AnyShapeStyle(NorthColor.signal) : AnyShapeStyle(.tertiary))
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .sensoryFeedback(.selection, trigger: selected)
                }
            }
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 10))
            FieldError(model.fieldErrors["focus_areas"])
        }
    }
}

struct CoachingStyleStep: View {
    let model: WizardModel
    let next: () -> Void
    @FocusState private var customFocused: Bool

    private var customStyle: Binding<String> {
        Binding(get: { model.draft.customStyle }, set: { model.setCustomStyle($0) })
    }

    var body: some View {
        WizardChrome(
            headline: String(localized: "How should your coach talk to you?"),
            primary: String(localized: "Continue"),
            primaryEnabled: model.canContinue,
            onPrimary: {
                customFocused = false
                next()
            }
        ) {
            VStack(spacing: 0) {
                ForEach(Array(CoachingStyle.allCases.enumerated()), id: \.element) { index, style in
                    if index > 0 { Divider().padding(.leading, 16) }
                    let selected = model.draft.coachingStyle == style
                    Button {
                        model.choose(style)
                        customFocused = style == .custom
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(style.title).foregroundStyle(.primary)
                                Text(style.displayDetail)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(NorthColor.signal)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 10))

            if model.draft.coachingStyle == .custom {
                HStack(alignment: .top) {
                    TextField("For example: blunt, but ask before you push", text: customStyle, axis: .vertical)
                        .lineLimit(3...6)
                        .focused($customFocused)
                    DictationButton(text: customStyle, font: .body)
                }
                .padding(12)
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 10))
            }
            FieldError(model.fieldErrors["coaching_style"])
        }
    }
}

struct FirstGoalStep: View {
    let model: WizardModel
    let next: () -> Void
    @FocusState private var focused: Bool

    private var goal: Binding<String> {
        Binding(get: { model.draft.goal }, set: { model.setGoal($0) })
    }

    private var suggestions: [String] {
        (model.draft.focusAreas.isEmpty ? FocusArea.allCases : model.draft.focusAreas).map(\.example)
    }

    var body: some View {
        WizardChrome(
            headline: String(localized: "Name one goal to start with."),
            subhead: String(localized: "Your coach opens your first conversation with it."),
            primary: String(localized: "Continue"),
            primaryEnabled: model.canContinue,
            isWorking: model.isSubmitting,
            onPrimary: submit
        ) {
            HStack(alignment: .top) {
                TextField("A goal you are working toward", text: goal, axis: .vertical)
                    .lineLimit(1...3)
                    .focused($focused)
                    .submitLabel(.continue)
                    .onSubmit(submit)
                DictationButton(text: goal, font: .body)
            }
            .padding(12)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 10))

            FieldError(model.fieldErrors["goal_title"] ?? model.submitError)

            VStack(alignment: .leading, spacing: 8) {
                Text("Ideas")
                    .northEyebrow()
                ForEach(suggestions, id: \.self) { suggestion in
                    Button(suggestion) { model.setGoal(suggestion) }
                        .font(.subheadline)
                }
            }
            .padding(.top, 12)
        }
        .onAppear { focused = model.draft.goal.isEmpty }
    }

    /// Put the keyboard away first, or it follows onto the next step and
    /// covers its buttons.
    private func submit() {
        focused = false
        next()
    }
}

/// The priming steps only lead forward to the iOS prompt, where the person
/// says yes or no. App Review (5.1.1(iv)) rejects an explanation that can be
/// skipped or that labels its button like the system's "Allow".
struct HealthStep: View {
    let next: () -> Void
    @State private var asking = false

    var body: some View {
        WizardChrome(
            headline: String(localized: "Bring in Apple Health"),
            subhead: String(localized: "Your coach sees workouts, sleep and heart rate next to what you tell it, so advice fits the day you actually had."),
            primary: String(localized: "Continue"),
            isWorking: asking,
            onPrimary: {
                Task {
                    asking = true
                    await Permissions.requestHealth()
                    // Answering the sheet is consent to sync; refused types
                    // simply return nothing.
                    HealthSync.shared.setEnabled(true)
                    HealthBackgroundDelivery.register()
                    Task.detached { _ = try? await HealthSync.shared.syncIfEnabled() }
                    asking = false
                    next()
                }
            }
        ) {
            PrimingList(items: [
                ("figure.run", String(localized: "Workouts and activity"), String(localized: "Steps, active energy and every workout you log.")),
                ("bed.double", String(localized: "Sleep and recovery"), String(localized: "Resting heart rate and HRV, read only.")),
                ("lock", String(localized: "Yours"), String(localized: "Choose exactly what to share on the next screen; change it any time in Settings.")),
            ])
        }
    }
}

/// Shown by onboarding, and on its own to somebody signed in on an install that
/// was never asked.
struct NotificationsStep: View {
    let next: () -> Void
    @Environment(NotificationAccess.self) private var access

    var body: some View {
        WizardChrome(
            headline: String(localized: "A nudge before it matters"),
            subhead: String(localized: "Only reminders about your own day. Nothing promotional."),
            primary: String(localized: "Continue"),
            isWorking: access.isAsking,
            onPrimary: {
                Task {
                    await access.ask()
                    next()
                }
            }
        ) {
            PrimingList(items: [
                ("sun.horizon", String(localized: "Morning check-in"), String(localized: "How you feel today, on training days and rest days alike.")),
                ("figure.strengthtraining.traditional", String(localized: "Before a workout"), String(localized: "At the time you plan it, with a button to start.")),
                ("drop", String(localized: "Care reminders"), String(localized: "Water, meals and habits, at the times you choose.")),
            ])
        }
    }
}

/// Why a permission is worth granting, as a short list.
private struct PrimingList: View {
    let items: [(icon: String, title: String, body: String)]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 { Divider().padding(.leading, 52) }
                HStack(alignment: .top, spacing: 16) {
                    Image(systemName: item.icon)
                        .frame(width: 20)
                        .foregroundStyle(NorthColor.signal)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                        Text(item.body)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 10))
    }
}

private struct FieldError: View {
    let message: String?

    init(_ message: String?) { self.message = message }

    var body: some View {
        if let message {
            Label(message, systemImage: "exclamationmark.circle")
                .font(.subheadline)
                .foregroundStyle(NorthColor.destructive)
        }
    }
}
