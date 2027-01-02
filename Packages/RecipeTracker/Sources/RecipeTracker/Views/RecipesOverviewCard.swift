import Core
import SwiftUI

public extension RecipeTrackerModule {
    /// The Mac Overview's Recipes card: how many there are, and the last one
    /// cooked.
    @MainActor
    static func overviewCard(recipes: [SharedRecipe], asOf now: Date = .now, open: @escaping () -> Void) -> some View {
        let recent = RecipesGlance.recent(recipes, asOf: now)
        return RecipesOverviewCard(
            count: recipes.count { !$0.isGone },
            lastCooked: recent.items.first { !$0.when.isEmpty },
            open: open
        )
    }
}

struct RecipesOverviewCard: View {
    let count: Int
    let lastCooked: RecipesGlance.Item?
    let open: () -> Void

    var body: some View {
        OverviewCard(accent: RecipeTrackerModule.accent, icon: RecipeTrackerModule.symbolName, open: open) {
            if count == 0 {
                OverviewEmptyState("No recipes yet", message: "Paste one the way you keep it.")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    OverviewValue(count.formatted(), unit: count == 1 ? "recipe" : "recipes")
                    OverviewCaption(lastCooked == nil ? "None cooked yet" : "Last cooked")
                    Spacer(minLength: 6)
                    if let lastCooked {
                        OverviewFootnote("\(lastCooked.name), \(lastCooked.when)", symbol: "frying.pan", tint: RecipeColors.accentText.mac)
                    }
                }
            }
        }
    }
}
