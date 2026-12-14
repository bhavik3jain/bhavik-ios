import Core
import CoreData
import SwiftUI

struct RecipesRootView: View {
    /// The module's own Core Data context — set by `RecipeTrackerModule.rootView(context:container:)`.
    @Environment(\.managedObjectContext) private var context
    @Environment(\.recipesPersistentContainer) private var container

    /// The Mac sidebar's own selection when it picks the section; nil on the
    /// phone, where the tab bar's selection below does.
    var section: Binding<String>?
    @State private var ownSection = RecipeTrackerModule.sections[0].id
    /// Where a tapped notification is going: a recipe, or one being cooked.
    @State private var destination: RecipeDestination?
    @ObservedObject private var router = SharedChangeNotificationRouter.shared

    var body: some View {
        ModuleTabView(selection: section ?? $ownSection, sections: RecipeTrackerModule.sections) { section in
            switch section.id {
            default: RecipesScreen(destination: $destination)
            }
        }
        .tint(RecipeTrackerModule.accent.color)
        .task {
            #if DEBUG
            if RecipeDebugSeed.isRequested {
                // Waits for iCloud like the other seeders do, so a seeded second
                // device doesn't make a cookbook of its own before the first
                // device's has arrived.
                if await CloudKitImportGate.waitForFirstImport(of: container) {
                    RecipeDebugSeed.run(context: context, container: container)
                }
            }
            #endif
            tidyAlerts()
        }
        // A tapped timer or reminder: the hub has opened Recipes from the same
        // tap (`moduleToOpen`); this takes it on to the dish. `initial`, so a
        // tap that launched the app is still waiting when Recipes first appears.
        .onChange(of: router.destinationToOpen, initial: true) { _, string in
            guard let string, let wanted = RecipeDestination(string) else { return }
            router.destinationToOpen = nil
            destination = wanted
        }
    }

    /// Takes away the timers and reminders of recipes that have gone — one a
    /// partner deleted never passed through this device's Delete — and puts back
    /// any notification the system has lost.
    private func tidyAlerts() {
        guard let recipes = try? context.fetch(SharedRecipe.fetchRequest()) else { return }
        let alive = Set(recipes.map(\.uri))
        CookTimers.shared.prune { alive.contains($0) }
        NightBeforeStore.shared.prune { alive.contains($0) }
        RecipeAlerts.reschedule()
        TimerBell.shared.arm()
    }
}
