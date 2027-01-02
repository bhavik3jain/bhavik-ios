import Core
import CoreData
import Foundation

public extension RecipeTrackerModule {
    /// The saved recipes for Meals, which the app puts in
    /// `\.recipeCatalogue`: an idea there can be linked to one and take its
    /// prep steps.
    @MainActor
    static func catalogue(context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> any RecipeCatalogueProviding {
        RecipeStoreCatalogue(context: context, container: container)
    }

    /// Tells Meals which evenings Recipes already has a reminder for. Called at
    /// launch: otherwise it's only said when Recipes is opened or a reminder
    /// changes, and one set by a version from before Meals asked was heard
    /// twice, once from each.
    @MainActor
    static func publishPrepCoverage() {
        PrepCoverage.set(NightBeforeStore.shared.covers())
    }
}

@MainActor
struct RecipeStoreCatalogue: RecipeCatalogueProviding {
    let context: NSManagedObjectContext
    let container: NSPersistentCloudKitContainer?

    func recipes() -> [RecipeCatalogueItem] {
        ((try? context.fetch(SharedRecipe.fetchRequest())) ?? [])
            .filter { !$0.isGone }
            .map { RecipeCatalogueItem(id: $0.uri, name: $0.displayName, linkKey: $0.linkKey, prep: $0.prep) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func linkKey(for id: RecipeCatalogueItem.ID) -> String {
        guard let recipes = try? context.fetch(SharedRecipe.fetchRequest()),
              let recipe = recipes.first(where: { !$0.isGone && $0.uri == id }) else { return "" }
        if recipe.linkKey.isEmpty, canEdit(recipe, in: container) {
            // `updatedAt` stays: nothing anybody wrote has changed.
            recipe.linkKey = UUID().uuidString
            try? context.saveIfNeeded()
        }
        return recipe.linkKey
    }
}
