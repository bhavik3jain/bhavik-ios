import Core
import CoreData
import SwiftUI

public extension RecipeTrackerModule {
    /// Recipes on the home screen: what was cooked lately, else the newest.
    @MainActor
    static func homeTile(recipes: [SharedRecipe], asOf now: Date, calendar: Calendar = .current) -> HomeTile {
        let recipes = recipes.filter { !$0.isGone }
        let (heading, items) = RecipesGlance.recent(recipes, asOf: now, calendar: calendar)
        guard let first = items.first else {
            return .prompt(.unused, name: "Recipes", title: "No recipes yet", message: "Your recipes, as you wrote them", button: "Add a recipe", shortButton: "Add", fact: "No recipes yet")
        }
        let count = counted(recipes.count, "recipe")
        let cooked = recipes.compactMap(\.lastCookedAt).max()
        // Newest ones carry no day.
        let when = cooked.map { "Cooked \(RecipeDay.inSentence($0, asOf: now, calendar: calendar))" } ?? "Newest"
        let rest = items.dropFirst().map { HomeTile.Row($0.name, $0.when) }
        return HomeTile(
            cooked == nil ? .quiet : .active,
            top: .init(
                eyebrow: heading,
                title: first.name,
                subtitle: first.when.isEmpty ? count : first.when,
                detail: rest.isEmpty ? .none : .rows(Array(rest))
            ),
            small: .init(eyebrow: "Recipes", title: first.name, subtitle: when, figure: .init("\(recipes.count)", recipes.count == 1 ? "recipe" : "recipes")),
            wide: .init(detail: .rows(Array(
                ([HomeTile.Row(first.name, first.when.isEmpty ? "Newest" : first.when)] + rest + [HomeTile.Row(count)]).prefix(2)
            ))),
            fact: count
        )
    }

    /// A new recipe on its own, over whatever's on screen.
    @MainActor
    static func addView(context: NSManagedObjectContext, container: NSPersistentCloudKitContainer) -> some View {
        RecipeEditorView(recipe: nil, way: nil, draft: RecipeDraft(.newRecipe)) { _ in }
            .environment(\.managedObjectContext, context)
            .environment(\.recipesPersistentContainer, container)
    }
}
