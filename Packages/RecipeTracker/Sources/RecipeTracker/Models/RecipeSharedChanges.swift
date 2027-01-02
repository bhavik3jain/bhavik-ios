import Core
import CoreData
import Foundation

public extension RecipeTrackerModule {
    /// Recipes' wording for Core's shared-change notifications — see
    /// `SharedChangeNotifier`, which `BhavikApp` hands this to. The root is
    /// always the cookbook. The dish's name only, never a line of the note.
    ///
    /// One finished action is one thing said: a new recipe arrives with its
    /// first way, and a changed note moves the recipe's own `updatedAt`, so
    /// each of those says nothing of its own.
    static func describeSharedChange(_ object: NSManagedObject, _ change: SharedObjectChange) -> SharedChangeDescription? {
        let inserted = change.kind == .inserted
        switch object {
        case let cookbook as SharedCookbook:
            // It changes whenever a recipe is added or deleted, which made "added
            // Dal" into "made 2 changes to Cookbook". (A delete isn't announced:
            // Core never hands one over, for any tracker.)
            if change.kind == .updated, !change.updatedProperties.isEmpty,
               change.updatedProperties.isSubset(of: ["recipes"]) { return nil }
            return description(cookbook, inserted ? "shared \(cookbookName(cookbook))" : "updated \(cookbookName(cookbook))")

        case let recipe as SharedRecipe:
            guard let cookbook = recipe.cookbook else { return nil }
            // `ways` and `cooks` come along whenever one is added; the way or
            // the cook says it better.
            if change.kind == .updated, !change.updatedProperties.isEmpty,
               change.updatedProperties.isSubset(of: ["updatedAt", "ways", "cooks"]) { return nil }
            // Given when somebody linked it in Meals: nothing in it changed.
            if change.kind == .updated, !change.updatedProperties.isEmpty,
               change.updatedProperties.isSubset(of: ["linkKey", "updatedAt", "ways", "cooks"]) { return nil }
            return description(cookbook, "\(verb(change.kind)) \(recipeName(recipe))")

        case let way as SharedRecipeWay:
            guard let recipe = way.recipe, let cookbook = recipe.cookbook else { return nil }
            if inserted {
                // Written at the same moment as its recipe, which has said so.
                guard abs(way.createdAt.timeIntervalSince(recipe.createdAt)) >= 1 else { return nil }
                return description(cookbook, "added another way to \(recipeName(recipe))")
            }
            if change.kind == .updated, !change.updatedProperties.isEmpty,
               change.updatedProperties.isSubset(of: ["order", "updatedAt"]) { return nil }
            return description(cookbook, "changed \(recipeName(recipe))")

        case let cook as SharedRecipeCook:
            guard inserted, let recipe = cook.recipe, let cookbook = recipe.cookbook else { return nil }
            return description(cookbook, "cooked \(recipeName(recipe))")

        default:
            return nil
        }
    }

    private static func verb(_ kind: SharedChangeKind) -> String {
        switch kind {
        case .inserted: "added"
        case .updated: "changed"
        case .deleted: "deleted"
        }
    }

    private static func description(_ cookbook: SharedCookbook, _ action: String) -> SharedChangeDescription {
        SharedChangeDescription(rootID: cookbook.objectID, rootTitle: cookbookName(cookbook), action: action)
    }

    private static func cookbookName(_ cookbook: SharedCookbook) -> String { named(cookbook.name, fallback: "Cookbook") }

    private static func recipeName(_ recipe: SharedRecipe) -> String { named(recipe.name, fallback: "a recipe") }

    private static func named(_ text: String, fallback: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}
