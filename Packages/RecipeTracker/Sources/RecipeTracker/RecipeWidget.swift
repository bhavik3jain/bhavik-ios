import Core
import Foundation

public extension RecipeTrackerModule {
    /// The Home Screen widget's lines: what was cooked lately, else the newest.
    @MainActor
    static func widgetLines(recipes: [SharedRecipe], asOf now: Date) -> [WidgetLine] {
        RecipesGlance.recent(recipes, asOf: now).items.map { WidgetLine($0.name, value: $0.when) }
    }
}
