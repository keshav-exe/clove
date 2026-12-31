import SwiftUI

/// A search field that sits on the page, beside what it searches.
struct LibrarySearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .prose(13)
                .autocorrectionDisabled()
                .onKeyPress(.escape) {
                    guard !text.isEmpty else { return .ignored }
                    text = ""
                    return .handled
                }
            if !text.isEmpty {
                Button("Clear Search", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Palette.surface, in: .rect(cornerRadius: Metrics.controlRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        }
    }
}
