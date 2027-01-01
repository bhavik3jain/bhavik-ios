import Core
import CoreData
import Foundation

/// The CKShare root of Trip Ideas: every idea belongs to one list, so sharing
/// it hands over the quick, weekend and long ones alike. Trips are shared one
/// by one and have nothing to do with it.
@objc(SharedTripWishList)
public final class SharedTripWishList: NSManagedObject, Identifiable {
    static let defaultName = "Trip Ideas"

    @NSManaged public var name: String
    @NSManaged public var createdAt: Date

    @NSManaged public var wishes: Set<SharedTripWish>?

    public convenience init(context: NSManagedObjectContext, name: String, asOf now: Date = .now) {
        let entity = NSEntityDescription.entity(forEntityName: TripModel.EntityName.wishList, in: context)!
        self.init(entity: entity, insertInto: context)
        self.name = name
        self.createdAt = now
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedTripWishList> {
        let request = NSFetchRequest<SharedTripWishList>(entityName: TripModel.EntityName.wishList)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// Which list a new trip idea goes into: the same arrangement as To-Do's
/// `TodoListResolver`. Normally there's one, made with the first idea. Once
/// someone's share is accepted theirs is beside it, new ideas go into that one
/// so both people see them, and the screens show every list's together.
@MainActor
enum TripWishListResolver {
    /// An editable list shared with this device, then this person's own
    /// oldest, then a new one in the private store. Oldest first, so two
    /// devices that each made one settle on the same one.
    static func forWriting(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedTripWishList {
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

    /// The one this person can share. Not `forWriting`, which after accepting
    /// a partner's share hands back theirs.
    static func own(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?) -> SharedTripWishList {
        own(in: context, container: container, among: all(in: context))
    }

    private static func all(in context: NSManagedObjectContext) -> [SharedTripWishList] {
        (try? context.fetch(SharedTripWishList.fetchRequest(
            sortDescriptors: [NSSortDescriptor(keyPath: \SharedTripWishList.createdAt, ascending: true)]
        ))) ?? []
    }

    private static func own(
        in context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer?,
        among lists: [SharedTripWishList]
    ) -> SharedTripWishList {
        let privateStore = container?.privatePersistentStore
        if let own = lists.first(where: { privateStore == nil || $0.objectID.persistentStore == privateStore }) {
            return own
        }
        let list = SharedTripWishList(context: context, name: SharedTripWishList.defaultName)
        if let privateStore { context.assign(list, to: privateStore) }
        try? context.obtainPermanentIDs(for: [list])
        return list
    }
}
