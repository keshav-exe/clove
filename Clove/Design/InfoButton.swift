import SwiftUI

/// The longer story behind a title, one click away instead of on the page.
struct InfoButton: View {
    let text: String
    @State private var isShowing = false

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Button("More info", systemImage: "info.circle") { isShowing = true }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            // Bigger to hit than it looks, without moving what's around it.
            .padding(6)
            .contentShape(.rect)
            .padding(-6)
            .popover(isPresented: $isShowing, arrowEdge: .bottom) {
                Text(text)
                    .prose(12)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(Metrics.spacingL)
                    .frame(width: 280, alignment: .leading)
            }
    }
}

extension View {
    /// A tooltip, and VoiceOver's hint, when there's something to say.
    @ViewBuilder
    func hint(_ text: String?) -> some View {
        if let text { help(text) } else { self }
    }
}
