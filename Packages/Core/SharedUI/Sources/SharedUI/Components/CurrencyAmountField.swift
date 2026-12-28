import SwiftUI
import DesignSystem
import Utilities

/// A text field for entering monetary amounts with currency picker.
public struct CurrencyAmountField: View {
    @Binding var amount: Decimal
    @Binding var currency: Currency
    let showCurrencyPicker: Bool
    let fieldAccessibilityLabel: String?
    let focusOnAppear: Bool

    @State private var amountText: String = ""
    @State private var selection: TextSelection?
    @FocusState private var isFocused: Bool

    /// - Parameter accessibilityLabel: What VoiceOver calls the amount field (e.g. the account
    ///   name). Pass one whenever a screen shows several amount fields; the default,
    ///   "Amount in RON", is only distinguishable when there is a single field.
    /// - Parameter focusOnAppear: Bring up the keyboard as soon as the field appears, for
    ///   screens whose only job is this amount.
    public init(
        amount: Binding<Decimal>,
        currency: Binding<Currency>,
        showCurrencyPicker: Bool = true,
        accessibilityLabel: String? = nil,
        focusOnAppear: Bool = false
    ) {
        self._amount = amount
        self._currency = currency
        self.showCurrencyPicker = showCurrencyPicker
        self.fieldAccessibilityLabel = accessibilityLabel
        self.focusOnAppear = focusOnAppear
    }

    public var body: some View {
        HStack(spacing: Spacing.sm) {
            currencySelector
            amountTextField
        }
        .padding(Spacing.md)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: CornerRadius.medium))
    }
}

// MARK: - Subviews

private extension CurrencyAmountField {
    @ViewBuilder
    var currencySelector: some View {
        if showCurrencyPicker {
            Menu {
                ForEach(Currency.allCases) { curr in
                    Button(curr.displayName) {
                        currency = curr
                    }
                }
            } label: {
                HStack(spacing: Spacing.xxs) {
                    Text(currency.rawValue)
                        .font(.headline)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.glass)
            .accessibilityLabel(Text("Currency: \(currency.displayName)", bundle: .module, comment: "VoiceOver label for the currency picker; the argument is the currency name"))
            .accessibilityHint(Text("Double tap to change currency", bundle: .module))
        } else {
            Text(currency.rawValue)
                .font(.headline)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, Spacing.sm)
        }
    }

    var amountTextField: some View {
        TextField(text: $amountText, selection: $selection, prompt: Text(verbatim: Decimal.zero.formatted())) {
            fieldLabel
        }
        .font(.title2)
        .fontWeight(.semibold)
        .keyboardType(.decimalPad)
        .focused($isFocused)
        .multilineTextAlignment(.trailing)
        .onChange(of: amountText) { oldValue, newValue in
            // Regrouping writes the text again; the second pass is already stable.
            let grouped = AmountFormatter.formatWhileTyping(newValue, previous: oldValue)
            if grouped != newValue {
                let caret = caretOffset(in: newValue)
                amountText = grouped
                if let caret {
                    let offset = AmountFormatter.caretOffset(caret, from: newValue, to: grouped)
                    selection = TextSelection(insertionPoint: String.Index(utf16Offset: offset, in: grouped))
                }
                return
            }
            amount = AmountFormatter.parse(newValue)
        }
        .onChange(of: amount) { _, newValue in
            // The amount can change from outside (presets, imports, reconciliation);
            // don't rewrite what the user is typing when it already parses to this value.
            if AmountFormatter.parse(amountText) != newValue {
                amountText = AmountFormatter.formatForTyping(newValue)
            }
        }
        .onAppear {
            if amount > 0 {
                amountText = AmountFormatter.formatForTyping(amount)
            }
            if focusOnAppear {
                isFocused = true
            }
        }
        .accessibilityLabel(fieldLabel)
    }

    /// The caret's position in `text`, when the field reports one. Amount text is digits and
    /// single-unit separators, so UTF-16 offsets and character offsets agree.
    func caretOffset(in text: String) -> Int? {
        guard case .selection(let range)? = selection?.indices else { return nil }
        return min(max(0, range.upperBound.utf16Offset(in: text)), text.utf16.count)
    }

    var fieldLabel: Text {
        if let fieldAccessibilityLabel {
            Text(fieldAccessibilityLabel)
        } else {
            Text("Amount in \(currency.rawValue)", bundle: .module, comment: "VoiceOver label for an amount text field; the argument is a currency code like RON")
        }
    }
}

#Preview {
    VStack(spacing: Spacing.lg) {
        CurrencyAmountField(
            amount: .constant(0),
            currency: .constant(.ron)
        )

        CurrencyAmountField(
            amount: .constant(14303),
            currency: .constant(.eur)
        )
    }
    .padding()
}
