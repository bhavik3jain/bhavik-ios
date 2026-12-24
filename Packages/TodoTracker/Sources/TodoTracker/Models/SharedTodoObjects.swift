import CoreData
import Foundation

/// The CKShare root: every to-do belongs to one list. Sharing it hands a
/// partner all of them, the week and At Some Point alike.
@objc(SharedTodoList)
public final class SharedTodoList: NSManagedObject, Identifiable {
    static let defaultName = "To-Do"

    @NSManaged public var name: String
    @NSManaged public var createdAt: Date

    @NSManaged public var items: Set<SharedTodoItem>?

    public convenience init(context: NSManagedObjectContext, name: String) {
        let entity = NSEntityDescription.entity(forEntityName: TodoModel.EntityName.list, in: context)!
        self.init(entity: entity, insertInto: context)
        self.name = name
        self.createdAt = .now
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedTodoList> {
        let request = NSFetchRequest<SharedTodoList>(entityName: TodoModel.EntityName.list)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// One to-do, planned for a day or for At Some Point.
@objc(SharedTodoItem)
public final class SharedTodoItem: NSManagedObject, Identifiable {
    @NSManaged public var title: String
    @NSManaged public var notes: String
    /// "2026-12-24", or empty for At Some Point. Read it through `day`.
    ///
    /// A string and not a `Date` on purpose: a date is a moment, so a to-do
    /// planned for Monday would move to Sunday for a partner, or for the same
    /// person, in a time zone further west.
    @NSManaged public var dayKey: String
    /// Where it stands among the open to-dos of its day. A fraction, so one
    /// can go between two others by rewriting only itself (`TodoOrder`).
    @NSManaged public var sortOrder: Double
    /// When it was checked off; nil while it's still to do.
    @NSManaged public var completedAt: Date?
    @NSManaged public var createdAt: Date

    @NSManaged public var list: SharedTodoList?

    /// Inserted into the list's own store: Core Data can't relate objects
    /// across stores, and a list shared with this device lives in the shared
    /// one.
    public convenience init(title: String, day: TodoDay? = nil, list: SharedTodoList, asOf now: Date = .now) {
        let context = list.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: TodoModel.EntityName.item, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: list, self)
        self.title = title
        self.dayKey = day?.key ?? ""
        self.createdAt = now
        self.list = list
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedTodoItem> {
        let request = NSFetchRequest<SharedTodoItem>(entityName: TodoModel.EntityName.item)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

extension NSManagedObjectContext {
    /// Puts a new object in the same store as the one it hangs off. Left to
    /// itself Core Data puts every new object in the first store — the private
    /// one — and a to-do added to a list shared *with* this device would then
    /// fail to save as a cross-store relationship.
    func assignToStore(of existing: NSManagedObject, _ new: NSManagedObject) {
        // A temporary ID has no store yet. Making it permanent fixes the store
        // `existing` was itself assigned to.
        if existing.objectID.isTemporaryID {
            try? obtainPermanentIDs(for: [existing])
        }
        guard let store = existing.objectID.persistentStore else { return }
        assign(new, to: store)
    }
}

extension NSManagedObject {
    /// Deleted here or by a partner. A view can still be holding it for a
    /// moment, and reading its attributes then crashes.
    var isGone: Bool { isDeleted || managedObjectContext == nil }
}

// MARK: - Behaviour

public extension SharedTodoList {
    var id: NSManagedObjectID { objectID }
}

public extension SharedTodoItem {
    var id: NSManagedObjectID { objectID }

    /// The day it's planned for, nil for At Some Point. A key that can't be
    /// read counts as At Some Point too, so the to-do never disappears.
    var day: TodoDay? { TodoDay(key: dayKey) }

    var isDone: Bool { completedAt != nil }
}

extension SharedTodoItem {
    /// Names this row of this device's store: what a drag carries, and what a
    /// list row is known by.
    var uri: String { objectID.uriRepresentation().absoluteString }
}
