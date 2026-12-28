import Foundation
import Utilities

/// Display formatting for Insights. Amounts are whole units: this is a planning view, so
/// rounded numbers read better than cents.
@MainActor
enum InsightsFormat {
    static func amount(_ value: Decimal, _ currency: Currency) -> String {
        AmountFormatter.formatForDisplay(value, currency: currency.rawValue)
    }

    /// "in 4 months" / "peste 4 luni", pluralized by the system for the user's language.
    static func inMonths(_ months: Int) -> String {
        relativeFormatter.localizedString(from: DateComponents(month: months))
    }

    /// "March 2027".
    static func monthYear(_ date: Date) -> String {
        date.formatted(.dateTime.month(.wide).year())
    }

    /// "4.2" — one decimal is enough for an estimate.
    static func oneDecimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    /// "25%".
    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    /// "+10%" / "−5%" / "0%".
    static func signedPercent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)))
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .numeric
        return formatter
    }()
}
