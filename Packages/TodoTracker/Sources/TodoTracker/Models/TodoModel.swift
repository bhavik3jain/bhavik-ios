import CoreData
import Foundation

/// Builds the Core Data model behind To-Do, by hand rather than a
/// `.xcdatamodeld`, the same as `PointsModel` and for the same reasons.
///
/// Core Data rather than SwiftData because a list is shareable with a partner
/// via `CKShare`, which SwiftData has no support for at all. The CKShare root
/// is the **list**: every to-do hangs off one, whether it's planned for a day
/// or waiting in At Some Point, so a single share hands over the lot.
///
/// | Swift class      | Core Data entity name |
/// |------------------|-----------------------|
/// | `SharedTodoList` | `SharedTodoList`      |
/// | `SharedTodoItem` | `SharedTodoItem`      |
///
/// Entity names are CloudKit record types (`CD_` + name) and must never be
/// renamed once in Production — that orphans every record already there.
/// Adding an entity or attribute needs the Console schema ritual (README →
/// Data and sync); `CloudKitSchemaInitializer` covers this model.
public enum TodoModel {
    enum EntityName {
        static let list = "SharedTodoList"
        static let item = "SharedTodoItem"
    }

    @MainActor
    public static func make() -> NSManagedObjectModel {
        let model = NSManagedObjectModel()

        let list = entity(EntityName.list, SharedTodoList.self)
        let item = entity(EntityName.item, SharedTodoItem.self)

        list.properties = [
            attribute("name", .stringAttributeType, default: SharedTodoList.defaultName),
            attribute("createdAt", .dateAttributeType, default: Date.now),
        ]
        item.properties = [
            attribute("title", .stringAttributeType, default: ""),
            attribute("notes", .stringAttributeType, default: ""),
            // A string and not a date on purpose: see `TodoDay`.
            attribute("dayKey", .stringAttributeType, default: ""),
            attribute("sortOrder", .doubleAttributeType, default: 0.0),
            optionalDate("completedAt"),
            attribute("createdAt", .dateAttributeType, default: Date.now),
        ]

        // Both sides carry `inverseRelationship` — Core Data throws "no
        // inverse relationship" at container load otherwise.
        let (items, itemList) = toManyPair("items", inverse: "list", from: list, to: item, rule: .cascadeDeleteRule)
        list.properties += [items]
        item.properties += [itemList]

        model.entities = [list, item]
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

    private static func optionalDate(_ name: String) -> NSAttributeDescription {
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = .dateAttributeType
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
