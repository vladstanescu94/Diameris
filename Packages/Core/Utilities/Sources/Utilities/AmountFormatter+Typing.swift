import Foundation

extension AmountFormatter {
    /// Regroups what the user is typing so the field reads like every displayed amount
    /// ("8500" → "8.500" in Romanian, "8,500" in English) while keeping a decimal separator or
    /// trailing zero they just typed ("12,", "12,50"). At most two decimals.
    ///
    /// The decimal pad offers only `locale`'s decimal separator, so in typed text the locale's
    /// grouping separator is grouping. Pasted text in another convention goes through `parse`.
    /// A lone grouping separator followed by one or two digits ("1234.56" in Romanian) can't
    /// come from typing, only from a paste or from deleting a digit ("1.234" → "1.23"), so it
    /// reads as a decimal separator unless `text` is `previous` with characters deleted.
    ///
    /// - Parameter previous: The field's text before this edit, when known.
    public static func formatWhileTyping(_ text: String, previous: String? = nil, locale: Locale = .current) -> String {
        let decimalSeparator = Character(locale.decimalSeparator ?? ".")
        let groupingSeparator = Character(locale.groupingSeparator ?? ",")
        let allowed = Set("0123456789").union([decimalSeparator, groupingSeparator])

        let parts = text.split(separator: decimalSeparator, maxSplits: 1, omittingEmptySubsequences: false)
        let isTyped = text.allSatisfy { allowed.contains($0) || $0.isWhitespace }
            && (parts.count < 2 || !parts[1].contains(where: { $0 == groupingSeparator || $0 == decimalSeparator }))
            && !(endsInForeignDecimal(text, decimalSeparator: decimalSeparator, groupingSeparator: groupingSeparator)
                 && !isDeletion(text, from: previous))
        guard isTyped else {
            return formatForTyping(parse(text, locale: locale), locale: locale)
        }

        let integerDigits = String(parts[0].filter(\.isNumber))
        let groupedInteger = grouped(integerDigits, separator: groupingSeparator)
        guard parts.count == 2 else { return groupedInteger }

        let fraction = parts[1].filter(\.isNumber).prefix(maxTypedFractionDigits)
        return "\(groupedInteger.isEmpty ? "0" : groupedInteger)\(decimalSeparator)\(fraction)"
    }

    /// An amount as `formatWhileTyping` writes it: grouped, up to two decimals, blank for
    /// non-positive amounts.
    public static func formatForTyping(_ amount: Decimal, locale: Locale = .current) -> String {
        formatWhileTyping(formatForEditing(amount, locale: locale), locale: locale)
    }

    /// Where the caret belongs once `formatWhileTyping` rewrote `text` as `formatted`: after the
    /// same number of digits and decimal separators it followed before, so typing in the middle
    /// of an amount keeps going where the user is. Offsets count characters.
    public static func caretOffset(
        _ offset: Int,
        from text: String,
        to formatted: String,
        locale: Locale = .current
    ) -> Int {
        let decimalSeparator = Character(locale.decimalSeparator ?? ".")
        func isSignificant(_ character: Character) -> Bool {
            character.isNumber || character == decimalSeparator
        }

        var remaining = text.prefix(max(0, offset)).count(where: isSignificant)
        guard remaining > 0 else { return 0 }
        for (index, character) in formatted.enumerated() where isSignificant(character) {
            remaining -= 1
            if remaining == 0 { return index + 1 }
        }
        return formatted.count
    }
}

private extension AmountFormatter {
    static let maxTypedFractionDigits = 2
    static let digitsPerGroup = 3

    /// "1234.56" in Romanian: no decimal separator, and a single grouping separator followed by
    /// one or two digits that end the text.
    static func endsInForeignDecimal(_ text: String, decimalSeparator: Character, groupingSeparator: Character) -> Bool {
        let kept = text.filter { !$0.isWhitespace }
        guard !kept.contains(decimalSeparator),
              kept.count(where: { $0 == groupingSeparator }) == 1,
              let separator = kept.firstIndex(of: groupingSeparator) else { return false }
        let after = kept[kept.index(after: separator)...]
        return (1...maxTypedFractionDigits).contains(after.count) && after.allSatisfy(\.isNumber)
    }

    /// `text` is `previous` with one or more characters removed (backspace or cut).
    static func isDeletion(_ text: String, from previous: String?) -> Bool {
        guard let previous, text.count < previous.count else { return false }
        var remaining = text[...]
        for character in previous where remaining.first == character {
            remaining.removeFirst()
        }
        return remaining.isEmpty
    }

    /// "0012345" → "12.345". Leading zeros go, except a lone "0".
    static func grouped(_ digits: String, separator: Character) -> String {
        let trimmed = digits.drop { $0 == "0" }
        guard !trimmed.isEmpty else { return digits.isEmpty ? "" : "0" }

        var result = ""
        for (index, digit) in trimmed.enumerated() {
            if index > 0, (trimmed.count - index).isMultiple(of: digitsPerGroup) {
                result.append(separator)
            }
            result.append(digit)
        }
        return result
    }
}
