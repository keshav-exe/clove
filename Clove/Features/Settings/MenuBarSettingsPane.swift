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
                        subtitle: "Click it for a menu with search and your tools",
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
                        SettingsLabel(title: "Next to the icon", subtitle: "A number you can check at a glance", symbol: "number", tint: Color(white: 0.45))
                    }
                }
            } header: {
                Text("Clove's Menu")
            }

            Section {
                MenuBarPreview(shortcuts: settings.menuBarShortcuts, hidesIcons: settings.menuBarHidesIcons)
                    .padding(.vertical, 4)
                SettingsToggle(
                    title: "Hide icons behind an arrow",
                    subtitle: "Click the arrow to show more or show less",
                    symbol: "chevron.left", tint: Palette.Vivid.blue,
                    isOn: $settings.menuBarHidesIcons
                )
                if settings.menuBarHidesIcons {
                    Picker(selection: $settings.menuBarReveal) {
                        ForEach(MenuBarReveal.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    } label: {
                        SettingsLabel(title: "Peek by", subtitle: "They tuck away when you leave the menu bar", symbol: "eye", tint: Palette.Vivid.violet)
                    }
                    Picker(selection: $settings.menuBarAutoHide) {
                        ForEach(MenuBarAutoHide.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    } label: {
                        SettingsLabel(title: "After clicking the arrow, hide again", subtitle: "Waits while your pointer is in the menu bar", symbol: "timer", tint: Color(white: 0.45))
                    }
                    if let problem = status.problem {
                        SettingsRow(title: problem.title, subtitle: problem.advice, symbol: "exclamationmark.triangle.fill", tint: Palette.Vivid.yellow) { EmptyView() }
                    }
                }
            } header: {
                Text("Hidden Icons")
            } footer: {
                Text("Hold ⌘ and drag an icon to the left of the divider to hide it. Turn this off or quit Clove and every icon comes back.")
                    .settingsFooter()
            }

            if LiveActivities.areInMenuBar {
                Section {
                    SettingsToggle(
                        title: "Now Playing in the notch",
                        subtitle: "The song or video, with play and skip, on the Now board",
                        symbol: "play.circle", tint: Palette.Vivid.pink,
                        isOn: settings.sectionBinding(.playing)
                    )
                    SettingsRow(
                        title: "Hide it from the menu bar",
                        subtitle: "In System Settings, scroll to Live Activities and turn off Now Playing",
                        symbol: "menubar.rectangle", tint: Color(white: 0.45)
                    ) {
                        HStack(spacing: 10) {
                            if hidesNowPlaying { StatusBadge(text: "Hidden") }
                            Button("Open System Settings…") { LiveActivities.openSettings() }
                                .controlSize(.small)
                        }
                    }
                } header: {
                    Text("Live Activities")
                } footer: {
                    Text("macOS draws these pills itself and only lets System Settings turn them off. You do it once. Other apps' Live Activities are listed there too.")
                        .settingsFooter()
                }
                .onAppear { hidesNowPlaying = LiveActivities.isNowPlayingHidden() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    hidesNowPlaying = LiveActivities.isNowPlayingHidden()
                }
            }

            Section {
                ReorderableRows(items: settings.menuBarShortcutOrder) { shortcut in
                    Toggle(isOn: settings.menuBarShortcutBinding(shortcut)) {
                        SettingsLabel(title: shortcut.title, subtitle: shortcut.detail(tabs: tabs), symbol: shortcut.symbol, tint: shortcut.tint)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("Each one gets its own icon, and a place at the top of Clove's menu. Drag to reorder them.")
                    .settingsFooter()
            }
        }
    }
}

/// The right end of the menu bar as it will look: hidden and shown when the
/// arrow is on, or one plain strip.
struct MenuBarPreview: View {
    let shortcuts: [MenuBarShortcut]
    let hidesIcons: Bool

    /// Stand-ins for other apps' icons.
    private static let others = ["cloud", "paperplane", "bell", "camera"]

    var body: some View {
        VStack(spacing: 8) {
            if hidesIcons {
                strip(caption: "Show less", showsOthers: false)
            }
            strip(caption: hidesIcons ? "Show more" : nil, showsOthers: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    private var label: String {
        let tools = shortcuts.isEmpty ? "no Clove shortcuts" : shortcuts.map(\.title).joined(separator: ", ")
        return "Preview: \(tools)" + (hidesIcons ? ", with an arrow that hides other icons" : "")
    }

    private func strip(caption: String?, showsOthers: Bool) -> some View {
        HStack(spacing: 13) {
            if let caption {
                Text(caption)
                    .metaLabel()
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer(minLength: 0)
            if showsOthers {
                ForEach(Self.others, id: \.self) { symbol in
                    Image(systemName: symbol).foregroundStyle(Palette.inkTertiary)
                }
            }
            if hidesIcons {
                if showsOthers {
                    Image(systemName: "line.diagonal").foregroundStyle(Palette.inkTertiary)
                }
                Image(systemName: showsOthers ? "chevron.right" : "chevron.left")
                    .foregroundStyle(Palette.accent)
            }
            ForEach(shortcuts) { shortcut in
                Image(systemName: shortcut.symbol)
            }
            Image(systemName: "wifi")
            Image(systemName: "switch.2")
            Text("9:41").prose(12, .medium)
        }
        .prose(12, .medium)
        .foregroundStyle(Palette.ink)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Palette.surfaceSunken, in: .rect(cornerRadius: Metrics.controlRadius, style: .continuous))
    }
}
