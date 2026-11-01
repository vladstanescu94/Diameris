import Foundation
import os

extension Logger {
    /// Monthly history problems the store can't surface as a thrown error (a record that no
    /// longer decodes). Filter in Console with `category:MonthlyRecords`.
    static let monthlyRecords = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Diameris",
        category: "MonthlyRecords"
    )
}
