import Core
import CoreData
import Foundation

/// Which cookbook a new recipe goes into.
///
/// Normally there's exactly one: this person's own, created the first time
/// anything is added. Accepting a partner's share adds theirs alongside it,
/// and from then on new recipes go into the shared one so both people see
/// them. Everything already in the private cookbook stays put and is still
/// listed — the list shows every cookbook's recipes together — it just isn't
/// shared unless that one is shared too.
public enum CookbookResolver {
    /// Preference order: an editable cookbook shared with this device, then
    /// this device's own oldest, then a new one in the private store.
    ///
    /// Two private cookbooks can exist if a second device added something
    /// before its first sync arrived; oldest-first means both devices settle
    /// on the same one once it does.
    @MainActor
    public static func forWriting(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedCookbook {
        let cookbooks = all(in: context)
        if let container, let privateStore = container.privatePersistentStore {
            let sharedWithMe = cookbooks.first {
                // Where new data goes: the exact answer, not a view's cached one.
                $0.objectID.persistentStore != privateStore && SharingStatusResolver.canEditNow($0, in: container)
            }
            if let sharedWithMe { return sharedWithMe }
        }
        return own(in: context, container: container, among: cookbooks)
    }

    /// This device's own cookbook — the one it can share, rather than one a
    /// partner shared with it. Share with Partner goes through this, not
    /// `forWriting`: once a partner's share is accepted, `forWriting` hands
    /// back *their* cookbook, and the button would open their share as a mere
    /// participant (what the old Points tracker's Share did at first).
    @MainActor
    public static func own(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedCookbook {
        own(in: context, container: container, among: all(in: context))
    }

    @MainActor
    private static func all(in context: NSManagedObjectContext) -> [SharedCookbook] {
        (try? context.fetch(SharedCookbook.fetchRequest(
            sortDescriptors: [NSSortDescriptor(keyPath: \SharedCookbook.createdAt, ascending: true)]
        ))) ?? []
    }

    @MainActor
    private static func own(
        in context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer?,
        among cookbooks: [SharedCookbook]
    ) -> SharedCookbook {
        let privateStore = container?.privatePersistentStore
        if let own = cookbooks.first(where: { privateStore == nil || $0.objectID.persistentStore == privateStore }) {
            return own
        }

        // `name:` must be spelled out: a bare `SharedCookbook(context:)`
        // resolves to NSManagedObject's inherited `init(context:)`, whose body
        // isn't ours: the entity is looked up by class name, and our defaults
        // are never set.
        let cookbook = SharedCookbook(context: context, name: "Cookbook")
        if let privateStore {
            context.assign(cookbook, to: privateStore)
        }
        try? context.obtainPermanentIDs(for: [cookbook])
        return cookbook
    }
}
