import SwiftUI

/// A titled group on a page: the title sits on the page, and one flat bordered
/// card holds the rows under it. Cards never nest.
struct Card<Trailing: View, Content: View>: View {
    var title: String?
    var note: String?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder let content: Content

    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(alignment: .firstTextBaseline, spacing: Metrics.spacingS) {
                    Text(title)
                        .prose(14, .semibold)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    if let note {
                        Text(note)
                            .prose(12)
                            .monospacedDigit()
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: Metrics.spacingS)
                    trailing
                        .prose(12)
                }
                // Lines the title up with the text inside the card.
                .padding(.horizontal, Metrics.spacingL)
            }
            LazyVStack(alignment: .leading, spacing: 0) { content }
                // The last row's hairline falls outside the clip.
                .padding(.bottom, -1)
                .background(Palette.surface)
                .clipShape(Self.shape)
                .overlay { Self.shape.strokeBorder(Palette.ring, lineWidth: 1) }
        }
    }
}

extension Card where Trailing == EmptyView {
    init(title: String? = nil, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, note: note, trailing: { EmptyView() }, content: content)
    }
}

extension View {
    /// One row of a card: the same inset and height everywhere, with a hairline below.
    func cardRow(vertical: Double = 10) -> some View {
        padding(.horizontal, Metrics.spacingL)
            .padding(.vertical, vertical)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .overlay(alignment: .bottom) { Hairline() }
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(Palette.ring)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// A row's title over a muted detail.
struct RowLabel: View {
    let title: String
    var detail: String?
    /// Sentences wrap in full; paths and dates stay on one line.
    var wraps = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .prose(13, .medium)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            if let detail {
                Text(detail)
                    .prose(12)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(wraps ? nil : 1)
                    .truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: wraps)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The symbol leading a row, in a column of its own so titles line up.
struct RowSymbol: View {
    let name: String

    init(_ name: String) {
        self.name = name
    }

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 14))
            .foregroundStyle(Palette.inkSecondary)
            .frame(width: 22)
            .accessibilityHidden(true)
    }
}

/// A right-aligned number column, so sizes line up down a card.
struct RowValue: View {
    let text: String
    var tint = Palette.ink
    var width: Double = 68

    var body: some View {
        Text(text)
            .prose(12)
            .monospacedDigit()
            .foregroundStyle(tint)
            .lineLimit(1)
            .frame(minWidth: width, alignment: .trailing)
    }
}

/// The one figure a card is about, with a line saying what it counts.
struct Headline: View {
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .display(26)
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Text(detail)
                .prose(13)
                .monospacedDigit()
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A small tinted label beside a row title.
struct Badge: View {
    let text: String
    var tint = Palette.inkSecondary

    var body: some View {
        Text(text)
            .prose(11, .medium)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(tint.opacity(0.14), in: .rect(cornerRadius: 5, style: .continuous))
            .fixedSize()
    }
}

/// The mark on a row that opens something.
struct Chevron: View {
    var isOpen = false

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Palette.inkTertiary)
            .rotationEffect(.degrees(isOpen ? 90 : 0))
            .frame(width: 12)
            .accessibilityHidden(true)
    }
}
