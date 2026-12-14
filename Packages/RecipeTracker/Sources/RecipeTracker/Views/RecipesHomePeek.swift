import Core
import SwiftUI

public extension RecipeTrackerModule {
    /// What long-pressing Recipes on the home screen shows: the last three
    /// cooked, or with none cooked yet the three newest.
    @MainActor
    static func homePeek(recipes: [SharedRecipe], asOf now: Date = .now) -> some View {
        let recent = RecipesGlance.recent(recipes, asOf: now)
        return RecipesHomePeek(title: recent.title, items: recent.items)
    }

    /// The home screen's one-line summary: "14 recipes".
    @MainActor
    static func homeDetail(recipes: [SharedRecipe]) -> String {
        RecipesGlance.homeDetail(for: recipes)
    }
}

struct RecipesHomePeek: View {
    let title: String
    let items: [RecipesGlance.Item]

    var body: some View {
        ModulePeekCard(accent: RecipeTrackerModule.accent, icon: RecipeTrackerModule.symbolName, subtitle: title) {
            if items.isEmpty {
                PeekEmpty("No recipes yet.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(items) { item in
                        PeekRow(item.name, detail: item.detail, value: item.when, tint: RecipeColors.accentText)
                    }
                }
            }
        }
    }
}
