import Foundation
import Testing
@testable import Utilities

struct AmountFormatterTypingTests {
    static let english = Locale(identifier: "en_US")
    static let romanian = Locale(identifier: "ro_RO")

    @Test(arguments: [
        ("8500", "8.500"),
        ("8.5001", "85.001"),
        ("1234567", "1.234.567"),
        ("12,", "12,"),
        ("12,5", "12,5"),
        ("12,50", "12,50"),
        ("12,505", "12,50"),
        (",5", "0,5"),
        ("0", "0"),
        ("007", "7"),
        ("", "")
    ])
    func `Romanian typing is grouped like displayed amounts`(typed: String, shown: String) {
        #expect(AmountFormatter.formatWhileTyping(typed, locale: Self.romanian) == shown)
    }

    @Test(arguments: [
        ("8500", "8,500"),
        ("1234.5", "1,234.5"),
        ("1,2345", "12,345")
    ])
    func `English typing is grouped like displayed amounts`(typed: String, shown: String) {
        #expect(AmountFormatter.formatWhileTyping(typed, locale: Self.english) == shown)
    }

    @Test func `Pasted text in the other convention is parsed, then grouped`() {
        #expect(AmountFormatter.formatWhileTyping("1,234.56", locale: Self.romanian) == "1.234,56")
        #expect(AmountFormatter.formatWhileTyping("8500 lei", locale: Self.romanian) == "8.500")
    }

    @Test(arguments: [
        (romanian, "1234.56", "1.234,56"),
        (romanian, "1234.5", "1.234,5"),
        (romanian, "12.05", "12,05"),
        (romanian, "1.234", "1.234"),
        (romanian, "1.234.567", "1.234.567"),
        (english, "1234,56", "1,234.56"),
        (english, "1234,5", "1,234.5"),
        (english, "1,234", "1,234"),
        (english, "1,234,567", "1,234,567")
    ])
    func `A pasted decimal in the other convention keeps its decimals, grouping stays grouping`(
        locale: Locale, pasted: String, shown: String
    ) {
        #expect(AmountFormatter.formatWhileTyping(pasted, previous: "", locale: locale) == shown)
    }

    @Test(arguments: [
        (romanian, "1.234", "1.23", "123"),
        (romanian, "12.345", "12.45", "1.245"),
        (english, "1,234", "1,23", "123")
    ])
    func `Deleting a digit after a grouping separator regroups instead of making decimals`(
        locale: Locale, previous: String, edited: String, shown: String
    ) {
        #expect(AmountFormatter.formatWhileTyping(edited, previous: previous, locale: locale) == shown)
    }

    @Test(arguments: [
        // Typed "5" at the very start of "1.000": the caret stays after the 5.
        ("51.000", 1, "51.000", 1),
        // Typed "9" after "3.00" in "3.000": "3.0090" regroups to "30.090", caret after "3009".
        ("3.0090", 5, "30.090", 5),
        // Typed at the end: the caret stays at the end.
        ("8500", 4, "8.500", 5),
        // Deleted the digit before the separator in "12.345": "1.345" regroups to "1.345".
        ("1.345", 1, "1.345", 1),
        ("", 0, "", 0)
    ])
    func `The caret stays after the same digit when typing regroups the amount`(
        typed: String, caret: Int, formatted: String, expected: Int
    ) {
        #expect(AmountFormatter.formatWhileTyping(typed, locale: Self.romanian) == formatted)
        #expect(AmountFormatter.caretOffset(caret, from: typed, to: formatted, locale: Self.romanian) == expected)
    }

    @Test(arguments: [Self.english, Self.romanian], [Decimal(string: "1234.5")!, 14_303, Decimal(string: "0.01")!, 1_000_000])
    func `Typed text parses back to the amount`(locale: Locale, amount: Decimal) {
        let text = AmountFormatter.formatForTyping(amount, locale: locale)
        #expect(AmountFormatter.parse(text, locale: locale) == amount, "\(text)")
        #expect(AmountFormatter.formatWhileTyping(text, locale: locale) == text, "Stable once formatted")
    }
}
