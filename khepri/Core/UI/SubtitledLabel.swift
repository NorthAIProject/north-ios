import SwiftUI

/// A list row that says what is behind it: an icon, a title, and one line
/// under it. `opensSheet` draws the chevron a `NavigationLink` would.
struct SubtitledLabel: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let systemImage: String
    let opensSheet: Bool

    init(_ title: LocalizedStringKey, _ subtitle: LocalizedStringKey, systemImage: String, opensSheet: Bool = false) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.opensSheet = opensSheet
    }

    var body: some View {
        HStack {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: systemImage)
            }
            if opensSheet {
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
