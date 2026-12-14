import Core
import Foundation

/// Recipes from outside the module: the home row's line, the long-press
/// peek, and the Mac Overview's card.
@MainActor
enum RecipesGlance {
    struct Item: Identifiable, Equatable {
        let id: String
        let name: String
        let detail: String
        /// "Yesterday", for one that has been cooked.
        let when: String
    }

    /// The home screen's line.
    static func homeDetail(for recipes: [SharedRecipe]) -> String {
        let recipes = recipes.filter { !$0.isGone }
        return recipes.isEmpty ? "No recipes yet" : counted(recipes.count, "recipe")
    }

    /// The last three cooked, or the three newest when none has been.
    static func recent(_ recipes: [SharedRecipe], asOf now: Date = .now, calendar: Calendar = .current) -> (title: String, items: [Item]) {
        let recipes = recipes.filter { !$0.isGone }
        let cooked = recipes
            .compactMap { recipe in recipe.lastCookedAt.map { (recipe: recipe, date: $0) } }
            .sorted { $0.date > $1.date }
        if !cooked.isEmpty {
            return ("Cooked lately", cooked.prefix(3).map {
                item($0.recipe, when: RecipeDay.name($0.date, asOf: now, calendar: calendar))
            })
        }
        let newest = recipes.sorted { $0.createdAt > $1.createdAt }.prefix(3)
        return (newest.isEmpty ? "" : "Newest", newest.map { item($0, when: "") })
    }

    private static func item(_ recipe: SharedRecipe, when: String) -> Item {
        Item(id: recipe.uri, name: recipe.displayName, detail: recipe.outline.detail, when: when)
    }
}
