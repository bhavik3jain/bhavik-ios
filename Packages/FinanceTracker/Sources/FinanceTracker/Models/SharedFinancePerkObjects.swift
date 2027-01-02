import CoreData
import Foundation

/// One credit or benefit that comes with a card: "Dining credit", $10, every
/// month. It hangs off the card, so the household's share covers it and
/// deleting the card takes it along.
@objc(SharedFinanceCardPerk)
public final class SharedFinanceCardPerk: NSManagedObject, Identifiable {
    @NSManaged public var name: String
    /// What it's worth each time it resets; 0 for one with no amount, like a
    /// lounge visit, which is used or not.
    @NSManaged public var value: Double
    @NSManaged public var frequencyRaw: String
    @NSManaged public var resetRaw: String
    /// Its last day, "2027-03-31", for one that isn't for good; empty otherwise.
    @NSManaged public var endsOn: String
    @NSManaged public var notes: String
    @NSManaged public var sortOrder: Int
    @NSManaged public var createdAt: Date

    @NSManaged public var card: SharedFinanceAccount?
    @NSManaged public var uses: Set<SharedFinancePerkUse>?

    public convenience init(name: String, card: SharedFinanceAccount) {
        let context = card.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: FinanceModel.EntityName.cardPerk, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: card, self)
        self.name = name
        self.sortOrder = ((card.perks ?? []).map(\.sortOrder).max() ?? -1) + 1
        self.createdAt = .now
        self.card = card
    }

    convenience init(copying perk: SharedFinanceCardPerk, onto card: SharedFinanceAccount) {
        self.init(name: perk.name, card: card)
        value = perk.value
        frequencyRaw = perk.frequencyRaw
        resetRaw = perk.resetRaw
        endsOn = perk.endsOn
        notes = perk.notes
        createdAt = perk.createdAt
    }

    @nonobjc public static func fetchRequest() -> NSFetchRequest<SharedFinanceCardPerk> {
        NSFetchRequest<SharedFinanceCardPerk>(entityName: FinanceModel.EntityName.cardPerk)
    }
}

/// One time a perk was used, all of it or part.
///
/// Only the day is kept, never which month or half-year it counted for: that's
/// read off the perk, so changing how often one resets doesn't strand what was
/// already used. A day and not a `Date`, which is a different day further west.
@objc(SharedFinancePerkUse)
public final class SharedFinancePerkUse: NSManagedObject, Identifiable {
    /// "2026-12-24".
    @NSManaged public var usedOn: String
    @NSManaged public var amount: Double
    @NSManaged public var createdAt: Date

    @NSManaged public var perk: SharedFinanceCardPerk?

    public convenience init(perk: SharedFinanceCardPerk, day: String, amount: Double) {
        let context = perk.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: FinanceModel.EntityName.perkUse, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: perk, self)
        self.usedOn = day
        self.amount = amount
        self.createdAt = .now
        self.perk = perk
    }

    @nonobjc public static func fetchRequest() -> NSFetchRequest<SharedFinancePerkUse> {
        NSFetchRequest<SharedFinancePerkUse>(entityName: FinanceModel.EntityName.perkUse)
    }
}
