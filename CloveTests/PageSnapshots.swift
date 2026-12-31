import SwiftUI
import Testing
@testable import Clove

/// Renders the sidebar, Skills and Worktrees to PNGs when CLOVE_SNAPSHOT_DIR
/// is set, so they can be looked at. Does nothing otherwise.
@MainActor
@Suite(.serialized)
struct PageSnapshots {
    private nonisolated static let directory = ProcessInfo.processInfo.environment["CLOVE_SNAPSHOT_DIR"]

    @Test(.enabled(if: directory != nil))
    func sidebar() async throws {
        let model = Self.model()
        model.show(.library(.tag("Design")))
        try await render("sidebar", size: CGSize(width: 240, height: 620), model: model) { LibrarySidebar() }
    }

    @Test(.enabled(if: directory != nil))
    func skills() async throws {
        let size = CGSize(width: 860, height: 900)
        let model = Self.model()
        model.show(.library(.all))
        model.librarySelection = model.catalog[2].id
        try await render("skills", size: size, model: model) { LibraryList() }

        model.librarySelection = nil
        model.show(.library(.tag("Design")))
        try await render("skills-group", size: size, model: model) { LibraryList() }
        try await render("skills-narrow", size: CGSize(width: 440, height: 900), model: model) { LibraryList() }

        model.createGroup(named: "Writing")
        model.show(.library(.tag("Writing")))
        try await render("skills-group-empty", size: size, model: model) { LibraryList() }

        model.show(.library(.source(.claude)))
        model.libraryQuery = "kubernetes"
        try await render("skills-no-match", size: size, model: model) { LibraryList() }

        model.libraryQuery = ""
        try await render("group-picker", size: CGSize(width: 300, height: 340), model: model) { GroupMembersPicker(group: "Design").background(Palette.background) }

        model.settings.savedGroupNames = []
        model.userTags = [:]
        model.show(.library(.all))
        try await render("skills-no-groups", size: size, model: model) { LibraryList() }
        model.skills = []
        try await render("skills-empty", size: size, model: model) { LibraryList() }
    }

    @Test(.enabled(if: directory != nil))
    func worktrees() async throws {
        let size = CGSize(width: 860, height: 760)
        let model = Self.model()
        let all = Self.worktrees
        func show(_ worktrees: [GitWorktree]) {
            model.worktrees.show([GitRepository(url: URL(filePath: "/Users/me/Developer/clove"), defaultBranch: "main", worktrees: worktrees)])
        }
        show(all)
        try await render("worktrees", size: size, model: model) { WorktreesPage() }
        try await render("worktrees-narrow", size: CGSize(width: 440, height: 760), model: model) { WorktreesPage() }
        model.worktrees.selection = all[3].id
        try await render("worktree-detail", size: CGSize(width: 400, height: 640), model: model) { WorktreeDetail() }
        show(Array(all.dropFirst(3)))
        try await render("worktrees-none-safe", size: size, model: model) { WorktreesPage() }
        show([])
        try await render("worktrees-empty", size: size, model: model) { WorktreesPage() }
    }

    // MARK: - Drawing

    /// ImageRenderer can't draw lists, so the view is hosted in a window that never comes on screen.
    private func render<Content: View>(_ name: String, size: CGSize, model: AppModel, @ViewBuilder content: () -> Content) async throws {
        let directory = try #require(Self.directory)
        for (scheme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -10_000, y: -10_000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            window.backgroundColor = .windowBackgroundColor
            let host = NSHostingView(rootView: content().environment(model).environment(\.controlActiveState, .key).frame(width: size.width, height: size.height))
            host.sizingOptions = []
            window.contentView = host
            window.setContentSize(size)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(350))
            host.layoutSubtreeIfNeeded()
            let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            let data = try #require(image.representation(using: .png, properties: [:]))
            try data.write(to: URL(filePath: directory).appending(path: "\(name)-\(scheme).png"))
            window.close()
        }
    }

    // MARK: - Sample data

    static func model() -> AppModel {
        let id = UUID().uuidString
        let model = AppModel(
            settings: SettingsStore(defaults: UserDefaults(suiteName: "clove.snapshots.\(id)")!),
            persistence: TagPersistence(fileURL: URL.temporaryDirectory.appending(path: "clove-snapshots-\(id).json"))
        )
        let samples: [(String, String, [SkillSource], String?)] = [
            ("animations", "Easing, duration, and when not to animate. Use when adding or reviewing motion in an interface.", [.claude, .agents, .cursor], "Design"),
            ("code-review", "Reads a diff for bugs before you push.", [.claude], "Shipping"),
            ("color", "Working with colour in OKLCH: scales, contrast, dark mode, and staying inside the gamut.", [.agents], "Design"),
            ("create-skill", "Write a new skill, step by step.", [.cursorBuiltin], nil),
            ("nextjs", "App Router guidance for building production apps.", [.plugin], "Web"),
            ("release-notes", "Turns merged pull requests into notes people want to read.", [.codex, .agents], "Shipping"),
            ("swiftui-pro", "Reviews SwiftUI for modern APIs, accessibility, and performance.", [.claude], "Mac"),
            ("typography", "Type scales, line length, and the small details that make text sit well.", [.agents], "Design"),
            ("untitled", "", [.project], nil),
        ]
        model.skills = samples.flatMap { name, summary, sources, _ in
            sources.map { source in
                TestSkill.make(name: name, summary: summary, path: "/tmp/\(source.rawValue)/\(name)/SKILL.md", directoryName: name, source: source)
            }
        }
        model.didScan = true
        for (name, _, _, group) in samples {
            if let group, let entry = model.catalog.first(where: { $0.displayName == name }) {
                model.addSkillToGroup(entry.primary, group: group)
            }
        }
        model.togglePinGroup("Shipping")
        return model
    }

    private static let worktrees: [GitWorktree] = [
        worktree("claude/fix-sidebar", bytes: 1_240_000_000, ahead: 0, isMerged: true),
        worktree("codex/faster-tests", project: "website", bytes: 412_000_000, days: 41, ahead: 3),
        worktree("claude/new-icon", bytes: 96_000_000, ahead: 0, isMerged: true, keepers: [".env.local"]),
        worktree("claude/notch-colours", bytes: 880_000_000, changes: WorktreeChanges(modified: ["Clove/Notch/NotchView.swift", "Clove/Design/Palette.swift"], untracked: ["notes.md"]), ahead: 2),
        worktree("search-rewrite", project: "website", bytes: 356_000_000, ahead: 5),
        worktree("claude/storage-bar", bytes: 702_000_000, ahead: 1, users: ["Claude Code"]),
    ]

    private static func worktree(
        _ branch: String, project: String = "clove", bytes: Int64, days: Double = 2,
        changes: WorktreeChanges = WorktreeChanges(), ahead: Int, isMerged: Bool = false,
        keepers: [String] = [], users: [String] = []
    ) -> GitWorktree {
        GitWorktree(
            url: URL(filePath: "/Users/me/Developer/\(project)/.claude/worktrees/\(branch)"),
            repositoryURL: URL(filePath: "/Users/me/Developer/\(project)"),
            isMain: false, branch: branch, head: "abc1234", isLocked: false, isMissing: false,
            lastCommit: .now.addingTimeInterval(-days * 86_400), lastCommitSubject: nil,
            changes: changes, ignoredKeepers: keepers, ahead: ahead, behind: 3, isMerged: isMerged,
            users: users, bytes: bytes, agent: "Claude Code"
        )
    }
}
