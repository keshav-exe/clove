import SwiftUI

struct LibraryDetail: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let entry = model.librarySelectedEntry {
                SkillDetailView(entry: entry)
            } else {
                CalmEmptyState(
                    title: "Pick a skill",
                    message: "See what it does and where it's installed."
                ) {
                    SkillsArt()
                }
            }
        }
    }
}
