import SwiftUI
import DesignSystem

/// A content card: a header and its section, on a plain fill. Content isn't glass; glass is kept
/// for controls.
struct InsightCard<Content: View>: View {
    let title: Text
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Label {
                title
                    .font(.headline)
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(DiamerisColors.accentPrimary)
            }
            .accessibilityAddTraits(.isHeader)

            content
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: .rect(cornerRadius: CornerRadius.large))
    }
}

/// A short "nothing here yet" message inside a card.
struct CardEmptyState: View {
    let systemImage: String
    let title: Text
    let message: Text

    var body: some View {
        VStack(spacing: Spacing.xs) {
            Image(systemName: systemImage)
                .iconLg()
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            title
                .font(.subheadline)
                .bold()
                .multilineTextAlignment(.center)
            message
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.sm)
        .accessibilityElement(children: .combine)
    }
}
