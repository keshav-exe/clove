import SwiftUI

struct PanelHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closePanel) private var closePanel
    @FocusState.Binding var focus: PanelFocus?

    var body: some View {
        @Bindable var model = model

        HStack(spacing: Metrics.spacingS) {
            // The notch stays put; only the menu bar's panel moves.
            if model.settings.accessMode != .notch { WindowDragGrip() }

            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField("Search skills", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focus, equals: .search)
                .onSubmit {
                    let flags = NSEvent.modifierFlags
                    model.confirmPanelSelection(
                        option: flags.contains(.option),
                        command: flags.contains(.command),
                        dismiss: closePanel.callAsFunction
                    )
                }
                .accessibilityLabel("Search skills")

            if !model.query.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill", action: model.clearQuery)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
            }

            PanelPinButton()
            PanelMenu()
        }
        .padding(.horizontal, Metrics.islandInset)
        .frame(height: 40)
    }
}
