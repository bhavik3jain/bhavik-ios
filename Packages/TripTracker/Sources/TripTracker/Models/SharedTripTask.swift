import CoreData
import Foundation

/// Something still to arrange for a trip: a hotel to book, a flight to buy.
/// Backed by Core Data like every other trip child, so a shared trip carries
/// it. See `TripModel.swift` for why initializers go through
/// `NSEntityDescription.entity(forEntityName:in:)`.
@objc(SharedTripTask)
public final class SharedTripTask: NSManagedObject, Identifiable {
    @NSManaged public var title: String
    @NSManaged public var kindRaw: String
    @NSManaged public var notes: String
    @NSManaged public var link: String
    /// "2026-12-24", or empty for no due date. Read it through `due`.
    @NSManaged public var dueKey: String
    /// When it was ticked off; nil while it's still to arrange.
    @NSManaged public var completedAt: Date?
    /// A fraction, so one can go between two others by rewriting only itself
    /// (`TripOrder`).
    @NSManaged public var sortOrder: Double
    @NSManaged public var createdAt: Date

    @NSManaged public var trip: SharedTrip?

    /// Inserted into the trip's own store: Core Data can't relate objects
    /// across stores, and a trip shared with this device lives in the shared
    /// one.
    public convenience init(title: String, kind: TripTaskKind, due: TripDay? = nil, trip: SharedTrip, asOf now: Date = .now) {
        let context = trip.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: TripModel.EntityName.task, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: trip, self)
        self.title = title
        self.kindRaw = kind.rawValue
        self.dueKey = due?.key ?? ""
        self.createdAt = now
        self.trip = trip
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedTripTask> {
        let request = NSFetchRequest<SharedTripTask>(entityName: TripModel.EntityName.task)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

public extension SharedTripTask {
    var id: NSManagedObjectID { objectID }

    var kind: TripTaskKind {
        get { TripTaskKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }

    /// An unreadable key reads as no due date, so the task never disappears.
    var due: TripDay? { TripDay(key: dueKey) }

    var isDone: Bool { completedAt != nil }
}

extension SharedTripTask {
    /// Fetched, not read off `trip.tasks`: ticking a task changes the task,
    /// which the trip — the only object a screen would otherwise watch — never
    /// hears about.
    static func fetch(of trip: SharedTrip) -> NSFetchRequest<SharedTripTask> {
        fetchRequest(
            predicate: NSPredicate(format: "trip == %@", trip),
            sortDescriptors: [NSSortDescriptor(keyPath: \SharedTripTask.sortOrder, ascending: true)]
        )
    }
}
