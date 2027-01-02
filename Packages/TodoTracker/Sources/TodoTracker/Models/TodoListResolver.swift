import Core
import CoreData
import Foundation

/// Which list a new to-do goes into.
///
/// Normally there's exactly one: this person's own, created the first time
/// anything is added. Accepting a partner's share adds theirs alongside it,
/// and from then on new to-dos go into the shared one so both people see
/// them. Everything already in the private list stays put and is still
/// listed — the screens show every list's to-dos together — it just isn't
/// shared unless that one is shared too.
public enum TodoListResolver {
    /// Preference order: an editable list shared with this device, then
    /// this device's own oldest, then a new one in the private store.
    ///
    /// Two private lists can exist if a second device added something
    /// before its first sync arrived; oldest-first means both devices settle
    /// on the same one once it does.
    @MainActor
    public static func forWriting(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedTodoList {
        let lists = all(in: context)
        if let container, let privateStore = container.privatePersistentStore {
            let sharedWithMe = lists.first {
                // Where new data goes: the exact answer, not a view's cached one.
                $0.objectID.persistentStore != privateStore && SharingStatusResolver.canEditNow($0, in: container)
            }
            if let sharedWithMe { return sharedWithMe }
        }
        return own(in: context, container: container, among: lists)
    }

    /// This device's own list — the one it can share, rather than one a
    /// partner shared with it. Share with Partner goes through this, not
    /// `forWriting`: once a partner's share is accepted, `forWriting` hands
    /// back *their* list, and the button would open their share as a mere
    /// participant (what the old Points tracker's Share did at first).
    @MainActor
    public static func own(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedTodoList {
        own(in: context, container: container, among: all(in: context))
    }

    @MainActor
    private static func all(in context: NSManagedObjectContext) -> [SharedTodoList] {
        (try? context.fetch(SharedTodoList.fetchRequest(
            sortDescriptors: [NSSortDescriptor(keyPath: \SharedTodoList.createdAt, ascending: true)]
        ))) ?? []
    }

    @MainActor
    private static func own(
        in context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer?,
        among lists: [SharedTodoList]
    ) -> SharedTodoList {
        let privateStore = container?.privatePersistentStore
        if let own = lists.first(where: { privateStore == nil || $0.objectID.persistentStore == privateStore }) {
            return own
        }

        // `name:` must be spelled out: a bare `SharedTodoList(context:)`
        // resolves to NSManagedObject's inherited `init(context:)`, whose body
        // isn't ours: the entity is looked up by class name, and our defaults
        // are never set.
        let list = SharedTodoList(context: context, name: SharedTodoList.defaultName)
        if let privateStore {
            context.assign(list, to: privateStore)
        }
        try? context.obtainPermanentIDs(for: [list])
        return list
    }
}
