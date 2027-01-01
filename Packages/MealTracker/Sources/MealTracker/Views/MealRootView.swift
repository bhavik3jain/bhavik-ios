import Core
import CoreData
import SwiftUI

struct MealRootView: View {
    /// The module's own Core Data context — set by `MealTrackerModule.rootView(context:container:)`.
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container

    /// The Mac sidebar's own selection when it picks the section; nil on the
    /// phone, where the tab bar's selection below does.
    var section: Binding<String>?
    @State private var ownSection = MealTrackerModule.sections[0].id

    var body: some View {
        ModuleTabView(selection: section ?? $ownSection, sections: MealTrackerModule.sections) { section in
            switch section.id {
            case "history": PastWeeksScreen()
            case "ideas": IdeasScreen()
            default: WeekScreen()
            }
        }
        .tint(MealTrackerModule.accent.color)
        .task { await MealPlanReminder.reschedule() }
        #if DEBUG
        .task {
            guard MealDebugSeed.isRequested else { return }
            // Waits for iCloud like the other seeders do, so a seeded second
            // device doesn't make a planner of its own before the first
            // device's has arrived.
            guard await CloudKitImportGate.waitForFirstImport(of: container) else { return }
            MealDebugSeed.run(context: context, container: container)
        }
        #endif
    }
}
