import NorthKit
import SwiftUI

/// The small purple mark beside something the coach says or will do. The only
/// place its colour appears outside a conversation.
struct CoachMark: View {
    var body: some View {
        Image(systemName: "bubble.left")
            .foregroundStyle(NorthColor.agent)
            .accessibilityHidden(true)
    }
}
