import SwiftUI
import DesignSystem

/// A compact, non-dismissable notice inside screen content (not a control, so a tinted surface
/// rather than glass). The message stays `.primary` for contrast; the icon carries the severity.
public struct WarningBanner: View {
    public enum Severity: Sendable {
        /// Worth attention, nothing is broken yet.
        case caution
        /// Something doesn't add up, e.g. spending more than is earned.
        case critical
    }

    let message: String
    let severity: Severity

    public init(_ message: String, severity: Severity) {
        self.message = message
        self.severity = severity
    }

    public var body: some View {
        Label {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: iconName)
                .foregroundStyle(tint)
        }
        .padding(Spacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(Opacity.faint), in: .rect(cornerRadius: CornerRadius.medium))
        // One element: the icon adds no words beyond the message.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message)
    }

    private var iconName: String {
        switch severity {
        case .caution: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.octagon.fill"
        }
    }

    private var tint: Color {
        switch severity {
        case .caution: DiamerisColors.warningForeground
        case .critical: DiamerisColors.negativeForeground
        }
    }
}

#Preview {
    VStack(spacing: Spacing.md) {
        WarningBanner("Expenses use 87% of your income, leaving only 1,100 RON a month for savings and spending.", severity: .caution)
        WarningBanner("Expenses are 112% of your income, 1,200 RON a month more than you earn.", severity: .critical)
    }
    .padding()
}
