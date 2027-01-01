import SwiftUI

struct DiscoverDetail: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let skill = model.marketplace.selectedSkill {
                MarketplaceSkillView(skill: skill)
                    .id(skill.id)
            } else {
                CalmEmptyState(
                    title: "Pick a skill to read",
                    message: "See its SKILL.md and security audits, and install it."
                ) {
                    DiscoverArt()
                }
            }
        }
    }
}
