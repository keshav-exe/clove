import Foundation
import Observation

@MainActor
@Observable
final class LauncherModel {
    var query = "" {
        didSet { if query != oldValue { search() } }
    }
    private(set) var results: [LauncherItem] = []
    private(set) var selection = 0
    /// The result waiting for a second Return, since it deletes something.
    private(set) var armed: LauncherItem.ID?
    private(set) var busy: LauncherItem.ID?
    /// How a task went, on its own row.
    private(set) var said: [LauncherItem.ID: String] = [:]
    /// Bumped on every opening, to put the cursor back in the field.
    private(set) var openings = 0

    @ObservationIgnored var onClose: () -> Void = {}
    @ObservationIgnored var onPage: (SidebarItem) -> Void = { _ in }
    @ObservationIgnored var onCommand: (LauncherCommand) -> Void = { _ in }
    @ObservationIgnored var onArrangement: (SavedArrangement) -> Void = { _ in }
    @ObservationIgnored var onInsert: (String) -> Void = { _ in }
    @ObservationIgnored var iconsAreHidden: () -> Bool? = { nil }

    private let model: AppModel
    private let storage: StorageStore
    /// Built on opening; only skills are matched against live data.
    @ObservationIgnored private var items: [LauncherItem] = []

    init(model: AppModel, storage: StorageStore? = nil) {
        self.model = model
        self.storage = storage ?? model.storage
    }

    var selected: LauncherItem? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    var foundNothing: Bool {
        results.isEmpty && !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func prepare() {
        openings += 1
        armed = nil
        said = [:]
        items = makeItems()
        query = ""
        search()
        guard !model.didScan else { return }
        Task {
            await model.startIfNeeded()
            items = makeItems()
            search()
        }
    }

    func move(by offset: Int) {
        guard !results.isEmpty else { return }
        // Round the ends, like Alfred.
        selection = (selection + offset + results.count) % results.count
        armed = nil
    }

    func select(_ item: LauncherItem) {
        guard let index = results.firstIndex(where: { $0.id == item.id }), index != selection else { return }
        selection = index
        armed = nil
    }

    // MARK: - Running

    func run(number: Int, copying: Bool = false) {
        guard results.indices.contains(number - 1) else { return }
        select(results[number - 1])
        run(copying: copying)
    }

    func run(copying: Bool = false) {
        guard let item = selected, busy == nil else { return }
        if armed != item.id { model.settings.launcherPicks[item.id, default: 0] += 1 }
        switch item.action {
        case .page(let page):
            onClose()
            onPage(page)
        case .command(let command):
            onClose()
            onCommand(command)
        case .arrangement(let arrangement):
            onClose()
            onArrangement(arrangement)
        case .group(let name):
            insert(model.skills(inGroup: name), copying: copying)
        case .skill(let skill):
            insert([skill], copying: copying)
        case .care(let shortcut):
            run(shortcut, for: item)
        }
    }

    private func insert(_ skills: [Skill], copying: Bool) {
        guard !skills.isEmpty else { return }
        onClose()
        if copying {
            model.copyReferences(for: skills)
        } else {
            onInsert(skills.map(\.reference).joined(separator: " "))
        }
    }

    private func run(_ shortcut: CareShortcut, for item: LauncherItem) {
        said[item.id] = nil
        if let task = shortcut.task {
            busy = item.id
            Task {
                await model.macCare.runQuick(task)
                let result = model.macCare.quickResults[task]
                finish(item, result?.status == .done ? "Done" : (result?.message ?? "Didn't run"))
            }
            return
        }
        let clean: StorageClean = shortcut == .emptyTrash ? .trash : .caches
        if armed == item.id {
            armed = nil
            busy = item.id
            let bytes = storage.clearableBytes(for: clean)
            Task {
                await storage.clear(clean)
                finish(item, clean == .trash ? "Freed \(StorageFormat.gb(bytes))" : "Moved \(StorageFormat.gb(bytes)) to the Trash")
            }
            return
        }
        busy = item.id
        Task {
            // The size has to be known before asking whether to clear it.
            while storage.isBusy { try? await Task.sleep(for: .milliseconds(150)) }
            await storage.scanIfNeeded()
            guard storage.clearableBytes(for: clean) > 0 else {
                finish(item, clean == .trash ? "The Trash is empty" : "Nothing to clear")
                return
            }
            busy = nil
            // Only if it's still what Return would run.
            if selected?.id == item.id { armed = item.id }
        }
    }

    private func finish(_ item: LauncherItem, _ line: String) {
        busy = nil
        said[item.id] = line
    }

    /// The row's second line: progress, a question, or what it does.
    func detail(for item: LauncherItem) -> String {
        if busy == item.id { return "Working…" }
        if let line = said[item.id] { return line }
        guard armed == item.id, case .care(let shortcut) = item.action else { return item.detail }
        let bytes = StorageFormat.gb(storage.clearableBytes(for: shortcut == .emptyTrash ? .trash : .caches))
        return shortcut == .emptyTrash
            ? "Permanently delete \(bytes)? Press Return again"
            : "Move \(bytes) of caches to the Trash? Press Return again"
    }

    // MARK: - Results

    private func search() {
        selection = 0
        armed = nil
        let skills = SkillSearch.scored(catalog: model.catalog, query: query, userTags: model.userTags)
            // Enough that favourites further down can still rise.
            .prefix(40)
            .map { entry, score in
                (LauncherItem(
                    id: "skill:\(entry.id)", title: entry.displayName,
                    detail: entry.summary.isEmpty ? entry.reference : entry.summary,
                    symbol: "square.stack.3d.up", action: .skill(entry.primary)
                ), score)
            }
        results = LauncherSearch.results(query: query, items: items, skills: Array(skills), picks: model.settings.launcherPicks)
    }

    private func makeItems() -> [LauncherItem] {
        let pages = ClovePage.all.map {
            LauncherItem(id: "page:\($0.title)", title: $0.title, symbol: $0.symbol, keywords: $0.keywords, action: .page($0.destination))
        }
        let care: [LauncherItem] = [
            (CareShortcut.emptyTrash, ["bin", "delete"]),
            (.clearCaches, ["clean", "space"]),
            (.flushDNS, ["network", "internet"]),
            (.refreshThumbnails, ["quicklook", "icons"]),
        ].map { shortcut, keywords in
            LauncherItem(id: "care:\(shortcut.rawValue)", title: shortcut.title, symbol: shortcut.symbol, keywords: keywords, action: .care(shortcut))
        }
        let hidden = iconsAreHidden()
        let commands = LauncherCommand.allCases.filter { $0 != .toggleIcons || hidden != nil }.map {
            LauncherItem(id: "command:\($0.rawValue)", title: $0.title(iconsAreHidden: hidden ?? false), symbol: $0.symbol, keywords: $0.keywords, action: .command($0))
        }
        let groups = model.allGroups.compactMap { name -> LauncherItem? in
            let count = model.skills(inGroup: name).count
            guard count > 0 else { return nil }
            return LauncherItem(id: "group:\(name)", title: name, detail: "\(count) skill\(count == 1 ? "" : "s")", symbol: "folder", keywords: ["group"], action: .group(name))
        }
        let arrangements = model.settings.windowArrangements.map {
            LauncherItem(id: "windows:\($0.id)", title: $0.name, symbol: "macwindow.on.rectangle", keywords: ["windows", "arrangement", "layout", "workspace"] + $0.apps, action: .arrangement($0))
        }
        return pages + care + commands + arrangements + groups
    }
}
