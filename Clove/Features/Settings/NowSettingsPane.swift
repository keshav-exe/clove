import SwiftUI

/// How the Now tab is laid out: which sections show and in what order, which
/// ports are listed, and plan limits.
struct NowSettingsPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings

        SettingsPage {
            Section {
                NowLayoutPreview(
                    sections: settings.boardSections.filter {
                        ($0 != .shortcuts || !settings.boardShortcuts.isEmpty) && ($0 != .limits || settings.showsUsageLimits)
                    },
                    shortcuts: settings.boardShortcuts
                )
                .padding(.vertical, 4)
                ReorderableRows(items: orderBinding) { section in
                    Toggle(isOn: settings.sectionBinding(section)) {
                        SettingsLabel(title: section.title, hint: section.detail, symbol: section.symbol, tint: section.tint)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            } header: {
                SettingsHeader(title: "Sections", info: "A section with nothing in it stays hidden. You can also right-click one in the notch to move or hide it.")
            }

            if settings.boardSections.contains(.shortcuts) {
                Section {
                    ReorderableRows(items: shortcutOrder) { shortcut in
                        Toggle(isOn: settings.shortcutBinding(shortcut)) {
                            SettingsLabel(title: shortcut.title, hint: shortcut.detail, symbol: shortcut.symbol, tint: shortcutTint(shortcut))
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                } header: {
                    Text("Shortcuts")
                }
            }

            Section {
                SettingsToggle(
                    title: "Dev servers",
                    hint: "Node, Vite, Rails, Postgres and anything your agents start",
                    symbol: "globe", tint: Palette.Vivid.green,
                    isOn: $settings.nowShowsDevServers
                )
                SettingsToggle(
                    title: "Ports apps keep open",
                    hint: "Like Raycast, Figma and Docker",
                    symbol: "app.connected.to.app.below.fill", tint: Palette.Vivid.blue,
                    isOn: $settings.nowShowsAppPorts
                )
                SettingsToggle(
                    title: "Ports macOS keeps open",
                    hint: "Like AirPlay Receiver and Continuity",
                    symbol: "apple.logo", tint: Color(white: 0.45),
                    isOn: $settings.nowShowsSystemPorts
                )
                ForEach(settings.hiddenPortOwners, id: \.self) { key in
                    HiddenOwnerRow(key: key)
                }
            } header: {
                SettingsHeader(title: "Ports", info: "Activity always lists every port. To hide one app's ports, hover it in the notch and click Hide.")
            }

            Section {
                SettingsToggle(
                    title: "Plan limits",
                    hint: "How much of your Claude, Codex and Cursor plans you've used, and when it resets",
                    note: "Uses the sign-ins your agents already saved",
                    symbol: "gauge.with.dots.needle.67percent", tint: Palette.Vivid.blue,
                    isOn: $settings.showsUsageLimits
                )
                if settings.showsUsageLimits {
                    ForEach(model.limits.agents, id: \.self) { agent in
                        LimitStatusRow(agent: agent, state: model.limits.states[agent])
                    }
                }
            } header: {
                SettingsHeader(title: "Plan Limits", info: "Only Anthropic, OpenAI and Cursor know how much you've used, so Clove asks them with the sign-ins your agents already saved. Clove keeps those in memory, sends each one only to the company it came from, and never changes them.")
            }
        }
        .task(id: model.settings.showsUsageLimits) {
            if model.settings.showsUsageLimits { await model.limits.refresh() }
        }
    }

    /// Chosen shortcuts in order, then the rest.
    private var shortcutOrder: Binding<[CareShortcut]> {
        let settings = model.settings
        return Binding {
            settings.boardShortcuts + CareShortcut.allCases.filter { !settings.boardShortcuts.contains($0) }
        } set: { order in
            settings.boardShortcuts = order.filter { settings.boardShortcuts.contains($0) }
        }
    }

    /// Ones that run in place in one colour, ones that open a page in another.
    private func shortcutTint(_ shortcut: CareShortcut) -> Color {
        if shortcut.needsConfirm { return Palette.Vivid.red }
        return shortcut.destination == nil ? Palette.Vivid.cyan : Palette.Vivid.blue
    }

    /// Shown sections in order, then the hidden ones, so each has a row to drag.
    private var orderBinding: Binding<[NowSection]> {
        let settings = model.settings
        return Binding {
            settings.boardSections + NowSection.allCases.filter { !settings.boardSections.contains($0) }
        } set: { order in
            settings.boardSections = order.filter { settings.boardSections.contains($0) }
        }
    }
}

private struct HiddenOwnerRow: View {
    @Environment(AppModel.self) private var model
    let key: String

    var body: some View {
        LabeledContent {
            Button("Show Again") {
                withAnimation { model.settings.hiddenPortOwners.removeAll { $0 == key } }
            }
            .controlSize(.small)
        } label: {
            HStack(spacing: 10) {
                if key.hasSuffix(".app") {
                    Image(nsImage: AppIconCache.icon(key))
                        .resizable()
                        .frame(width: 22, height: 22)
                } else {
                    SettingsIcon(symbol: "gearshape.fill", tint: Color(white: 0.45))
                }
                Text(key.hasSuffix(".app") ? RunningScanner.appName(key) : key)
                Image(systemName: "eye.slash")
                    .foregroundStyle(.secondary)
                    .help("Hidden from Now")
                    .accessibilityLabel("Hidden from Now")
            }
        }
    }
}

private struct LimitStatusRow: View {
    let agent: LimitsAgent
    let state: UsageLimitsStore.State?

    var body: some View {
        LabeledContent {
            switch state {
            case .loaded(let limits):
                if let window = limits.windows.first {
                    StatusBadge(text: "\(Int(window.usedPercent.rounded()))% of \(window.title.lowercased()) used", tint: Palette.mint)
                }
            case .failed(let failure):
                StatusBadge(text: failure == .expired ? "Sign-in expired" : "Not connected", tint: Palette.Vivid.yellow)
                    .help(failure.message)
            case .loading, nil:
                Loader()
            }
        } label: {
            HStack(spacing: 10) {
                Image(nsImage: agent.icon)
                    .resizable()
                    .frame(width: 22, height: 22)
                Text([agent.title, state?.limits?.plan].compactMap(\.self).joined(separator: " "))
            }
        }
    }
}
