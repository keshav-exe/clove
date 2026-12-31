import Foundation
import Observation

/// Every repo's worktrees, what each is safe to do with, and removing them.
@MainActor
@Observable
final class WorktreeStore {
    struct RemovalResult: Sendable {
        let count: Int
        let bytes: Int64
    }

    private(set) var repositories: Loadable<[GitRepository]> = .idle
    /// The worktree open in the inspector.
    var selection: GitWorktree.ID?
    var failure: ManagerFailure?
    private(set) var isRemoving = false
    private(set) var lastResult: RemovalResult?

    func scanIfNeeded(projectContainers: [URL]) async {
        guard repositories.value == nil, !repositories.isLoading else { return }
        await scan(projectContainers: projectContainers)
    }

    func scan(projectContainers: [URL]) async {
        if repositories.value == nil {
            repositories = .loading
        }
        show(await WorktreeScanner.scan(projectContainers: projectContainers))
    }

    func show(_ found: [GitRepository]) {
        repositories = .loaded(found)
        let ids = Set(found.flatMap(\.worktrees).map(\.id))
        if let selection, !ids.contains(selection) { self.selection = nil }
    }

    /// Linked worktrees across every repo, main checkouts left out.
    var linked: [GitWorktree] {
        (repositories.value ?? []).flatMap(\.linked)
    }

    var selected: GitWorktree? {
        guard let selection else { return nil }
        return repositories.value?.lazy.flatMap(\.worktrees).first { $0.id == selection }
    }

    func repository(of worktree: GitWorktree) -> GitRepository? {
        let path = StorageSafety.trimmedPath(worktree.repositoryURL)
        return repositories.value?.first { $0.worktrees.contains { $0.id == worktree.id } || StorageSafety.trimmedPath($0.url) == path }
    }

    func verdict(for worktree: GitWorktree) -> WorktreeVerdict {
        WorktreeSafety.verdict(for: worktree)
    }

    var safe: [GitWorktree] {
        linked.filter { verdict(for: $0).isSafe }
    }

    /// Everything that isn't safe: work that could be lost first, then recent
    /// work, then the ones that can't go right now.
    var needsAttention: [GitWorktree] {
        func rank(_ worktree: GitWorktree) -> Int? {
            switch verdict(for: worktree) {
            case .safe: nil
            case .unsaved: 0
            case .active: 1
            case .blocked: 2
            }
        }
        return linked
            .compactMap { worktree in rank(worktree).map { ($0, worktree) } }
            .sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1.bytes > $1.1.bytes }
            .map(\.1)
    }

    // MARK: - Removing

    /// Removes each with `git worktree remove`, forcing only the ones whose
    /// loss the person confirmed, then scans again.
    func remove(_ worktrees: [GitWorktree], projectContainers: [URL]) async {
        let removable = worktrees.filter { verdict(for: $0).isRemovable }
        guard !removable.isEmpty, !isRemoving else { return }
        isRemoving = true
        defer { isRemoving = false }

        var removed: [GitWorktree] = []
        var problems: [String] = []
        for worktree in removable {
            if let problem = await WorktreeScanner.remove(worktree, force: verdict(for: worktree).needsForce) {
                problems.append("\(worktree.name): \(problem)")
            } else {
                removed.append(worktree)
            }
        }
        if !removed.isEmpty {
            lastResult = RemovalResult(count: removed.count, bytes: removed.reduce(0) { $0 + $1.bytes })
        }
        if !problems.isEmpty {
            failure = ManagerFailure(
                title: problems.count == 1 ? "Couldn't remove a worktree" : "Couldn't remove \(problems.count) worktrees",
                message: problems.joined(separator: "\n")
            )
        }
        await scan(projectContainers: projectContainers)
    }

    func dismissResult() {
        lastResult = nil
    }
}
