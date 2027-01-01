import CoreData
import Foundation

/// Builds the Core Data model behind Fantasy, by hand rather than a
/// `.xcdatamodeld`, the same as `TodoModel` and for the same reasons.
///
/// The CKShare root is the **league**: its people and its seasons hang off
/// it, so a single share hands over every year.
///
/// | Swift class            | Core Data entity name  |
/// |------------------------|------------------------|
/// | `SharedFantasyLeague`  | `SharedFantasyLeague`  |
/// | `SharedFantasyManager` | `SharedFantasyManager` |
/// | `SharedFantasySeason`  | `SharedFantasySeason`  |
/// | `SharedFantasyMember`  | `SharedFantasyMember`  |
/// | `SharedFantasyResult`  | `SharedFantasyResult`  |
///
/// Entity names are CloudKit record types (`CD_` + name) and must never be
/// renamed once in Production — that orphans every record already there.
/// Adding an entity or attribute needs the Console schema ritual (README →
/// Data and sync); `CloudKitSchemaInitializer` covers this model.
///
/// Money is whole cents. An amount nobody knows is nil and never 0, which
/// would read as a free league and drag every total down with it.
public enum FantasyModel {
    enum EntityName {
        static let league = "SharedFantasyLeague"
        static let manager = "SharedFantasyManager"
        static let season = "SharedFantasySeason"
        static let member = "SharedFantasyMember"
        static let result = "SharedFantasyResult"
    }

    @MainActor
    public static func make() -> NSManagedObjectModel {
        let model = NSManagedObjectModel()

        let league = entity(EntityName.league, SharedFantasyLeague.self)
        let manager = entity(EntityName.manager, SharedFantasyManager.self)
        let season = entity(EntityName.season, SharedFantasySeason.self)
        let member = entity(EntityName.member, SharedFantasyMember.self)
        let result = entity(EntityName.result, SharedFantasyResult.self)

        league.properties = [
            attribute("name", .stringAttributeType, default: SharedFantasyLeague.defaultName),
            attribute("createdAt", .dateAttributeType, default: Date.now),
        ]
        manager.properties = [
            attribute("name", .stringAttributeType, default: ""),
            attribute("aliasesEncoded", .stringAttributeType, default: ""),
            attribute("createdAt", .dateAttributeType, default: Date.now),
        ]
        season.properties = [
            attribute("year", .integer16AttributeType, default: 0),
            optional("buyInCents", .integer64AttributeType),
            optional("weeklyPrizeCents", .integer64AttributeType),
            optional("runnerUpPrizeCents", .integer64AttributeType),
            attribute("weekCount", .integer16AttributeType, default: SharedFantasySeason.defaultWeekCount),
            optional("draftDate", .dateAttributeType),
            attribute("draftOrderNote", .stringAttributeType, default: ""),
            attribute("leagueLink", .stringAttributeType, default: ""),
            attribute("notes", .stringAttributeType, default: ""),
            attribute("createdAt", .dateAttributeType, default: Date.now),
        ]
        member.properties = [
            optional("buyInPaidAt", .dateAttributeType),
            optional("draftPosition", .integer16AttributeType),
        ]
        result.properties = [
            attribute("kindRaw", .stringAttributeType, default: FantasySlot.Kind.week.rawValue),
            attribute("week", .integer16AttributeType, default: 0),
            optional("paidOutAt", .dateAttributeType),
            optional("amountCents", .integer64AttributeType),
            attribute("createdAt", .dateAttributeType, default: Date.now),
        ]

        // Both sides carry `inverseRelationship` — Core Data throws "no
        // inverse relationship" at container load otherwise.
        let (managers, managerLeague) = toManyPair("managers", inverse: "league", from: league, to: manager, rule: .cascadeDeleteRule)
        let (seasons, seasonLeague) = toManyPair("seasons", inverse: "league", from: league, to: season, rule: .cascadeDeleteRule)
        let (members, memberSeason) = toManyPair("members", inverse: "season", from: season, to: member, rule: .cascadeDeleteRule)
        let (results, resultSeason) = toManyPair("results", inverse: "season", from: season, to: result, rule: .cascadeDeleteRule)
        // Nullify, not cascade: a person going must never take a year's
        // results with them.
        let (memberships, memberManager) = toManyPair("memberships", inverse: "manager", from: manager, to: member, rule: .nullifyDeleteRule)
        let (wins, resultManager) = toManyPair("results", inverse: "manager", from: manager, to: result, rule: .nullifyDeleteRule)
        league.properties += [managers, seasons]
        manager.properties += [managerLeague, memberships, wins]
        season.properties += [seasonLeague, members, results]
        member.properties += [memberSeason, memberManager]
        result.properties += [resultSeason, resultManager]

        model.entities = [league, manager, season, member, result]
        return model
    }

    // MARK: - Builders

    private static func entity(_ name: String, _ type: NSManagedObject.Type) -> NSEntityDescription {
        let entity = NSEntityDescription()
        entity.name = name
        entity.managedObjectClassName = NSStringFromClass(type)
        return entity
    }

    /// CloudKit takes a non-optional attribute only with a default.
    private static func attribute(_ name: String, _ type: NSAttributeType, default value: Any) -> NSAttributeDescription {
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = type
        attribute.isOptional = false
        attribute.defaultValue = value
        return attribute
    }

    /// Optional, for a figure or a moment nobody knows yet.
    private static func optional(_ name: String, _ type: NSAttributeType) -> NSAttributeDescription {
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = type
        attribute.isOptional = true
        return attribute
    }

    private static func toManyPair(
        _ name: String,
        inverse inverseName: String,
        from: NSEntityDescription,
        to: NSEntityDescription,
        rule: NSDeleteRule
    ) -> (toMany: NSRelationshipDescription, toOne: NSRelationshipDescription) {
        let toMany = NSRelationshipDescription()
        toMany.name = name
        toMany.destinationEntity = to
        toMany.minCount = 0
        toMany.maxCount = 0 // 0 means "to-many" to Core Data.
        toMany.deleteRule = rule
        toMany.isOptional = true

        let toOne = NSRelationshipDescription()
        toOne.name = inverseName
        toOne.destinationEntity = from
        toOne.minCount = 0
        toOne.maxCount = 1
        toOne.deleteRule = .nullifyDeleteRule
        toOne.isOptional = true

        toMany.inverseRelationship = toOne
        toOne.inverseRelationship = toMany
        return (toMany, toOne)
    }
}
