import Foundation

/// Things the launcher does that aren't a page, a skill or a care task.
enum LauncherCommand: String, CaseIterable, Sendable {
    case openPanel
    case toggleIcons
    case snapNext
    case arrangeWindows
    case stackWindows, columnWindows, gridWindows
    case fillScreen, centreWindow, leftHalf, rightHalf, nextDisplay
    case saveWindows
    case putWindowsBack
    case newSkill
    case settings
    case checkForUpdates
    case quit

    var symbol: String {
        switch self {
        case .openPanel: "macwindow"
        case .toggleIcons: "menubar.rectangle"
        case .snapNext: "rectangle.split.2x1"
        case .arrangeWindows: "rectangle.3.group"
        case .stackWindows: "rectangle.leadinghalf.inset.filled"
        case .columnWindows: "rectangle.split.3x1"
        case .gridWindows: "rectangle.split.2x2"
        case .fillScreen: "rectangle.inset.filled"
        case .centreWindow: "rectangle.center.inset.filled"
        case .leftHalf: "rectangle.lefthalf.filled"
        case .rightHalf: "rectangle.righthalf.filled"
        case .nextDisplay: "display.2"
        case .saveWindows: "square.and.arrow.down"
        case .putWindowsBack: "arrow.uturn.backward"
        case .newSkill: "doc.badge.plus"
        case .settings: "gearshape"
        case .checkForUpdates: "arrow.down.circle"
        case .quit: "power"
        }
    }

    var keywords: [String] {
        switch self {
        case .openPanel: ["notch"]
        case .toggleIcons: ["menu bar", "bartender"]
        case .snapNext: ["split", "half", "side", "tile"]
        case .arrangeWindows: ["tile", "grid", "all"]
        case .stackWindows: ["layout", "tile", "stack"]
        case .columnWindows: ["layout", "tile", "thirds"]
        case .gridWindows: ["layout", "tile", "quarters", "2x2", "corners"]
        case .fillScreen: ["maximize", "full", "window"]
        case .centreWindow: ["center", "middle"]
        case .leftHalf, .rightHalf: ["window", "snap", "side"]
        case .nextDisplay: ["monitor", "screen", "move"]
        case .saveWindows: ["arrangement", "layout", "workspace"]
        case .putWindowsBack: ["undo", "restore"]
        case .newSkill: ["create", "write"]
        case .settings: ["preferences", "options"]
        case .checkForUpdates: ["version"]
        case .quit: ["exit", "close"]
        }
    }

    func title(iconsAreHidden: Bool) -> String {
        switch self {
        case .openPanel: "Open Panel"
        case .toggleIcons: iconsAreHidden ? "Show Hidden Icons" : "Hide Menu Bar Icons"
        case .snapNext: "Snap Next Window Beside"
        case .arrangeWindows: "Arrange All Windows"
        case .stackWindows: "One Big Window, Two Stacked"
        case .columnWindows: "Windows in Three Columns"
        case .gridWindows: "Windows in a Grid"
        case .fillScreen: "Fill Screen with Window"
        case .centreWindow: "Center Window"
        case .leftHalf: "Left Half"
        case .rightHalf: "Right Half"
        case .nextDisplay: "Send Window to Next Display"
        case .saveWindows: "Save Window Arrangement"
        case .putWindowsBack: "Put Windows Back"
        case .newSkill: "New Skill"
        case .settings: "Settings"
        case .checkForUpdates: "Check for Updates"
        case .quit: "Quit Clove"
        }
    }
}

/// One result in the launcher.
struct LauncherItem: Identifiable, Sendable {
    enum Action: Sendable {
        case page(SidebarItem)
        /// Runs in place, without opening anything.
        case care(CareShortcut)
        case command(LauncherCommand)
        case arrangement(SavedArrangement)
        case group(String)
        case skill(Skill)
    }

    let id: String
    let title: String
    /// Only for what a title can't say, like what a skill does.
    var detail = ""
    let symbol: String
    var keywords: [String] = []
    let action: Action

    /// Typed into the app you came from, so ⌥↩ can copy it instead.
    var isInsertable: Bool {
        switch action {
        case .group, .skill: true
        case .page, .care, .command, .arrangement: false
        }
    }
}

/// Matching and order, kept apart from the window so it can be tested.
enum LauncherSearch {
    /// As many as ⌘1 to ⌘9 can reach, so the list never scrolls.
    static let limit = 9

    static func results(
        query: String,
        items: [LauncherItem],
        skills: [(LauncherItem, Int)],
        picks: [String: Int]
    ) -> [LauncherItem] {
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return [] }
        let matches = items.compactMap { item in score(item, query: typed).map { (item, $0) } } + skills
        return matches.enumerated()
            .map { (index: $0.offset, item: $0.element.0, score: $0.element.1 + boost(picks[$0.element.0.id])) }
            // Ties keep their order: Clove's own actions, then skills.
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
            .prefix(limit)
            .map(\.item)
    }

    /// What you pick often rises, but never past a much better match.
    static func boost(_ picks: Int?) -> Int {
        min(picks ?? 0, 6) * 4
    }

    /// The same scale `SkillSearch` uses, so both kinds sort together.
    static func score(_ item: LauncherItem, query: String) -> Int? {
        let query = fold(query)
        let title = fold(item.title)
        if title == query { return 100 }
        if title.hasPrefix(query) { return 85 }
        let words = title.split(separator: " ")
        if words.contains(where: { $0.hasPrefix(query) }) { return 75 }
        if words.count > 1, String(words.compactMap(\.first)).hasPrefix(query), query.count > 1 { return 70 }
        // "clear ca", "trash empty": every word starts a word somewhere.
        let known = words.map(String.init) + item.keywords.flatMap { fold($0).split(separator: " ").map(String.init) }
        if query.split(separator: " ").allSatisfy({ part in known.contains { $0.hasPrefix(part) } }) { return 55 }
        if query.count > 2, title.contains(query) { return 50 }
        return nil
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}
