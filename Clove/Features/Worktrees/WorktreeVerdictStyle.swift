import SwiftUI

/// How a verdict reads at a glance: a colour, a symbol, and a few plain words.
extension WorktreeVerdict {
    var tint: Color {
        switch self {
        case .safe: Palette.mint
        case .unsaved: Palette.Vivid.orange
        case .active, .blocked: Palette.inkSecondary
        }
    }

    var symbolName: String {
        switch self {
        case .safe: "checkmark.circle.fill"
        case .active: "clock"
        case .unsaved: "exclamationmark.triangle.fill"
        case .blocked(.inUse): "person.crop.circle"
        case .blocked(.locked): "lock.fill"
        case .blocked(.main): "house"
        }
    }

    /// One or two sentences for the inspector: why it's in this state, and what removing it does.
    var explanation: String {
        switch self {
        case .safe(.missing):
            "Its folder was already deleted. Removing it here only clears it from the project's list."
        case .safe(.merged):
            "All of its work is already in the project. Removing it only frees the space."
        case .safe(.stale(let days)):
            "Nobody has worked here in \(days) days. Its commits stay in the project, so removing it only frees the space."
        case .active:
            "This has recent work that isn't in the project's main branch yet. If you remove the folder, the commits stay in the project."
        case .unsaved:
            "Removing it would lose the work below for good. Commit it first, or make sure you don't need it."
        case .blocked(.inUse(let users)):
            "\(ListFormatter.localizedString(byJoining: users)) is working in this folder. Quit it there first, then check again."
        case .blocked(.locked):
            "Someone locked this one so it isn't removed by accident. To unlock it, run git worktree unlock in Terminal."
        case .blocked(.main):
            "This is the project itself, not a copy."
        }
    }
}

extension GitWorktree {
    /// The project it's a copy of.
    var projectName: String {
        URL(filePath: repositoryURL.path(percentEncoded: false)).lastPathComponent
    }

    /// "~/Developer/clove/.claude/worktrees/fix-nav"
    var displayPath: String {
        url.path(percentEncoded: false).replacing(URL.homeDirectory.path(percentEncoded: false), with: "~/")
    }

    /// Why it can go, and any ignored files that would go with it.
    func safeReason(_ verdict: WorktreeVerdict) -> String {
        let reason = switch verdict {
        case .safe(.missing): "Its folder is already gone"
        case .safe(.stale(let days)): "Untouched for \(days) days"
        default: "Its work is already in the project"
        }
        guard let keeper = ignoredKeepers.first else { return reason }
        let rest = ignoredKeepers.count - 1
        return "\(reason). Also deletes \(keeper)" + (rest > 0 ? " and \(rest) more" : "")
    }

    /// The one thing to sort out before it goes.
    func attentionReason(_ verdict: WorktreeVerdict, mainBranch: String?) -> String {
        switch verdict {
        case .unsaved(.changes(let changes)):
            "Unsaved changes: \(changes.summary)"
        case .unsaved(.detachedCommits(let count)):
            count == 1 ? "1 commit that exists only here" : "\(count) commits that exist only here"
        case .unsaved(.both(let changes, let count)):
            "Unsaved changes: \(changes.summary), plus \(count == 1 ? "1 commit" : "\(count) commits") that exist only here"
        case .blocked(.inUse(let users)):
            "In use by \(ListFormatter.localizedString(byJoining: users))"
        case .blocked(.locked):
            "Locked, so it isn't removed by accident"
        case .active where ahead > 0:
            "\(ahead == 1 ? "1 commit" : "\(ahead) commits") not in \(mainBranch ?? "the main branch") yet"
        default:
            "Worked on recently"
        }
    }
}
