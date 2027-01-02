import Core
import CoreData
import SwiftUI

struct MealRootView: View {
    /// The module's own Core Data context — set by `MealTrackerModule.rootView(context:container:)`.
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container

    /// The Mac sidebar's own selection when it picks the section; nil on the
    /// phone, where the section pill's selection below does.
    var section: Binding<String>?
    @State private var ownSection = MealTrackerModule.sections[0].id
    @State private var router = MealRouter()
    @ObservedObject private var notifications = SharedChangeNotificationRouter.shared

    var body: some View {
        ModuleTabView(selection: section ?? $ownSection, sections: MealTrackerModule.sections) { section in
            switch section.id {
            case "history": PastWeeksScreen()
            case "ideas": IdeasScreen()
            default: WeekScreen()
            }
        }
        .moduleTint()
        .environment(router)
        // `initial`: a tap that launched the app set it before this was here.
        .onChange(of: notifications.destinationToOpen, initial: true) { _, destination in
            guard let destination = destination.flatMap(MealDestination.init) else { return }
            notifications.destinationToOpen = nil
            router.pending = destination
        }
        // Not under something that's open: it would change the tab behind it.
        .onChange(of: router.pending != nil && !router.isBusy, initial: true) { _, goes in
            if goes { (section ?? $ownSection).wrappedValue = "week" }
        }
        .task { await MealPlanReminder.reschedule() }
        // The app does this at launch; again here for a launch that didn't.
        .task {
            if let container { MealPrepReminders.start(container: container) }
        }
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
