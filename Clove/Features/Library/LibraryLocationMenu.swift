import SwiftUI

/// Narrows the Skills page to one agent's folder, plugins, or projects.
struct LibraryLocationMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Picker("Location", selection: selection) {
                Text("All Locations").tag(LibraryFilter.all)
                Divider()
                ForEach(model.availableSources, id: \.self) { source in
                    Label("\(source.sectionTitle) (\(model.count(of: .source(source))))", systemImage: source.symbolName)
                        .tag(LibraryFilter.source(source))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(title)
        }
        .fixedSize()
        .help("Show skills from one place")
        .accessibilityLabel("Location")
        .accessibilityValue(title)
    }

    private var title: String {
        if case .source(let source) = model.libraryFilter { source.sectionTitle } else { "All Locations" }
    }

    private var selection: Binding<LibraryFilter> {
        Binding { model.libraryFilter } set: { model.libraryFilter = $0 }
    }
}
