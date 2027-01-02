import CoreData
import Foundation

/// Builds the Core Data model behind Meals, by hand rather than a
/// `.xcdatamodeld`, the same as `TodoModel` and for the same reasons.
///
/// Core Data rather than SwiftData because a plan is shareable via `CKShare`,
/// which SwiftData has no support for at all. The CKShare root is the
/// **planner**: every meal, person and idea hangs off one, so a single share
/// hands over the lot.
///
/// | Swift class         | Core Data entity name |
/// |---------------------|-----------------------|
/// | `SharedMealPlanner` | `SharedMealPlanner`   |
/// | `SharedMealPerson`  | `SharedMealPerson`    |
/// | `SharedMealEntry`   | `SharedMealEntry`     |
/// | `SharedMealIdea`    | `SharedMealIdea`      |
///
/// Entity names are CloudKit record types (`CD_` + name) and must never be
/// renamed once in Production — that orphans every record already there.
/// Adding an entity or attribute needs the Console schema ritual (README →
/// Data and sync); `CloudKitSchemaInitializer` covers this model.
public enum MealModel {
    enum EntityName {
        static let planner = "SharedMealPlanner"
        static let person = "SharedMealPerson"
        static let entry = "SharedMealEntry"
        static let idea = "SharedMealIdea"
    }

    @MainActor
    public static func make() -> NSManagedObjectModel {
        let model = NSManagedObjectModel()

        let planner = entity(EntityName.planner, SharedMealPlanner.self)
        let person = entity(EntityName.person, SharedMealPerson.self)
        let entry = entity(EntityName.entry, SharedMealEntry.self)
        let idea = entity(EntityName.idea, SharedMealIdea.self)

        planner.properties = [
            attribute("name", .stringAttributeType, default: SharedMealPlanner.defaultName),
            attribute("createdAt", .dateAttributeType, default: Date.now),
            attribute("breakfastMinute", .integer64AttributeType, default: MealTimes.breakfastDefault),
            attribute("lunchMinute", .integer64AttributeType, default: MealTimes.lunchDefault),
            attribute("dinnerMinute", .integer64AttributeType, default: MealTimes.dinnerDefault),
        ]
        person.properties = [
            attribute("personKey", .stringAttributeType, default: ""),
            attribute("name", .stringAttributeType, default: ""),
            attribute("sortOrder", .doubleAttributeType, default: 0.0),
            attribute("createdAt", .dateAttributeType, default: Date.now),
        ]
        entry.properties = [
            // A string and not a date on purpose: see `MealDay`.
            attribute("dayKey", .stringAttributeType, default: ""),
            attribute("slotRaw", .stringAttributeType, default: MealSlot.dinner.rawValue),
            attribute("title", .stringAttributeType, default: ""),
            attribute("stateRaw", .stringAttributeType, default: MealState.planned.rawValue),
            // On the meal's own record and not rows of their own: see `MealEater`.
            attribute("eatersEncoded", .stringAttributeType, default: ""),
            attribute("notes", .stringAttributeType, default: ""),
            attribute("sortOrder", .doubleAttributeType, default: 0.0),
            attribute("createdAt", .dateAttributeType, default: Date.now),
            attribute("slotKey", .stringAttributeType, default: ""),
            attribute("slotName", .stringAttributeType, default: ""),
            attribute("timeMinute", .integer64AttributeType, default: MealTimes.unset),
            // Likewise on the record: see `PrepStep`.
            attribute("prepEncoded", .stringAttributeType, default: ""),
        ]
        idea.properties = [
            attribute("title", .stringAttributeType, default: ""),
            attribute("category", .stringAttributeType, default: ""),
            attribute("group", .stringAttributeType, default: ""),
            attribute("variantsEncoded", .stringAttributeType, default: ""),
            attribute("link", .stringAttributeType, default: ""),
            attribute("notes", .stringAttributeType, default: ""),
            attribute("sortOrder", .doubleAttributeType, default: 0.0),
            attribute("createdAt", .dateAttributeType, default: Date.now),
            attribute("prepEncoded", .stringAttributeType, default: ""),
            attribute("recipeKey", .stringAttributeType, default: ""),
            attribute("recipeName", .stringAttributeType, default: ""),
        ]

        // Both sides carry `inverseRelationship` — Core Data throws "no
        // inverse relationship" at container load otherwise.
        for (name, child) in [("people", person), ("entries", entry), ("ideas", idea)] {
            let (toMany, toOne) = toManyPair(name, inverse: "planner", from: planner, to: child, rule: .cascadeDeleteRule)
            planner.properties += [toMany]
            child.properties += [toOne]
        }

        model.entities = [planner, person, entry, idea]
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
