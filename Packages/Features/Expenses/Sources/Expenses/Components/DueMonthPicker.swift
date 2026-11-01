import SwiftUI
import Domain
import Utilities

/// Picks the month an annual expense is paid in, or none when the user doesn't know.
struct DueMonthPicker: View {
    @Binding var selection: Int?

    var body: some View {
        Picker(
            String(localized: "Due Month", bundle: .module, comment: "Picker label: the month an annual expense is paid in"),
            selection: $selection
        ) {
            Text(String(localized: "Not Set", bundle: .module, comment: "Due month picker option: the month is unknown"))
                .tag(Int?.none)
            ForEach(ExpenseEntry.validMonths, id: \.self) { month in
                Text(MonthNames.standalone(month) ?? "").tag(Int?.some(month))
            }
        }
    }
}

#Preview {
    @Previewable @State var month: Int? = 3

    Form {
        DueMonthPicker(selection: $month)
    }
}
