import CoreData
import Foundation

/// The CKShare root: the league itself, every person and every season in it.
@objc(SharedFantasyLeague)
public final class SharedFantasyLeague: NSManagedObject, Identifiable {
    static let defaultName = "Fantasy Football"

    @NSManaged public var name: String
    @NSManaged public var createdAt: Date

    @NSManaged public var managers: Set<SharedFantasyManager>?
    @NSManaged public var seasons: Set<SharedFantasySeason>?

    public convenience init(context: NSManagedObjectContext, name: String) {
        let entity = NSEntityDescription.entity(forEntityName: FantasyModel.EntityName.league, in: context)!
        self.init(entity: entity, insertInto: context)
        self.name = name
        self.createdAt = .now
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedFantasyLeague> {
        let request = NSFetchRequest<SharedFantasyLeague>(entityName: FantasyModel.EntityName.league)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// One person, the same one in every season they play.
@objc(SharedFantasyManager)
public final class SharedFantasyManager: NSManagedObject, Identifiable {
    @NSManaged public var name: String
    /// Other ways the name has been written, as JSON. Read through `aliases`.
    @NSManaged public var aliasesEncoded: String
    @NSManaged public var createdAt: Date

    @NSManaged public var league: SharedFantasyLeague?
    @NSManaged public var memberships: Set<SharedFantasyMember>?
    @NSManaged public var results: Set<SharedFantasyResult>?

    public convenience init(name: String, league: SharedFantasyLeague, asOf now: Date = .now) {
        let context = league.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: FantasyModel.EntityName.manager, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: league, self)
        self.name = name
        self.createdAt = now
        self.league = league
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedFantasyManager> {
        let request = NSFetchRequest<SharedFantasyManager>(entityName: FantasyModel.EntityName.manager)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// One year of the league.
@objc(SharedFantasySeason)
public final class SharedFantasySeason: NSManagedObject, Identifiable {
    static let defaultWeekCount = 14

    @NSManaged public var year: Int16
    /// Whole cents, nil when nobody knows. Read through `buyIn`.
    @NSManaged public var buyInCents: NSNumber?
    @NSManaged public var weeklyPrizeCents: NSNumber?
    /// nil when second place wins nothing.
    @NSManaged public var runnerUpPrizeCents: NSNumber?
    @NSManaged public var weekCount: Int16
    /// A real moment, not a day: everyone has to be online at once.
    @NSManaged public var draftDate: Date?
    @NSManaged public var draftOrderNote: String
    @NSManaged public var leagueLink: String
    @NSManaged public var notes: String
    @NSManaged public var createdAt: Date

    @NSManaged public var league: SharedFantasyLeague?
    @NSManaged public var members: Set<SharedFantasyMember>?
    @NSManaged public var results: Set<SharedFantasyResult>?

    public convenience init(year: Int, league: SharedFantasyLeague, asOf now: Date = .now) {
        let context = league.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: FantasyModel.EntityName.season, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: league, self)
        self.year = Int16(clamping: year)
        self.createdAt = now
        self.league = league
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedFantasySeason> {
        let request = NSFetchRequest<SharedFantasySeason>(entityName: FantasyModel.EntityName.season)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// Somebody playing in one season.
@objc(SharedFantasyMember)
public final class SharedFantasyMember: NSManagedObject, Identifiable {
    /// nil until their buy-in has come in.
    @NSManaged public var buyInPaidAt: Date?
    /// Read through `position`.
    @NSManaged public var draftPosition: NSNumber?

    @NSManaged public var season: SharedFantasySeason?
    @NSManaged public var manager: SharedFantasyManager?

    public convenience init(manager: SharedFantasyManager, season: SharedFantasySeason) {
        let context = season.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: FantasyModel.EntityName.member, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: season, self)
        self.season = season
        self.manager = manager
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedFantasyMember> {
        let request = NSFetchRequest<SharedFantasyMember>(entityName: FantasyModel.EntityName.member)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// One win: a week, second place or the championship. A tie is one of these
/// for each winner.
@objc(SharedFantasyResult)
public final class SharedFantasyResult: NSManagedObject, Identifiable {
    /// Read through `slot`, with `week`.
    @NSManaged public var kindRaw: String
    @NSManaged public var week: Int16
    /// nil until the prize has been handed over.
    @NSManaged public var paidOutAt: Date?
    /// Set only when they were paid something other than the usual prize.
    @NSManaged public var amountCents: NSNumber?
    @NSManaged public var createdAt: Date

    @NSManaged public var season: SharedFantasySeason?
    @NSManaged public var manager: SharedFantasyManager?

    public convenience init(_ slot: FantasySlot, manager: SharedFantasyManager, season: SharedFantasySeason, asOf now: Date = .now) {
        let context = season.managedObjectContext!
        let entity = NSEntityDescription.entity(forEntityName: FantasyModel.EntityName.result, in: context)!
        self.init(entity: entity, insertInto: context)
        context.assignToStore(of: season, self)
        self.kindRaw = slot.kind.rawValue
        self.week = Int16(clamping: slot.week ?? 0)
        self.createdAt = now
        self.season = season
        self.manager = manager
    }

    @nonobjc public static func fetchRequest(
        predicate: NSPredicate? = nil,
        sortDescriptors: [NSSortDescriptor] = []
    ) -> NSFetchRequest<SharedFantasyResult> {
        let request = NSFetchRequest<SharedFantasyResult>(entityName: FantasyModel.EntityName.result)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return request
    }
}

/// What there is to win.
public enum FantasySlot: Hashable, Sendable {
    case week(Int)
    case runnerUp
    case champion

    /// Stored on `SharedFantasyResult.kindRaw`, so never renamed.
    enum Kind: String {
        case week, runnerUp, champion
    }

    var kind: Kind {
        switch self {
        case .week: .week
        case .runnerUp: .runnerUp
        case .champion: .champion
        }
    }

    var week: Int? {
        if case .week(let number) = self { number } else { nil }
    }

    var title: String {
        switch self {
        case .week(let number): "Week \(number)"
        case .runnerUp: "Runner-up"
        case .champion: "Champion"
        }
    }

    /// The weeks in order, then second place, then first.
    var order: Int {
        switch self {
        case .week(let number): number
        case .runnerUp: .max - 1
        case .champion: .max
        }
    }
}

extension NSManagedObjectContext {
    /// Puts a new object in the same store as the one it hangs off. Left to
    /// itself Core Data puts every new object in the first store — the private
    /// one — and a season added to a league shared *with* this device would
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

    /// Names this row of this device's store.
    var uri: String { objectID.uriRepresentation().absoluteString }
}

// MARK: - Behaviour

public extension SharedFantasyLeague {
    var id: NSManagedObjectID { objectID }
}

public extension SharedFantasyManager {
    var id: NSManagedObjectID { objectID }
}

extension SharedFantasyManager {
    /// Unreadable ones count as none.
    var aliases: [String] {
        get { (try? JSONDecoder().decode([String].self, from: Data(aliasesEncoded.utf8))) ?? [] }
        set {
            guard newValue != aliases else { return }
            aliasesEncoded = newValue.isEmpty ? "" : (try? JSONEncoder().encode(newValue)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        }
    }

    /// Remembers other spellings, leaving out any that are only the name again.
    func learn(_ spellings: [String]) {
        var known = aliases
        for spelling in spellings {
            let key = FantasyNames.key(spelling)
            guard !key.isEmpty, key != FantasyNames.key(name), !known.contains(where: { FantasyNames.key($0) == key }) else { continue }
            known.append(spelling)
        }
        aliases = known
    }

    /// Only somebody who never played can be deleted: anyone else is part of
    /// a year's results.
    var hasPlayed: Bool {
        (memberships ?? []).contains { !$0.isGone } || (results ?? []).contains { !$0.isGone }
    }
}

public extension SharedFantasySeason {
    var id: NSManagedObjectID { objectID }
}

extension SharedFantasySeason {
    var buyIn: Int? {
        get { buyInCents?.intValue }
        set { buyInCents = newValue.map(NSNumber.init(value:)) }
    }

    var weeklyPrize: Int? {
        get { weeklyPrizeCents?.intValue }
        set { weeklyPrizeCents = newValue.map(NSNumber.init(value:)) }
    }

    var runnerUpPrize: Int? {
        get { runnerUpPrizeCents?.intValue }
        set { runnerUpPrizeCents = newValue.map(NSNumber.init(value:)) }
    }

    var livingMembers: [SharedFantasyMember] { (members ?? []).filter { !$0.isGone } }
    var livingResults: [SharedFantasyResult] { (results ?? []).filter { !$0.isGone } }
}

public extension SharedFantasyMember {
    var id: NSManagedObjectID { objectID }
}

extension SharedFantasyMember {
    var position: Int? {
        get { draftPosition?.intValue }
        set { draftPosition = newValue.map(NSNumber.init(value:)) }
    }

    /// Who this is, or itself when the person hasn't synced yet: iCloud
    /// delivers records in no set order.
    var personID: String {
        if let manager, !manager.isGone { manager.uri } else { uri }
    }
}

public extension SharedFantasyResult {
    var id: NSManagedObjectID { objectID }
}

extension SharedFantasyResult {
    var slot: FantasySlot {
        switch FantasySlot.Kind(rawValue: kindRaw) {
        case .champion: .champion
        case .runnerUp: .runnerUp
        case .week, nil: .week(Int(week))
        }
    }

    var amount: Int? {
        get { amountCents?.intValue }
        set { amountCents = newValue.map(NSNumber.init(value:)) }
    }

    var personID: String {
        if let manager, !manager.isGone { manager.uri } else { uri }
    }
}
