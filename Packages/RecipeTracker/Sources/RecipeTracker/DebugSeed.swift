#if DEBUG
import Core
import CoreData
import Foundation

/// Puts `RecipeSamples` in the store so the module has something in it on a
/// fresh simulator. Debug builds only, only when launched with `-RecipeSeed`,
/// and a no-op once any recipe exists.
public enum RecipeDebugSeed {
    public static var isRequested: Bool {
        UserDefaults.standard.bool(forKey: "RecipeSeed")
    }

    @MainActor
    public static func run(context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?, asOf now: Date = .now) {
        guard ((try? context.count(for: SharedRecipe.fetchRequest())) ?? 0) == 0 else { return }

        let cookbook = CookbookResolver.forWriting(in: context, container: container)
        for (index, sample) in RecipeSamples.all.enumerated() {
            // A minute apart, so "newest" has an order.
            let written = now.addingTimeInterval(TimeInterval(index - RecipeSamples.all.count) * 60 - 30 * 86_400)
            let recipe = SharedRecipe(name: sample.name, cookbook: cookbook, asOf: written)
            for note in sample.ways { recipe.addWay(note: note, asOf: written) }
            if sample.name == RecipeSamples.fishTacos.name {
                recipe.prep = [PrepStep(.thaw, "the fish", .clock(daysBefore: 0, minute: 8 * 60)), PrepStep(.marinate, "", .before(minutes: 60))]
            }
            if let days = sample.cookedDaysAgo {
                recipe.recordCook(asOf: now.addingTimeInterval(TimeInterval(-days) * 86_400))
            }
        }
        try? context.saveIfNeeded()
    }
}
#endif
