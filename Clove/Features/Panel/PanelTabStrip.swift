import SwiftUI

/// The panel's only navigation: the tab's name on the left, the tabs on the
/// right. In the notch, the notch itself sits between them (`gap`); in the
/// menu bar panel they're simply apart. Everything else is a right-click away.
struct PanelTabStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closePanel) private var closePanel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var gap: CGFloat = 0

    var body: some View {
        let tab = model.settings.currentTab

        HStack(spacing: 0) {
            TabTitle(block: tab) {
                if let destination = tab.destination {
                    openInClove(model, destination, closePanel: closePanel)
                } else {
                    closePanel()
                    ShotputBridge.shared.openSettings()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear
                .frame(width: gap)

            TabScroller(tab: tab)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        // The title's own padding brings it to the island's inset.
        .padding(.horizontal, Metrics.islandInset - 6)
        .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0), value: tab)
    }
}

/// The tab's name. It takes you to the same place in Clove's window.
private struct TabTitle: View {
    let block: PanelBlock
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(block.title)
                    .font(.system(size: 13, weight: .semibold))
                    .contentTransition(.opacity)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .bold))
                    .opacity(isHovered ? 1 : 0)
            }
            .foregroundStyle(isHovered ? .primary : .secondary)
            .padding(.horizontal, 6)
            .frame(height: 24)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .help(block.destination == nil ? "\(block.title) Settings" : "Open \(block.title) in Clove")
    }
}

struct TabButton: View {
    let block: PanelBlock
    let isPicked: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: block.symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isPicked ? AnyShapeStyle(.primary) : AnyShapeStyle(isHovered ? .secondary : .tertiary))
                .frame(width: 28, height: 24)
                .background(Color.primary.opacity(isHovered && !isPicked ? 0.07 : 0), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .accessibilityLabel(block.title)
        .accessibilityAddTraits(isPicked ? [.isSelected] : [])
    }
}

/// An extension's tab: the app's own icon, quiet until it's picked.
struct ExtensionTabButton: View {
    let block: PanelBlock
    let isPicked: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ShotputAppIcon(size: 16)
                .saturation(isPicked || isHovered ? 1 : 0)
                .opacity(isPicked ? 1 : (isHovered ? 0.85 : 0.55))
                .frame(width: 28, height: 24)
                .background(Color.primary.opacity(isHovered && !isPicked ? 0.07 : 0), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .accessibilityLabel(block.title)
        .accessibilityAddTraits(isPicked ? [.isSelected] : [])
    }
}
