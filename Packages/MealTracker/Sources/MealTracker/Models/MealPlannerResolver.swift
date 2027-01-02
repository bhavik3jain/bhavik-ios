import Core
import CoreData
import Foundation

/// Which planner a new meal, person or idea goes into.
public enum MealPlannerResolver {
    /// The household's (`MealHouseholdChoice`), or a new one in the private
    /// store when there's none this person may write in.
    ///
    /// Only for writing. Share used to come through here too, by way of a
    /// function that made this person a planner of their own if they had none:
    /// someone in another household who tapped Share Meals invited people to
    /// an empty plan, and so did a second device before its first sync.
    /// Inviting only ever shares a household that's there, with something in
    /// it (`MealHouseholdSetup`).
    @MainActor
    public static func forWriting(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedMealPlanner {
        if let home = MealHousehold(in: context, container: container, isWriting: true).home { return home }

        // `name:` must be spelled out: a bare `SharedMealPlanner(context:)`
        // resolves to NSManagedObject's inherited `init(context:)`, whose body
        // isn't ours: the entity is looked up by class name, and our defaults
        // are never set.
        let planner = SharedMealPlanner(context: context, name: SharedMealPlanner.defaultName)
        if let privateStore = container?.privatePersistentStore {
            context.assign(planner, to: privateStore)
        }
        try? context.obtainPermanentIDs(for: [planner])
        return planner
    }
}
