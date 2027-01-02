import Core
import CoreData
import Foundation

/// Which league a new season goes into.
///
/// Normally there's exactly one: this person's own, created the first time
/// anything is added. Accepting someone's share adds theirs alongside it, and
/// from then on new seasons go into the shared one so everyone sees them. The
/// same arrangement as To-Do's `TodoListResolver`.
public enum FantasyLeagueResolver {
    /// Preference order: an editable league shared with this device, then
    /// this device's own oldest, then a new one in the private store.
    ///
    /// Two private leagues can exist if a second device added something
    /// before its first sync arrived; oldest-first means both devices settle
    /// on the same one once it does.
    @MainActor
    public static func forWriting(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedFantasyLeague {
        existing(in: context, container: container) ?? make(in: context, container: container)
    }

    /// The league `forWriting` would answer with, without making one: for
    /// looking at what's already there, which mustn't write anything.
    @MainActor
    static func existing(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedFantasyLeague? {
        let leagues = all(in: context)
        if let container, let privateStore = container.privatePersistentStore {
            let sharedWithMe = leagues.first {
                // Where new data goes: the exact answer, not a view's cached one.
                $0.objectID.persistentStore != privateStore && SharingStatusResolver.canEditNow($0, in: container)
            }
            if let sharedWithMe { return sharedWithMe }
        }
        return own(among: leagues, container: container)
    }

    /// This device's own league — the one it can share, rather than one
    /// someone shared with it. Share goes through this, not `forWriting`:
    /// once a share is accepted, `forWriting` hands back *their* league.
    @MainActor
    public static func own(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedFantasyLeague {
        own(among: all(in: context), container: container) ?? make(in: context, container: container)
    }

    @MainActor
    private static func all(in context: NSManagedObjectContext) -> [SharedFantasyLeague] {
        ((try? context.fetch(SharedFantasyLeague.fetchRequest(
            sortDescriptors: [NSSortDescriptor(keyPath: \SharedFantasyLeague.createdAt, ascending: true)]
        ))) ?? []).filter { !$0.isGone }
    }

    @MainActor
    private static func own(among leagues: [SharedFantasyLeague], container: NSPersistentCloudKitContainer?) -> SharedFantasyLeague? {
        let privateStore = container?.privatePersistentStore
        return leagues.first { privateStore == nil || $0.objectID.persistentStore == privateStore }
    }

    @MainActor
    private static func make(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedFantasyLeague {
        // `name:` must be spelled out: a bare `SharedFantasyLeague(context:)`
        // resolves to NSManagedObject's inherited `init(context:)`, whose body
        // isn't ours: the entity is looked up by class name, and our defaults
        // are never set.
        let league = SharedFantasyLeague(context: context, name: SharedFantasyLeague.defaultName)
        if let privateStore = container?.privatePersistentStore {
            context.assign(league, to: privateStore)
        }
        try? context.obtainPermanentIDs(for: [league])
        return league
    }
}
