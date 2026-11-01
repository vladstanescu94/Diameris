import Foundation
import Testing
@testable import Utilities

struct MonthNamesTests {

    private func calendar(_ identifier: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: identifier)
        return calendar
    }

    @Test func `Month numbers map to names in the user's language`() {
        #expect(MonthNames.standalone(1, calendar: calendar("en_US")) == "January")
        #expect(MonthNames.inSentence(3, calendar: calendar("en_US")) == "March")
        #expect(MonthNames.inSentence(3, calendar: calendar("ro_RO")) == "martie")
        #expect(MonthNames.standalone(12, calendar: calendar("ro_RO"))?.lowercased() == "decembrie")
    }

    @Test(arguments: [0, 13, -1])
    func `Numbers outside 1–12 have no name`(month: Int) {
        #expect(MonthNames.standalone(month, calendar: calendar("en_US")) == nil)
        #expect(MonthNames.inSentence(month, calendar: calendar("en_US")) == nil)
    }
}
