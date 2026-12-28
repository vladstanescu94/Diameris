import Foundation
import Domain

/// Transfers ticked off on the dashboard. Kept in user defaults, since iOS may close the app
/// while the user is in their banking app. Belongs to one saved plan: a redo starts clean.
struct TickedTransfers: RawRepresentable, Equatable {
    static let storageKey = "tickedTransfers"

    private(set) var rawValue: String

    init(rawValue: String = "") {
        self.rawValue = rawValue
    }

    func ids(for record: MonthlyPlanRecord) -> Set<UUID> {
        let parts = rawValue.split(separator: "|")
        guard parts.first.map(String.init) == Self.planKey(record) else { return [] }
        return Set(parts.dropFirst().compactMap { UUID(uuidString: String($0)) })
    }

    mutating func toggle(_ id: UUID, in record: MonthlyPlanRecord) {
        let ids = ids(for: record).symmetricDifference([id])
        rawValue = ([Self.planKey(record)] + ids.map(\.uuidString).sorted()).joined(separator: "|")
    }

    private static func planKey(_ record: MonthlyPlanRecord) -> String {
        String(Int(record.plannedAt.timeIntervalSince1970))
    }
}
