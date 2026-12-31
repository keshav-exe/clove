import Foundation
import Testing
@testable import Clove

/// Locations and groups narrow the Skills page; the sidebar has one row for it.
@MainActor
struct SkillsPageTests {
    private func makeModel() -> AppModel {
        let id = UUID().uuidString
        let model = AppModel(
            settings: SettingsStore(defaults: UserDefaults(suiteName: "clove.skills-page.\(id)")!),
            persistence: TagPersistence(fileURL: URL.temporaryDirectory.appending(path: "clove-skills-page-\(id).json"))
        )
        model.skills = ["animations", "swiftui-pro"].map {
            TestSkill.make(name: $0, summary: "Does a thing.", path: "/tmp/\($0)/SKILL.md", directoryName: $0, source: .claude, frontmatterTags: $0 == "swiftui-pro" ? ["swift"] : [])
        }
        return model
    }

    @Test func linksToALocationOrGroupKeepTheSkillsRowSelected() {
        let model = makeModel()
        model.show(.library(.source(.claude)))
        #expect(model.libraryFilter == .source(.claude))
        #expect(model.sidebarSelection == .library(.all))
        model.show(.library(.tag("swift")))
        #expect(model.libraryResults.map(\.displayName) == ["swiftui-pro"])
        #expect(model.sidebarSelection == .library(.all))
        model.show(.discover)
        #expect(model.sidebarSelection == .discover)
    }

    @Test func renamingTheGroupOnScreenKeepsItOnScreen() throws {
        let model = makeModel()
        let skill = try #require(model.skills.first)
        model.addSkillToGroup(skill, group: "Motion")
        model.togglePinGroup("Motion")
        model.show(.library(.tag("Motion")))
        model.renameGroup(from: "Motion", to: "Design")
        #expect(model.libraryFilter == .tag("Design"))
        #expect(model.libraryResults.map(\.displayName) == ["animations"])
        #expect(model.pinnedGroups == ["Design"])
        model.deleteGroup("Design")
        #expect(model.libraryFilter == .all)
        #expect(!model.allGroups.contains("Design"))
    }

    @Test func groupsFromSkillFilesAreNotClovesToChange() throws {
        let model = makeModel()
        #expect(model.allGroups == ["swift"])
        #expect(!model.isGroupEditable("swift"))
        model.addSkillToGroup(try #require(model.skills.first), group: "swift")
        #expect(model.isGroupEditable("swift"))
    }
}
