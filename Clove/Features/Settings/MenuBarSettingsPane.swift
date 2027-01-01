import SwiftUI

/// Clove's menu, the arrow that hides other icons, and which tools get their own.
struct MenuBarSettingsPane: View {
    @Environment(AppModel.self) private var model
    private let status = MenuBarShelf.Status.shared
    @State private var hidesNowPlaying = false

    var body: some View {
        @Bindable var settings = model.settings
        let tabs = settings.stripTabs

        SettingsPage {
            Section {
                if settings.accessMode == .notch {
                    SettingsToggle(
                        title: "Show Clove in the menu bar",
                        hint: "Click it for a menu with search and your tools",
                        symbol: "menubar.arrow.down.rectangle", tint: Palette.Vivid.blue,
                        isOn: $settings.menuBarIcon
                    )
                }
                if settings.showsMenuBarIcon {
                    Picker(selection: $settings.menuBarStat) {
                        ForEach(MenuBarStat.allCases) { stat in
                            Text(stat.title).tag(stat)
                        }
                    } label: {
                        SettingsLabel(title: "Next to the icon", hint: "A number you can check at a glance", symbol: "number", tint: Color(white: 0.45))
                    }
                }
            } header: {
                Text("Clove's Menu")
            }

            Section {
                SettingsToggle(
                    title: "Tuck icons behind an arrow",
                    hint: "Click the arrow, or any empty part of the menu bar, to see them",
                    symbol: "chevron.left", tint: Palette.Vivid.blue,
                    isOn: $settings.menuBarHidesIcons
                )
                if settings.menuBarHidesIcons {
                    MenuBarBoardView()
                    if let problem = status.problem, problem != .iconsBetween || AccessibilityAccess.isGranted == false {
                        SettingsRow(title: problem.title, note: problem.advice, symbol: "exclamationmark.triangle.fill", tint: Palette.Vivid.yellow) { EmptyView() }
                    }
                }
            } header: {
                SettingsHeader(title: "Your Icons", info: "Everything left of the arrow tucks away. Click an icon to send it across. Click the arrow, or any empty part of the menu bar, to see tucked icons. They tuck away again on their own. Turn this off or quit Clove and every icon comes back.")
            }

            if LiveActivities.areInMenuBar {
                Section {
                    SettingsToggle(
                        title: "Now Playing in the notch",
                        hint: "The song or video, with play and skip, on the Now board",
                        symbol: "play.circle", tint: Palette.Vivid.pink,
                        isOn: settings.sectionBinding(.playing)
                    )
                    SettingsRow(
                        title: "Hide it from the menu bar",
                        note: "Live Activities › Now Playing",
                        symbol: "menubar.rectangle", tint: Color(white: 0.45)
                    ) {
                        HStack(spacing: 10) {
                            if hidesNowPlaying { StatusBadge(text: "Hidden") }
                            Button("System Settings…") { LiveActivities.openSettings() }
                                .controlSize(.small)
                        }
                    }
                } header: {
                    SettingsHeader(title: "Live Activities", info: "macOS draws these pills itself, and only System Settings can turn them off. You do it once.")
                }
                .onAppear { hidesNowPlaying = LiveActivities.isNowPlayingHidden() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    hidesNowPlaying = LiveActivities.isNowPlayingHidden()
                }
            }

            Section {
                ReorderableRows(items: settings.menuBarShortcutOrder) { shortcut in
                    Toggle(isOn: settings.menuBarShortcutBinding(shortcut)) {
                        SettingsLabel(title: shortcut.title, hint: shortcut.detail(tabs: tabs), symbol: shortcut.symbol, tint: shortcut.tint)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            } header: {
                SettingsHeader(title: "Shortcuts", info: "Each one gets its own icon, and a place at the top of Clove's menu.")
            }
        }
    }
}

/// Your own icons, in two rows: the ones you always see, and the ones behind
/// the arrow. Click one to send it to the other row.
struct MenuBarBoardView: View {
    private let board = MenuBarBoard.shared
    @State private var isAllowed = AccessibilityAccess.isGranted

    var body: some View {
        Group {
            if isAllowed {
                VStack(alignment: .leading, spacing: 14) {
                    row("Always in view", symbol: "eye", icons: board.icons.filter { !$0.isTucked }, empty: "Click an icon below to bring it here")
                    Divider()
                    row("Behind the arrow", symbol: "chevron.left", icons: board.icons.filter(\.isTucked), empty: "Click an icon above to tuck it away")
                    if let name = board.refused {
                        Text("\(name) didn't move. Hold ⌘ and drag it across the line yourself.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
                .animation(.spring(response: 0.34, dampingFraction: 0.78), value: board.icons.map(\.isTucked))
            } else {
                SettingsRow(
                    title: "Pick icons with a click",
                    note: "Or hold ⌘ and drag them past the line",
                    symbol: "hand.raised.fill", tint: Palette.Vivid.yellow
                ) {
                    Button("Allow…") {
                        PermissionGuide.shared.show(.accessibility)
                    }
                    .controlSize(.small)
                }
            }
        }
        .onAppear { board.open() }
        .onDisappear { board.close() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isAllowed = AccessibilityAccess.isGranted
            board.refreshSoon()
        }
    }

    private func row(_ title: String, symbol: String, icons: [MenuBarIcon], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: symbol).accessibilityHidden(true)
                Text(title)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            if icons.isEmpty {
                // An empty slot, the size of the icon that would fill it.
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .overlay {
                        if board.hasLoaded {
                            Image(systemName: "plus").foregroundStyle(.tertiary)
                        } else {
                            Loader()
                        }
                    }
                    .frame(width: 74, height: 58)
                    .help(empty)
                    .accessibilityElement()
                    .accessibilityLabel(board.hasLoaded ? empty : "Looking at your menu bar")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(icons) { icon in
                        MenuBarIconTile(icon: icon, isMoving: board.moving == icon.id) { board.toggle(icon) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MenuBarIconTile: View {
    let icon: MenuBarIcon
    let isMoving: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                if let symbol = icon.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: 28, height: 28)
                } else {
                    Image(nsImage: NSRunningApplication(processIdentifier: icon.pid)?.icon ?? NSImage())
                        .resizable()
                        .frame(width: 28, height: 28)
                }
                Text(icon.name)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .padding(.horizontal, 4)
            .background(Color.primary.opacity(isHovered ? 0.08 : 0), in: .rect(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if isHovered {
                    Image(systemName: icon.isTucked ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white, Palette.accent)
                        .padding(4)
                }
            }
            .opacity(isMoving ? 0.4 : 1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .help(icon.isTucked ? "Keep \(icon.name) in view" : "Tuck \(icon.name) away")
        .accessibilityLabel(icon.name)
        .accessibilityHint(icon.isTucked ? "Keeps it in view" : "Tucks it behind the arrow")
    }
}
