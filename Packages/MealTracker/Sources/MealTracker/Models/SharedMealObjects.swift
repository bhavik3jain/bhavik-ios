import Core
import CoreData
import Foundation

/// The CKShare root: every meal, person and idea belongs to one planner.
/// Sharing it hands over all of them.
@objc(SharedMealPlanner)
public final class SharedMealPlanner: NSManagedObject, Identifiable {
    static let defaultName = "Meals"

    @NSManaged public var name: String
    @NSManaged public var createdAt: Date
    /// When the household eats, as minutes of the day. Read them through
    /// `times`.
    @NSManaged public var breakfastMinute: Int
    @NSManaged public var lunchMinute: Int
    @NSManaged public var dinnerMinute: Int

    @NSManaged public var people: Set<SharedMealPerson>?
    @NSManaged public var entries: Set<SharedMealEntry>?
    @NSManaged public var ideas: Set<SharedMealIdea>?

    public convenience init(context: NSManagedObjectContext, name: String) {
        let entity = NSEntityDescription.entity(forEntityName: MealModel.EntityName.planner, in: context)!
        self.init(entity: entity, insertInto: context)
        self.name = name
        self.createdAt = .now
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedMealPlanner> {
        let request = NSFetchRequest<SharedMealPlanner>(entityName: MealModel.EntityName.planner)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// Someone in the household, who can have something different from the rest.
@objc(SharedMealPerson)
public final class SharedMealPerson: NSManagedObject, Identifiable {
    /// What a meal knows them by (`MealEater`). A UUID and not the name, so
    /// renaming someone renames them everywhere.
    @NSManaged public var personKey: String
    @NSManaged public var name: String
    @NSManaged public var sortOrder: Double
    @NSManaged public var createdAt: Date

    @NSManaged public var planner: SharedMealPlanner?

    public convenience init(name: String, key: String = UUID().uuidString, planner: SharedMealPlanner, asOf now: Date = .now) {
        self.init(entityName: MealModel.EntityName.person, planner: planner)
        self.personKey = key
        self.name = name
        self.createdAt = now
        self.planner = planner
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedMealPerson> {
        let request = NSFetchRequest<SharedMealPerson>(entityName: MealModel.EntityName.person)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// One meal, for everyone or for some of them, at one of a day's meals.
@objc(SharedMealEntry)
public final class SharedMealEntry: NSManagedObject, Identifiable {
    /// "2026-12-24". Read it through `day`; see `MealDay` for why it isn't a
    /// `Date`.
    @NSManaged public var dayKey: String
    @NSManaged public var slotRaw: String
    /// Empty unless something's planned.
    @NSManaged public var title: String
    @NSManaged public var stateRaw: String
    /// Who it's for. Empty means everyone no other meal in the slot names.
    /// Read it through `eaters`.
    @NSManaged public var eatersEncoded: String
    @NSManaged public var notes: String
    @NSManaged public var sortOrder: Double
    @NSManaged public var createdAt: Date
    /// Which of the day's extras, and what it's called. Empty for the others.
    @NSManaged public var slotKey: String
    @NSManaged public var slotName: String
    /// Minutes of the day, `MealTimes.unset` for the household's usual time.
    /// Read it through `time`.
    @NSManaged public var timeMinute: Int
    /// What to do ahead of it (`PrepStepCoding`). Read it through `prep`.
    @NSManaged public var prepEncoded: String

    @NSManaged public var planner: SharedMealPlanner?

    convenience init(_ ref: MealSlotRef, planner: SharedMealPlanner, asOf now: Date = .now) {
        self.init(day: ref.day, slot: ref.slot, planner: planner, asOf: now)
        self.slotKey = ref.key
    }

    public convenience init(day: MealDay, slot: MealSlot, planner: SharedMealPlanner, asOf now: Date = .now) {
        self.init(entityName: MealModel.EntityName.entry, planner: planner)
        self.dayKey = day.key
        self.slotRaw = slot.rawValue
        self.createdAt = now
        self.planner = planner
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedMealEntry> {
        let request = NSFetchRequest<SharedMealEntry>(entityName: MealModel.EntityName.entry)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// Something the household likes to have, to pick from when planning.
@objc(SharedMealIdea)
public final class SharedMealIdea: NSManagedObject, Identifiable {
    @NSManaged public var title: String
    /// "Italian". Empty for none.
    @NSManaged public var category: String
    /// A finer heading inside the category: "Regular", "Fun". Empty for none.
    @NSManaged public var group: String
    /// What it can be made with, as a JSON list. Read it through `variants`.
    @NSManaged public var variantsEncoded: String
    @NSManaged public var link: String
    @NSManaged public var notes: String
    @NSManaged public var sortOrder: Double
    @NSManaged public var createdAt: Date
    /// What to do ahead of it, copied onto each meal planned from it. Read it
    /// through `prep`.
    @NSManaged public var prepEncoded: String
    /// The saved recipe it's linked to: a key that means the same on every
    /// device, and its name, for someone the recipe isn't shared with.
    @NSManaged public var recipeKey: String
    @NSManaged public var recipeName: String

    @NSManaged public var planner: SharedMealPlanner?

    public convenience init(title: String, planner: SharedMealPlanner, asOf now: Date = .now) {
        self.init(entityName: MealModel.EntityName.idea, planner: planner)
        self.title = title
        self.createdAt = now
        self.planner = planner
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedMealIdea> {
        let request = NSFetchRequest<SharedMealIdea>(entityName: MealModel.EntityName.idea)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

private extension NSManagedObject {
    /// Inserted into the planner's own store: Core Data can't relate objects
    /// across stores, and a planner shared with this device lives in the
    /// shared one.
    convenience init(entityName: String, planner: SharedMealPlanner) {
        let context = planner.managedObjectContext!
        self.init(entity: NSEntityDescription.entity(forEntityName: entityName, in: context)!, insertInto: context)
        context.assignToStore(of: planner, self)
    }
}

extension NSManagedObjectContext {
    /// Puts a new object in the same store as the one it hangs off. Left to
    /// itself Core Data puts every new object in the first store — the private
    /// one — and a meal added to a planner shared *with* this device would
    /// then fail to save as a cross-store relationship.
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

    /// Names this row of this device's store: what a screen's values know the
    /// object behind them by.
    var uri: String { objectID.uriRepresentation().absoluteString }
}

/// Something that hangs off a planner.
protocol MealPlanPart: NSManagedObject {
    var planner: SharedMealPlanner? { get }
}

extension SharedMealPerson: MealPlanPart {}
extension SharedMealEntry: MealPlanPart {}
extension SharedMealIdea: MealPlanPart {}

// MARK: - Behaviour

public extension SharedMealPlanner {
    var id: NSManagedObjectID { objectID }
}

extension SharedMealPlanner {
    /// The usual time for one that isn't a time at all.
    var times: MealTimes {
        func read(_ minute: Int, _ fallback: Int) -> Int { ClockTime.range.contains(minute) ? minute : fallback }
        return MealTimes(
            breakfast: read(breakfastMinute, MealTimes.breakfastDefault),
            lunch: read(lunchMinute, MealTimes.lunchDefault),
            dinner: read(dinnerMinute, MealTimes.dinnerDefault)
        )
    }
}

public extension SharedMealPerson {
    var id: NSManagedObjectID { objectID }
}

public extension SharedMealEntry {
    var id: NSManagedObjectID { objectID }

    /// Nil for a key that can't be read. There's no day to show it on then.
    var day: MealDay? { MealDay(key: dayKey) }

    var slot: MealSlot {
        get { MealSlot(raw: slotRaw) }
        set { slotRaw = newValue.rawValue }
    }

    /// A meal with no words to it reads as not decided, never as a blank line.
    var state: MealState {
        get { MealState(raw: stateRaw, title: title) }
        set { stateRaw = newValue.rawValue }
    }
}

extension SharedMealEntry {
    var eaters: [MealEater] {
        get { MealEater.decode(eatersEncoded) }
        set { eatersEncoded = MealEater.encode(newValue) }
    }

    /// The meal of the day it's in. Nil for a day that can't be read.
    var ref: MealSlotRef? {
        day.map { MealSlotRef(day: $0, slot: slot, key: slot == .extra ? slotKey : "") }
    }

    var time: Int? {
        get { ClockTime.range.contains(timeMinute) ? timeMinute : nil }
        set { timeMinute = newValue ?? MealTimes.unset }
    }

    var prep: [PrepStep] {
        get { PrepStepCoding.decode(prepEncoded) }
        set { prepEncoded = PrepStepCoding.encode(newValue) }
    }

    /// Puts it in another meal of the day, or on another day.
    func move(to ref: MealSlotRef, name: String, time: Int?) {
        if dayKey != ref.day.key { dayKey = ref.day.key }
        if slotRaw != ref.slot.rawValue { slotRaw = ref.slot.rawValue }
        if slotKey != ref.key { slotKey = ref.key }
        if slotName != name { slotName = name }
        if self.time != time { self.time = time }
    }
}

public extension SharedMealIdea {
    var id: NSManagedObjectID { objectID }

    var variants: [String] {
        get { MealVariants.decode(variantsEncoded) }
        set { variantsEncoded = MealVariants.encode(newValue) }
    }
}

extension SharedMealIdea {
    var prep: [PrepStep] {
        get { PrepStepCoding.decode(prepEncoded) }
        set { prepEncoded = PrepStepCoding.encode(newValue) }
    }
}
