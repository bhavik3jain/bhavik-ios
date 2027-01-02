import Foundation

/// What a title is a plate of, whatever it's made with: "Pasta (Pesto) +
/// Garlic Bread" is pasta and garlic bread.
struct MealDish: Hashable, Sendable {
    let parts: Set<String>
    /// The first part, which the rest are beside.
    let main: String
    /// What's in brackets: "pesto".
    let variants: Set<String>

    init(_ title: String) {
        var parts: [String] = [""]
        var variants: [String] = []
        var depth = 0
        for character in title {
            switch character {
            case "(":
                depth += 1
                if depth == 1 { variants.append("") }
            case ")":
                depth = max(0, depth - 1)
            // Not inside brackets, where "Curry (Potato, Pea)" is one meal.
            case "+" where depth == 0, "&" where depth == 0, "," where depth == 0:
                parts.append("")
            default:
                if depth == 0 { parts[parts.count - 1].append(character) } else { variants[variants.count - 1].append(character) }
            }
        }
        var folded = parts.map(MealText.folded).filter { !$0.isEmpty }
        if folded.isEmpty, let whole = MealText.trimmed(title) { folded = [MealText.folded(whole)] }
        self.parts = Set(folded)
        main = folded.first ?? ""
        self.variants = Set(variants.map(MealText.folded).filter { !$0.isEmpty })
    }

    /// The same however its parts are ordered.
    var key: String { parts.sorted().joined(separator: "+") }

    /// A day they had "Pasta + Garlic Bread" is a day they had pasta. The same
    /// rule as `MealUses`.
    func isPart(of other: MealDish) -> Bool { !parts.isEmpty && parts.isSubset(of: other.parts) }

    /// Too alike to have both in a week.
    func repeats(_ other: MealDish) -> Bool {
        main == other.main || isPart(of: other) || other.isPart(of: self)
    }
}
