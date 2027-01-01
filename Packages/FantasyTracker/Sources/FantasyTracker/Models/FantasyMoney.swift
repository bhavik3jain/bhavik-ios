import Foundation

/// Dollars and cents, always counted in whole cents.
enum FantasyMoney {
    /// "$360", or "$12.50" when there are cents to show.
    static func text(_ cents: Int, locale: Locale = .current) -> String {
        let amount = Decimal(cents) / 100
        let style = Decimal.FormatStyle.Currency(code: "USD", locale: locale).presentation(.narrow)
        return amount.formatted(style.precision(.fractionLength(cents.isMultiple(of: 100) ? 0 : 2)))
    }

    /// "+$310", "−$50", "$0": what someone is up or down.
    static func signed(_ cents: Int, locale: Locale = .current) -> String {
        cents == 0 ? text(0, locale: locale) : (cents > 0 ? "+" : "−") + text(abs(cents), locale: locale)
    }

    /// What goes in a field to be edited; `parse` reads it in the same locale.
    static func editable(_ cents: Int?, locale: Locale = .current) -> String {
        guard let cents else { return "" }
        return (Decimal(cents) / 100).formatted(
            .number.grouping(.never).precision(.fractionLength(cents.isMultiple(of: 100) ? 0 : 2)).locale(locale)
        )
    }

    /// Cents from "50", "$50" or "12.50". nil for anything that isn't an
    /// amount, blank included.
    static func parse(_ typed: String, locale: Locale = .current) -> Int? {
        let decimal = locale.decimalSeparator ?? "."
        let grouping = locale.groupingSeparator ?? ","
        let text = typed.filter { !$0.isWhitespace && $0 != "$" }.replacingOccurrences(of: grouping, with: "")
        let parts = text.components(separatedBy: decimal)
        guard !text.isEmpty, parts.count <= 2 else { return nil }
        func number(_ part: String) -> Int? {
            guard !part.isEmpty else { return 0 }
            var total = 0
            for character in part {
                guard let digit = character.wholeNumberValue, digit < 10, total < 10_000_000 else { return nil }
                total = total * 10 + digit
            }
            return total
        }
        let fraction = parts.count == 2 ? parts[1] : ""
        guard parts != ["", ""], fraction.count <= 2, let whole = number(parts[0]), let cents = number(fraction) else { return nil }
        return whole * 100 + (fraction.count == 1 ? cents * 10 : cents)
    }

    /// `total` divided as evenly as cents allow, the first few getting the
    /// cent that's left over.
    static func split(_ total: Int, among count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let (share, left) = total.quotientAndRemainder(dividingBy: count)
        return (0..<count).map { share + ($0 < left ? 1 : 0) }
    }
}
