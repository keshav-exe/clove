import SwiftUI

/// Extra copies of projects that agents and people left behind: the ones that
/// can go, removed in one step, then the ones with something still in them.
struct WorktreesPage: View {
    @Environment(AppModel.self) private var model

    private var store: WorktreeStore { model.worktrees }

    var body: some View {
        @Bindable var store = model.worktrees
        let safe = store.safe.sorted { $0.bytes > $1.bytes }
        let attention = store.needsAttention

        ListPage(selection: $store.selection, order: (safe + attention).map(\.id)) {
            PageHeader(
                title: "Worktrees",
                summary: "A worktree is an extra copy of a project, usually made by an agent so it can work without touching yours."
            )

            if let result = store.lastResult {
                WorktreesRemovedNotice(result: result, dismiss: store.dismissResult)
            }

            if !safe.isEmpty {
                SafeWorktreesSection(worktrees: safe)
            } else if !attention.isEmpty {
                Card {
                    Label("Nothing to clear. Each of these still has work in it, or is in use.", systemImage: "checkmark.circle.fill")
                        .labelStyle(NoticeLabelStyle())
                        .cardRow()
                }
            }

            if !attention.isEmpty {
                Card(title: "Needs a look first", note: attention.count.formatted()) {
                    ForEach(attention) { worktree in
                        WorktreeRow(worktree: worktree, reason: worktree.attentionReason(store.verdict(for: worktree), mainBranch: store.repository(of: worktree)?.defaultBranch))
                    }
                }
            }
        }
        .navigationTitle("Worktrees")
        .overlay {
            switch store.repositories {
            case .idle, .loading:
                LoadingState(title: "Looking through your projects…")
            case .loaded where store.linked.isEmpty && store.lastResult == nil:
                CalmEmptyState(
                    title: "No worktrees",
                    message: "When an agent makes its own copy of one of your projects, it shows up here, so you can clear it away once the work is done."
                ) {
                    WorktreesArt()
                }
            default:
                EmptyView()
            }
        }
        .toolbar {
            ToolbarItem {
                Button("Check Again", systemImage: "arrow.clockwise", action: rescan)
                    .disabled(store.repositories.isLoading || store.isRemoving)
                    .help("Look through your projects again")
            }
        }
        .task {
            await store.scanIfNeeded(projectContainers: model.settings.scanConfiguration.projectRoots)
        }
    }

    private func rescan() {
        Task { await store.scan(projectContainers: model.settings.scanConfiguration.projectRoots) }
    }
}

/// How much the finished ones hold, the button that removes them all, and
/// which they are.
private struct SafeWorktreesSection: View {
    @Environment(AppModel.self) private var model
    let worktrees: [GitWorktree]

    @State private var isConfirming = false

    var body: some View {
        let store = model.worktrees
        let bytes = worktrees.reduce(Int64(0)) { $0 + $1.bytes }

        Card(title: "Safe to remove", note: worktrees.count.formatted()) {
            HStack(spacing: Metrics.spacingL) {
                Headline(
                    value: bytes > 0 ? "\(bytes.formatted(.byteCount(style: .file))) to free up" : "Ready to tidy up",
                    detail: "Nobody is using these, and every saved change stays in your project."
                )
                if store.isRemoving {
                    Loader()
                }
                Button(worktrees.count == 1 ? "Remove…" : "Remove All…") { isConfirming = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(store.isRemoving)
            }
            .cardRow(vertical: Metrics.spacingL)
            ForEach(worktrees) { worktree in
                WorktreeRow(worktree: worktree, reason: worktree.safeReason(store.verdict(for: worktree)))
            }
        }
        .worktreeRemovalConfirmation(isPresented: $isConfirming, worktrees: worktrees)
    }
}

/// One worktree: its name and project, one reason, and its size.
private struct WorktreeRow: View {
    @Environment(AppModel.self) private var model
    let worktree: GitWorktree
    let reason: String

    @State private var isConfirming = false

    var body: some View {
        @Bindable var store = model.worktrees
        let verdict = store.verdict(for: worktree)

        SelectableRow(id: worktree.id, selection: $store.selection) {
            HStack(spacing: Metrics.spacingM) {
                Image(systemName: verdict.symbolName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(verdict.tint)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(worktree.name)
                            .prose(13, .medium)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("in \(worktree.projectName)")
                            .prose(12)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                    Text(reason)
                        .prose(12)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Metrics.spacingM)
                if worktree.bytes > 0 {
                    Text(worktree.bytes.formatted(.byteCount(style: .file)))
                        .metaLabel(12)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize()
                }
            }
        }
        .help(worktree.displayPath)
        .contextMenu {
            Button("Reveal in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([worktree.url])
            }
            .disabled(worktree.isMissing)
            Divider()
            Button("Remove…", systemImage: "trash", role: .destructive) { isConfirming = true }
                .disabled(!verdict.isRemovable || store.isRemoving)
        }
        .worktreeRemovalConfirmation(isPresented: $isConfirming, worktrees: [worktree])
    }
}

private struct WorktreesRemovedNotice: View {
    let result: WorktreeStore.RemovalResult
    let dismiss: () -> Void

    var body: some View {
        Card {
            HStack(spacing: Metrics.spacingM) {
                Label(message, systemImage: "checkmark.circle.fill")
                    .labelStyle(NoticeLabelStyle())
                Spacer(minLength: 0)
                Button("Done", action: dismiss)
            }
            .cardRow()
        }
    }

    private var message: String {
        let lead = result.count == 1 ? "Removed 1 worktree" : "Removed \(result.count) worktrees"
        return result.bytes > 0 ? "\(lead) and freed \(result.bytes.formatted(.byteCount(style: .file)))." : "\(lead)."
    }
}

private struct NoticeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Metrics.spacingM) {
            configuration.icon
                .font(.system(size: 16))
                .foregroundStyle(Palette.mint)
            configuration.title
                .prose(13)
                .foregroundStyle(Palette.ink)
        }
    }
}

struct WorktreesArt: View {
    var body: some View {
        MockStack {
            MockProcessCard(name: "codex/tests", detail: "my-app · in use by Codex")
        } middle: {
            MockProcessCard(name: "fix-sidebar", detail: "my-app · finished · 41 MB")
        } front: {
            MockProcessCard(name: "claude/new-menu", detail: "my-app · finished · 1.2 GB")
        }
    }
}

struct WorktreesSidebarRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Label("Worktrees", systemImage: "arrow.triangle.branch")
            .badge(badge)
            .tag(SidebarItem.worktrees)
    }

    /// How many can go safely, once a scan has run.
    private var badge: Text? {
        let count = model.worktrees.safe.count
        return count == 0 ? nil : Text(count, format: .number)
    }
}
