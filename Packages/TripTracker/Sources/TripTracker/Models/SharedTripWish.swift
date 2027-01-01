import CoreData
import Foundation

/// Somewhere to go one day, before there are any dates: "Trip Ideas" on
/// screen. Called a wish in code because an "idea" is already a stop inside a
/// trip that has no day yet (`SharedItineraryItem.isUnassigned`).
///
/// It hangs off no trip but off a `SharedTripWishList`, which is what's shared.
@objc(SharedTripWish)
public final class SharedTripWish: NSManagedObject, Identifiable {
    @NSManaged public var title: String
    /// What was picked in the destination search, "Porto, Portugal".
    @NSManaged public var destination: String
    /// `NSNumber?` for the reason on `SharedTrip.latitudeNumber`.
    @NSManaged var latitudeNumber: NSNumber?
    @NSManaged var longitudeNumber: NSNumber?
    @NSManaged public var lengthRaw: String
    @NSManaged public var notes: String
    @NSManaged public var link: String
    /// Among the ideas of its length — see `TripOrder`.
    @NSManaged public var sortOrder: Double
    @NSManaged public var createdAt: Date

    @NSManaged public var list: SharedTripWishList?

    /// Inserted into the list's own store: Core Data can't relate objects
    /// across stores, and a list shared with this device lives in the shared
    /// one.
    public convenience init(list: SharedTripWishList, title: String, length: TripLength, asOf now: Date = .now) {
        let context = list.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: TripModel.EntityName.wish, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: list, self)
        self.title = title
        self.lengthRaw = length.rawValue
        self.createdAt = now
        self.list = list
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedTripWish> {
        let request = NSFetchRequest<SharedTripWish>(entityName: TripModel.EntityName.wish)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

public extension SharedTripWish {
    var id: NSManagedObjectID { objectID }

    var latitude: Double? {
        get { latitudeNumber?.doubleValue }
        set { latitudeNumber = newValue.map(NSNumber.init) }
    }

    var longitude: Double? {
        get { longitudeNumber?.doubleValue }
        set { longitudeNumber = newValue.map(NSNumber.init) }
    }

    var length: TripLength {
        get { TripLength(rawValue: lengthRaw) ?? .weekend }
        set { lengthRaw = newValue.rawValue }
    }
}
