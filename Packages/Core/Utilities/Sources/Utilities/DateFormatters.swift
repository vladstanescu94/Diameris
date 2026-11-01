import Foundation

/// Cached because DateFormatters are expensive to create. Month/year use localized templates so
/// each locale gets its own field order rather than a hardcoded English pattern.
public enum DateFormatters {
    /// Formats dates as "December 2025" (full month name + year)
    public static let monthYear: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        return formatter
    }()

    /// Formats dates as "Dec 2025" (abbreviated month + year)
    public static let shortMonthYear: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMyyyy")
        return formatter
    }()

    /// Formats dates as "December 29, 2025" (full date)
    public static let fullDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        return formatter
    }()

    /// Formats dates as "12/29/25" (short date)
    public static let shortDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        return formatter
    }()
}

// MARK: - Month Names

/// Localized calendar month names for month numbers (1 = January … 12 = December), e.g. an annual
/// expense's due month. Names follow the user's locale ("March", ro "martie").
public enum MonthNames {
    /// The name on its own, e.g. a picker row.
    public static func standalone(_ month: Int, calendar: Calendar = .current) -> String? {
        name(of: month, in: calendar.standaloneMonthSymbols)
    }

    /// The name as it reads inside a sentence ("Due in March", ro "Scadent în martie").
    public static func inSentence(_ month: Int, calendar: Calendar = .current) -> String? {
        name(of: month, in: calendar.monthSymbols)
    }

    private static func name(of month: Int, in symbols: [String]) -> String? {
        symbols.indices.contains(month - 1) ? symbols[month - 1] : nil
    }
}
