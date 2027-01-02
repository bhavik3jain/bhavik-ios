import CoreData
import Foundation

/// Builds the Core Data model behind Recipes, by hand rather than a
/// `.xcdatamodeld`, the same as `FuelModel` and for the same reasons.
///
/// Core Data rather than SwiftData because a cookbook is shareable with a
/// partner via `CKShare`, which SwiftData has no support for at all. The
/// CKShare root is the **cookbook**: every recipe, every way of making it and
/// every time it was cooked hangs off one, so a single share hands over the lot.
///
/// | Swift class       | Core Data entity name |
/// |-------------------|-----------------------|
/// | `SharedCookbook`   | `SharedCookbook`   |
/// | `SharedRecipe`     | `SharedRecipe`     |
/// | `SharedRecipeWay`  | `SharedRecipeWay`  |
/// | `SharedRecipeCook` | `SharedRecipeCook` |
///
/// What's stored of a recipe is its note, exactly as typed. Nothing the
/// parser reads out of it is ever an attribute here: CloudKit applies records
/// whole and in no set order, so a recipe in pieces could arrive in pieces.
///
/// Entity names are CloudKit record types (`CD_` + name) and must never be
/// renamed once in Production — that orphans every record already there.
/// Adding an entity or attribute needs the Console schema ritual (README →
/// Data and sync); `CloudKitSchemaInitializer` covers this model.
public enum RecipeModel {
    enum EntityName {
        static let cookbook = "SharedCookbook"
        static let recipe = "SharedRecipe"
        static let way = "SharedRecipeWay"
        static let cook = "SharedRecipeCook"
    }

    @MainActor
    public static func make() -> NSManagedObjectModel {
        let model = NSManagedObjectModel()

        let cookbook = entity(EntityName.cookbook, SharedCookbook.self)
        let recipe = entity(EntityName.recipe, SharedRecipe.self)
        let way = entity(EntityName.way, SharedRecipeWay.self)
        let cook = entity(EntityName.cook, SharedRecipeCook.self)

        cookbook.properties = [
            string("name", default: ""),
            date("createdAt", default: .now),
        ]
        recipe.properties = [
            string("name", default: ""),
            date("createdAt", default: .now),
            date("updatedAt", default: .now),
            string("prepEncoded", default: ""),
            string("linkKey", default: ""),
        ]
        way.properties = [
            string("name", default: ""),
            string("note", default: ""),
            string("correctionsEncoded", default: ""),
            integer("order", default: 0),
            date("createdAt", default: .now),
            date("updatedAt", default: .now),
        ]
        cook.properties = [
            date("cookedAt", default: .now),
        ]

        // Both sides of every pair carry `inverseRelationship` — Core Data
        // throws "no inverse relationship" at container load otherwise.
        let (recipes, recipeCookbook) = toManyPair("recipes", inverse: "cookbook", from: cookbook, to: recipe)
        let (ways, wayRecipe) = toManyPair("ways", inverse: "recipe", from: recipe, to: way)
        let (cooks, cookRecipe) = toManyPair("cooks", inverse: "recipe", from: recipe, to: cook)

        cookbook.properties += [recipes]
        recipe.properties += [recipeCookbook, ways, cooks]
        way.properties += [wayRecipe]
        cook.properties += [cookRecipe]

        model.entities = [cookbook, recipe, way, cook]
        return model
    }

    // MARK: - Builders

    private static func entity(_ name: String, _ type: NSManagedObject.Type) -> NSEntityDescription {
        let entity = NSEntityDescription()
        entity.name = name
        entity.managedObjectClassName = NSStringFromClass(type)
        return entity
    }

    private static func string(_ name: String, default value: String) -> NSAttributeDescription {
        attribute(name, .stringAttributeType, default: value)
    }

    private static func date(_ name: String, default value: Date) -> NSAttributeDescription {
        attribute(name, .dateAttributeType, default: value)
    }

    private static func integer(_ name: String, default value: Int) -> NSAttributeDescription {
        attribute(name, .integer64AttributeType, default: value)
    }

    private static func attribute(_ name: String, _ type: NSAttributeType, default value: Any) -> NSAttributeDescription {
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = type
        attribute.isOptional = false
        attribute.defaultValue = value
        return attribute
    }

    /// Cascade throughout: a way or a cook means nothing without its recipe.
    private static func toManyPair(
        _ name: String,
        inverse inverseName: String,
        from: NSEntityDescription,
        to: NSEntityDescription
    ) -> (toMany: NSRelationshipDescription, toOne: NSRelationshipDescription) {
        let toMany = NSRelationshipDescription()
        toMany.name = name
        toMany.destinationEntity = to
        toMany.minCount = 0
        toMany.maxCount = 0 // 0 means "to-many" to Core Data.
        toMany.deleteRule = .cascadeDeleteRule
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
