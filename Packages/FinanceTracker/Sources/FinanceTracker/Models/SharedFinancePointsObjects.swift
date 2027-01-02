import CoreData
import Foundation

/// One loyalty account: a card's rewards, a hotel programme, an airline's
/// miles. It hangs off the household like every other account, so the one
/// Finance share covers it, but it is never money: nothing that adds up
/// dollars (`MonthSummary`, budgets, the Numbers sheet) reads it.
///
/// A new dataset. The old Points tracker kept its own in a store of its own
/// (`SharedPointsAccount`); nothing here reads or deletes those records.
@objc(SharedFinancePointsAccount)
public final class SharedFinancePointsAccount: NSManagedObject, Identifiable {
    /// What the reader calls it: "Travel Card", "Harbor Hotels".
    @NSManaged public var name: String
    /// The programme behind it, if that differs from the name.
    @NSManaged public var program: String
    @NSManaged public var kindRaw: String
    @NSManaged public var memberNumber: String
    /// Elite tier, for hotels and airlines: "Gold".
    @NSManaged public var status: String
    @NSManaged public var expiresAt: Date?
    @NSManaged public var notes: String
    /// Closed accounts stay for their history but are left out of new months.
    @NSManaged public var isArchived: Bool
    @NSManaged public var sortOrder: Int
    @NSManaged public var createdAt: Date

    @NSManaged public var household: SharedFinanceHousehold?
    @NSManaged public var owner: SharedFinanceOwner?
    @NSManaged public var balances: Set<SharedFinancePointsBalance>?

    public convenience init(
        name: String,
        kind: FinancePointsKind,
        household: SharedFinanceHousehold,
        owner: SharedFinanceOwner? = nil
    ) {
        let context = household.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: FinanceModel.EntityName.pointsAccount, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: household, self)
        self.name = name
        self.kindRaw = kind.rawValue
        self.sortOrder = ((household.pointsAccounts ?? []).map(\.sortOrder).max() ?? -1) + 1
        self.createdAt = .now
        self.household = household
        self.owner = owner
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedFinancePointsAccount> {
        let request = NSFetchRequest<SharedFinancePointsAccount>(entityName: FinanceModel.EntityName.pointsAccount)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// What one points account stood at in one month.
@objc(SharedFinancePointsBalance)
public final class SharedFinancePointsBalance: NSManagedObject, Identifiable {
    @NSManaged public var amount: Int
    /// False until someone has entered it this month, or said it hasn't
    /// changed. Until then `amount` is a zero nobody typed.
    @NSManaged public var edited: Bool

    @NSManaged public var account: SharedFinancePointsAccount?
    @NSManaged public var month: SharedFinanceMonth?

    public convenience init(account: SharedFinancePointsAccount, month: SharedFinanceMonth, amount: Int, edited: Bool) {
        let context = month.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: FinanceModel.EntityName.pointsBalance, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: month, self)
        self.amount = amount
        self.edited = edited
        self.account = account
        self.month = month
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedFinancePointsBalance> {
        let request = NSFetchRequest<SharedFinancePointsBalance>(entityName: FinanceModel.EntityName.pointsBalance)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}
