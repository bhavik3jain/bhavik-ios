import Core
import CoreData
import Foundation

/// The CKShare root: every recipe belongs to one cookbook. Sharing it hands a
/// partner all of them.
@objc(SharedCookbook)
public final class SharedCookbook: NSManagedObject, Identifiable {
    @NSManaged public var name: String
    @NSManaged public var createdAt: Date

    @NSManaged public var recipes: Set<SharedRecipe>?

    public convenience init(context: NSManagedObjectContext, name: String = "Cookbook") {
        let entity = NSEntityDescription.entity(forEntityName: RecipeModel.EntityName.cookbook, in: context)!
        self.init(entity: entity, insertInto: context)
        self.name = name
        self.createdAt = .now
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedCookbook> {
        let request = NSFetchRequest<SharedCookbook>(entityName: RecipeModel.EntityName.cookbook)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// One dish. What's in it is its ways' notes.
@objc(SharedRecipe)
public final class SharedRecipe: NSManagedObject, Identifiable {
    @NSManaged public var name: String
    @NSManaged public var createdAt: Date
    @NSManaged public var updatedAt: Date
    /// What to do ahead of cooking it (`PrepStepCoding`), for Meals to take.
    /// Read it through `prep`.
    @NSManaged public var prepEncoded: String
    /// What Meals links to it by: the same on every device, which its URI
    /// isn't. Empty on one from before there were any, until it's linked.
    @NSManaged public var linkKey: String

    @NSManaged public var cookbook: SharedCookbook?
    @NSManaged public var ways: Set<SharedRecipeWay>?
    @NSManaged public var cooks: Set<SharedRecipeCook>?

    /// Inserted into the cookbook's own store: Core Data can't relate
    /// objects across stores, and a cookbook shared with this device lives
    /// in the shared one.
    public convenience init(name: String, cookbook: SharedCookbook, asOf now: Date = .now) {
        let context = cookbook.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: RecipeModel.EntityName.recipe, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: cookbook, self)
        self.name = name
        self.createdAt = now
        self.updatedAt = now
        self.linkKey = UUID().uuidString
        self.cookbook = cookbook
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedRecipe> {
        let request = NSFetchRequest<SharedRecipe>(entityName: RecipeModel.EntityName.recipe)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// One way of making it: a note, exactly as typed.
@objc(SharedRecipeWay)
public final class SharedRecipeWay: NSManagedObject, Identifiable {
    /// "" shows as "First way", "Second way", by order.
    @NSManaged public var name: String
    /// What was typed, every character of it.
    @NSManaged public var note: String
    /// What the person changed about how the note is read, as JSON
    /// (`RecipeCorrections`). "" for nothing.
    @NSManaged public var correctionsEncoded: String
    @NSManaged public var order: Int
    @NSManaged public var createdAt: Date
    @NSManaged public var updatedAt: Date

    @NSManaged public var recipe: SharedRecipe?

    public convenience init(recipe: SharedRecipe, note: String, order: Int, asOf now: Date = .now) {
        let context = recipe.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: RecipeModel.EntityName.way, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: recipe, self)
        self.note = note
        self.order = order
        self.createdAt = now
        self.updatedAt = now
        self.recipe = recipe
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedRecipeWay> {
        let request = NSFetchRequest<SharedRecipeWay>(entityName: RecipeModel.EntityName.way)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// One time it was cooked.
@objc(SharedRecipeCook)
public final class SharedRecipeCook: NSManagedObject, Identifiable {
    @NSManaged public var cookedAt: Date

    @NSManaged public var recipe: SharedRecipe?

    convenience init(recipe: SharedRecipe, cookedAt: Date) {
        let context = recipe.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: RecipeModel.EntityName.cook, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: recipe, self)
        self.cookedAt = cookedAt
        self.recipe = recipe
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedRecipeCook> {
        let request = NSFetchRequest<SharedRecipeCook>(entityName: RecipeModel.EntityName.cook)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

extension NSManagedObjectContext {
    /// Puts a new object in the same store as the one it hangs off. Left to
    /// itself Core Data puts every new object in the first store — the private
    /// one — and a recipe added to a cookbook shared *with* this device would
    /// then fail to save as a cross-store relationship.
    func assignToStore(of existing: NSManagedObject, _ new: NSManagedObject) {
        // A temporary ID has no store yet. Making it permanent fixes the store
        // `existing` was itself assigned to — without this, a way added to a
        // just-created recipe in a shared cookbook went private.
        if existing.objectID.isTemporaryID {
            try? obtainPermanentIDs(for: [existing])
        }
        guard let store = existing.objectID.persistentStore else { return }
        assign(new, to: store)
    }
}

// MARK: - Behaviour

public extension SharedCookbook {
    var id: NSManagedObjectID { objectID }
}

public extension SharedRecipeCook {
    var id: NSManagedObjectID { objectID }
}

extension NSManagedObject {
    /// Deleted, here or by a sync. Its attributes are then nil behind
    /// non-optional Swift types, and reading one traps with no message. A view
    /// that observes a recipe redraws on its delete, before whatever was
    /// showing it has let go, so every one of them checks this first — the
    /// crash Finance's swipe-to-delete had (November 2026).
    var isGone: Bool { isDeleted || managedObjectContext == nil }
}

public extension SharedRecipe {
    var id: NSManagedObjectID { objectID }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }

    var prep: [PrepStep] {
        get { PrepStepCoding.decode(prepEncoded) }
        set { prepEncoded = PrepStepCoding.encode(newValue) }
    }

    /// First way first. Two devices can give two ways the same number before
    /// either has synced, so when they were written decides after that.
    var orderedWays: [SharedRecipeWay] {
        (ways ?? []).filter { !$0.isGone }.sorted {
            $0.order != $1.order ? $0.order < $1.order : $0.createdAt < $1.createdAt
        }
    }

    /// "First way", "Second way", or what the person called it.
    func title(of way: SharedRecipeWay) -> String {
        way.title(at: orderedWays.firstIndex(of: way) ?? 0)
    }

    /// The last time it was cooked.
    var lastCookedAt: Date? { (cooks ?? []).filter { !$0.isGone }.map(\.cookedAt).max() }

    /// Records one cook. A second Done within a minute of the first is the
    /// same dinner: a double tap would otherwise say it was made twice.
    @discardableResult
    func recordCook(asOf now: Date = .now) -> SharedRecipeCook? {
        if let last = lastCookedAt, abs(now.timeIntervalSince(last)) < 60 { return nil }
        return SharedRecipeCook(recipe: self, cookedAt: now)
    }

    @discardableResult
    func addWay(note: String, corrections: RecipeCorrections = RecipeCorrections(), asOf now: Date = .now) -> SharedRecipeWay {
        let way = SharedRecipeWay(recipe: self, note: note, order: (orderedWays.last?.order ?? -1) + 1, asOf: now)
        way.correctionsEncoded = corrections.encoded
        return way
    }

    /// Its name, then each way's note, exactly as typed: what Share as Text
    /// hands over. A way that has been given a name says it.
    func shareText(way: SharedRecipeWay?) -> String {
        guard let way, !way.note.isEmpty else { return displayName }
        let named = way.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return [displayName + (named.isEmpty ? "" : " (\(named))"), way.note].joined(separator: "\n")
    }
}

public extension SharedRecipeWay {
    var id: NSManagedObjectID { objectID }

    var corrections: RecipeCorrections {
        get { RecipeCorrections.decode(correctionsEncoded) }
        set { correctionsEncoded = newValue.encoded }
    }

    /// Never saves over the note with the same words: an unchanged note is
    /// nothing to upload and nothing to tell a partner about.
    func update(note: String, corrections: RecipeCorrections, asOf now: Date = .now) {
        let encoded = corrections.encoded
        guard note != self.note || encoded != correctionsEncoded else { return }
        if note != self.note { self.note = note }
        if encoded != correctionsEncoded { correctionsEncoded = encoded }
        updatedAt = now
        recipe?.updatedAt = now
    }

    /// `index` is its place among the recipe's ways, from zero.
    func title(at index: Int) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultTitle(at: index) : trimmed
    }

    nonisolated static func defaultTitle(at index: Int) -> String {
        let ordinals = ["First", "Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh", "Eighth", "Ninth", "Tenth"]
        return ordinals.indices.contains(index) ? "\(ordinals[index]) way" : "Way \(index + 1)"
    }
}
