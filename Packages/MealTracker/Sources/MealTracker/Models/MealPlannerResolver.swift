import Core
import CoreData
import Foundation

/// Which planner a new meal, person or idea goes into.
///
/// Normally there's exactly one: this person's own, created the first time
/// anything is added. Accepting someone's share adds theirs alongside it, and
/// from then on new things go into the shared one so everyone sees them.
/// Everything already in the private planner stays put and is still listed —
/// the screens show every planner's meals together — it just isn't shared
/// unless that one is shared too. The same arrangement as To-Do's
/// `TodoListResolver`.
public enum MealPlannerResolver {
    /// Preference order: an editable planner shared with this device, then
    /// this device's own oldest, then a new one in the private store.
    ///
    /// Two private planners can exist if a second device added something
    /// before its first sync arrived; oldest-first means both devices settle
    /// on the same one once it does.
    @MainActor
    public static func forWriting(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedMealPlanner {
        let planners = all(in: context)
        if let container, let privateStore = container.privatePersistentStore {
            let sharedWithMe = planners.first {
                // Where new data goes: the exact answer, not a view's cached one.
                $0.objectID.persistentStore != privateStore && SharingStatusResolver.canEditNow($0, in: container)
            }
            if let sharedWithMe { return sharedWithMe }
        }
        return own(in: context, container: container, among: planners)
    }

    /// This device's own planner — the one it can share, rather than one
    /// shared with it. Share Meals goes through this, not
    /// `forWriting`: once someone's share is accepted, `forWriting` hands
    /// back *their* planner, and the button would open their share as a mere
    /// participant (what Points' Share did at first).
    @MainActor
    public static func own(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedMealPlanner {
        own(in: context, container: container, among: all(in: context))
    }

    /// The one new things would go into, from what a view already has: nothing
    /// is made, and a view-only answer comes from the cache. For showing whose
    /// names to offer, never for writing.
    @MainActor
    static func current(
        among planners: some Sequence<SharedMealPlanner>,
        container: NSPersistentCloudKitContainer?
    ) -> SharedMealPlanner? {
        let alive = planners.filter { !$0.isGone }.sorted { $0.createdAt < $1.createdAt }
        guard let container, let privateStore = container.privatePersistentStore else { return alive.first }
        return alive.first { $0.objectID.persistentStore != privateStore && canEdit($0, in: container) }
            ?? alive.first { $0.objectID.persistentStore == privateStore }
    }

    @MainActor
    private static func all(in context: NSManagedObjectContext) -> [SharedMealPlanner] {
        (try? context.fetch(SharedMealPlanner.fetchRequest(
            sortDescriptors: [NSSortDescriptor(keyPath: \SharedMealPlanner.createdAt, ascending: true)]
        ))) ?? []
    }

    @MainActor
    private static func own(
        in context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer?,
        among planners: [SharedMealPlanner]
    ) -> SharedMealPlanner {
        let privateStore = container?.privatePersistentStore
        if let own = planners.first(where: { privateStore == nil || $0.objectID.persistentStore == privateStore }) {
            return own
        }

        // `name:` must be spelled out: a bare `SharedMealPlanner(context:)`
        // resolves to NSManagedObject's inherited `init(context:)`, whose body
        // isn't ours — see `HouseholdResolver.own` in Points.
        let planner = SharedMealPlanner(context: context, name: SharedMealPlanner.defaultName)
        if let privateStore {
            context.assign(planner, to: privateStore)
        }
        try? context.obtainPermanentIDs(for: [planner])
        return planner
    }
}
