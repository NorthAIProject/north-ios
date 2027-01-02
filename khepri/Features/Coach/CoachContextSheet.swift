import SwiftUI

/// What the coach knows about the person: the facts it keeps, and the
/// documents it may use.
struct CoachContextSheet: View {
    @State var page: CoachContextPage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch page {
                case .memories: MemoriesScreen()
                case .knowledge: KnowledgeScreen()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaBar(edge: .top) {
                Picker("What the coach knows", selection: $page) {
                    Text("Memories").tag(CoachContextPage.memories)
                    Text("Knowledge").tag(CoachContextPage.knowledge)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
