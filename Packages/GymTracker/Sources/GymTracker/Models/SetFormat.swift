import Core
import Foundation

/// The unit a weight is labelled with. A label only: figures are kept as
/// typed and never converted, so someone who changes region sees the same
/// numbers under the other name.
enum WeightUnit: String, Sendable {
    case pounds = "lb"
    case kilograms = "kg"

    var symbol: String { rawValue }

    /// Pounds where the locale measures in US units, kilograms otherwise —
    /// the UK included, whose measurement system is its own but whose gyms
    /// are in kilograms.
    static func current(_ locale: Locale = .current) -> WeightUnit {
        locale.measurementSystem == .us ? .pounds : .kilograms
    }
}

/// How a set is written, and how its figures go into a text field and back.
enum SetFormat {
    /// "135 lb × 8"; "8 reps" without a weight, "135 lb" without reps. A set
    /// with neither is "Not logged": it used to read "0 × 0", as if nothing
    /// had been lifted for no reps.
    static func text(_ figures: SetFigures, unit: WeightUnit? = nil, locale: Locale = .current) -> String {
        guard !figures.isBlank else { return "Not logged" }
        guard figures.weight != 0 else { return counted(figures.reps, "rep") }
        let weight = "\(number(figures.weight, locale: locale)) \((unit ?? .current(locale)).symbol)"
        return figures.reps == 0 ? weight : "\(weight) × \(figures.reps)"
    }

    /// The same without the unit, for the set table's "Last time" column,
    /// where the Weight heading beside it already says it: "135 × 8", or a
    /// dash when there's nothing to show.
    static func lastTime(_ figures: SetFigures?, unit: WeightUnit? = nil, locale: Locale = .current) -> String {
        guard let figures, !figures.isBlank else { return "–" }
        guard figures.weight != 0, figures.reps != 0 else { return text(figures, unit: unit, locale: locale) }
        return "\(number(figures.weight, locale: locale)) × \(figures.reps)"
    }

    private static func number(_ weight: Double, locale: Locale) -> String {
        weight.formatted(.number.precision(.fractionLength(0...3)).locale(locale))
    }

    // MARK: - Text fields

    /// A weight for a text field, in the locale `parseWeight` reads it back in
    /// and never with a grouping separator, which is another locale's decimal.
    static func editable(_ weight: Double, locale: Locale = .current) -> String {
        weight.formatted(.number.grouping(.never).precision(.fractionLength(0...3)).locale(locale))
    }

    static func editable(_ reps: Int, locale: Locale = .current) -> String {
        reps.formatted(.number.grouping(.never).locale(locale))
    }

    /// Reads a typed weight; nil when it isn't one.
    ///
    /// The decimal pad types the region's own separator, and `Double("62,5")`
    /// is nil, so anywhere with a comma decimal a half-kilo was thrown away.
    /// The other separator reads as a decimal too (a Mac's keyboard needn't
    /// match its region), unless exactly three digits follow it, as in
    /// "1,000" pasted in a US one.
    static func parseWeight(_ text: String, locale: Locale = .current) -> Double? {
        let decimal = locale.decimalSeparator ?? "."
        var digits = ""
        var fraction: String?
        var separator = decimal
        for character in text.trimmingCharacters(in: .whitespaces) {
            if let digit = asciiDigit(character) {
                if fraction == nil { digits.append(digit) } else { fraction?.append(digit) }
            } else if String(character) == decimal || character == "." || character == "," {
                guard fraction == nil else { return nil }
                fraction = ""
                separator = String(character)
            } else {
                return nil
            }
        }
        let decimals = fraction ?? ""
        guard !(digits + decimals).isEmpty else { return nil }
        if separator != decimal, !digits.isEmpty, decimals.count == 3 { return Double(digits + decimals) }
        return Double("\(digits.isEmpty ? "0" : digits).\(decimals.isEmpty ? "0" : decimals)")
    }

    /// Reads a typed number of reps; nil when it isn't one.
    static func parseReps(_ text: String) -> Int? {
        let digits = text.trimmingCharacters(in: .whitespaces).map(asciiDigit)
        guard !digits.isEmpty, !digits.contains(nil) else { return nil }
        return Int(String(digits.compactMap { $0 }))
    }

    /// 0–9 whatever the digits' script: an Arabic keyboard types ١٣٥, and the
    /// field shows what it's given in the same digits.
    private static func asciiDigit(_ character: Character) -> Character? {
        guard let value = character.wholeNumberValue, (0...9).contains(value) else { return nil }
        return Character(String(value))
    }
}
