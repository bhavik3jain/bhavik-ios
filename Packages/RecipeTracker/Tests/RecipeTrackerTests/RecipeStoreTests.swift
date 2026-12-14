import Core
import CoreData
import Foundation
import ObjectiveC
import Testing
@testable import RecipeTracker

/// Ties a returned context's lifetime to its container — see Fuel's tests.
private nonisolated(unsafe) var associatedContainerKey: UInt8 = 0

/// A fresh, uniquely-named in-memory container per test: Swift Testing runs
/// tests in parallel, and two containers under one name share a store URL.
@MainActor
func makeRecipeContainer() -> NSPersistentCloudKitContainer {
    CloudSharedStore.makeContainer(
        name: "RecipeTests-\(UUID().uuidString)",
        model: RecipeModel.make(),
        containerID: "iCloud.com.bhavikjain.trackers.tests",
        inMemory: true
    )
}

@MainActor
func makeCookbook() -> SharedCookbook {
    let container = makeRecipeContainer()
    let context = container.viewContext
    objc_setAssociatedObject(context, &associatedContainerKey, container, .OBJC_ASSOCIATION_RETAIN)
    return CookbookResolver.forWriting(in: context, container: container)
}

private let start = Date(timeIntervalSince1970: 1_780_000_000)

// MARK: - The model

/// CloudKit refuses a store whose attributes have no default, whose
/// relationships have no inverse, or that asks for uniqueness — at launch, as
/// a `fatalError`, and never in a test that doesn't look.
@MainActor
@Test func theModelIsOneCloudKitTakes() throws {
    let model = RecipeModel.make()
    #expect(model.entities.compactMap(\.name).sorted() == ["SharedCookbook", "SharedRecipe", "SharedRecipeCook", "SharedRecipeWay"])
    for entity in model.entities {
        #expect(entity.uniquenessConstraints.isEmpty)
        for attribute in entity.attributesByName.values {
            #expect(attribute.isOptional || attribute.defaultValue != nil, "\(entity.name ?? "").\(attribute.name) has no default")
        }
        for relationship in entity.relationshipsByName.values {
            #expect(relationship.inverseRelationship != nil)
            #expect(relationship.isOptional)
            #expect(!relationship.isOrdered)
        }
    }
    let way = try #require(model.entitiesByName["SharedRecipeWay"])
    #expect(Set(way.attributesByName.keys) == ["name", "note", "correctionsEncoded", "order", "createdAt", "updatedAt"], "Nothing the parser reads is ever stored")
}

// MARK: - The cookbook

@MainActor
@Test func theCookbookIsMadeOnceAndReused() throws {
    let container = makeRecipeContainer()
    let context = container.viewContext
    let first = CookbookResolver.forWriting(in: context, container: container)
    try context.save()
    #expect(CookbookResolver.forWriting(in: context, container: container) == first)
    #expect(CookbookResolver.own(in: context, container: container) == first)
    #expect(first.objectID.persistentStore == container.privatePersistentStore, "A new cookbook is this device's own")
}

@MainActor
@Test func aPartnersCookbookTakesNewRecipesIntoItsOwnStore() throws {
    let container = makeRecipeContainer()
    let context = container.viewContext
    let own = CookbookResolver.forWriting(in: context, container: container)
    // Stands in for a partner's cookbook arriving through an accepted share:
    // same entity, but in the shared-scope store.
    let sharedStore = try #require(container.persistentStoreCoordinator.persistentStores.first { $0 != container.privatePersistentStore })
    let partners = SharedCookbook(context: context, name: "Partner's")
    context.assign(partners, to: sharedStore)
    try context.save()

    let chosen = CookbookResolver.forWriting(in: context, container: container)
    #expect(chosen == partners, "New recipes go where the partner can see them")

    // Every child lands in its parent's store, or the save fails as a
    // relationship across two.
    let saved = RecipeDraft(.newRecipe, name: "Toast", note: "* bread").apply(to: nil, way: nil, cookbook: { chosen })
    saved.recipe.addWay(note: "* rye")
    let cook = try #require(saved.recipe.recordCook())
    try context.save()
    #expect(saved.recipe.objectID.persistentStore == sharedStore)
    #expect(saved.recipe.orderedWays.allSatisfy { $0.objectID.persistentStore == sharedStore })
    #expect(cook.objectID.persistentStore == sharedStore)

    #expect(CookbookResolver.own(in: context, container: container) == own, "Share with Partner still shares this person's own")
}

// MARK: - Recipes

@MainActor
@Test func deletingARecipeTakesItsWaysAndCooks() throws {
    let cookbook = makeCookbook()
    let context = try #require(cookbook.managedObjectContext)
    let recipe = SharedRecipe(name: "Toast", cookbook: cookbook)
    recipe.addWay(note: "* bread")
    recipe.addWay(note: "* rye")
    recipe.recordCook(asOf: start)
    try context.save()

    context.delete(recipe)
    #expect(recipe.isGone, "Before the save too: a view redraws on the delete itself")
    try context.save()
    #expect(recipe.isGone)
    #expect(try context.count(for: SharedRecipeWay.fetchRequest()) == 0)
    #expect(try context.count(for: SharedRecipeCook.fetchRequest()) == 0)
    #expect(try context.count(for: SharedCookbook.fetchRequest()) == 1)
}

@MainActor
@Test func waysKeepTheirOrderAndTheirNames() throws {
    let recipe = SharedRecipe(name: "Toast", cookbook: makeCookbook())
    let first = recipe.addWay(note: "a", asOf: start)
    let second = recipe.addWay(note: "b", asOf: start)
    #expect(recipe.orderedWays == [first, second])
    #expect(recipe.title(of: first) == "First way")
    #expect(recipe.title(of: second) == "Second way")
    second.name = "  For guests "
    #expect(recipe.title(of: second) == "For guests")
    #expect(SharedRecipeWay.defaultTitle(at: 11) == "Way 12")

    // The same number from two devices: whoever wrote first comes first.
    let third = recipe.addWay(note: "c", asOf: start.addingTimeInterval(60))
    third.order = first.order
    #expect(recipe.orderedWays == [first, third, second])
}

@MainActor
@Test func oneDinnerIsOneCook() throws {
    let recipe = SharedRecipe(name: "Toast", cookbook: makeCookbook())
    #expect(recipe.lastCookedAt == nil)
    #expect(recipe.recordCook(asOf: start) != nil)
    #expect(recipe.recordCook(asOf: start.addingTimeInterval(5)) == nil, "A double tap on Done")
    #expect(recipe.recordCook(asOf: start.addingTimeInterval(86_400)) != nil)
    #expect(recipe.cooks?.count == 2)
    #expect(recipe.lastCookedAt == start.addingTimeInterval(86_400))
}

@MainActor
@Test func anUnchangedNoteIsNothingToSave() throws {
    let recipe = SharedRecipe(name: "Toast", cookbook: makeCookbook(), asOf: start)
    let way = recipe.addWay(note: "Pan:\n* bread", asOf: start)
    let context = try #require(recipe.managedObjectContext)
    try context.save()

    way.update(note: "Pan:\n* bread", corrections: RecipeCorrections(), asOf: start.addingTimeInterval(60))
    #expect(!context.hasChanges, "Saving the same words would still be an upload and an alert")

    var corrections = RecipeCorrections()
    corrections.setPlace(.place(.oven), forHeading: "pan")
    way.update(note: "Pan:\n* bread", corrections: corrections, asOf: start.addingTimeInterval(60))
    #expect(way.corrections == corrections)
    #expect(recipe.updatedAt == start.addingTimeInterval(60))
    #expect(way.parsed.groups[0].place == .oven)
}

@MainActor
@Test func sharedTextIsTheNameAndTheNoteAsTyped() {
    let recipe = SharedRecipe(name: "Toast", cookbook: makeCookbook())
    #expect(recipe.shareText(way: nil) == "Toast")
    let note = "Pan:\r\n*  bread\n\n\t1.) butter "
    let way = recipe.addWay(note: note)
    #expect(recipe.shareText(way: way) == "Toast\n" + note)
}

// MARK: - What a partner is told

@MainActor
private func described(_ object: NSManagedObject, _ kind: SharedChangeKind, _ properties: Set<String> = []) -> String? {
    RecipeTrackerModule.describeSharedChange(object, SharedObjectChange(kind: kind, updatedProperties: properties))?.action
}

@MainActor
@Test func sharedChangesSayWhatHappenedToWhichDish() throws {
    let cookbook = makeCookbook()
    let recipe = SharedRecipe(name: "Toast", cookbook: cookbook, asOf: start)
    let way = recipe.addWay(note: "* bread", asOf: start)
    let cook = try #require(recipe.recordCook(asOf: start))

    #expect(described(recipe, .inserted) == "added Toast")
    #expect(described(way, .inserted) == nil, "The recipe has said so")
    #expect(described(recipe, .updated, ["name", "updatedAt"]) == "changed Toast")
    #expect(described(recipe, .deleted) == "deleted Toast")
    #expect(described(cook, .inserted) == "cooked Toast")
    #expect(described(cook, .updated) == nil)

    // One edit: the way says it, the recipe's new date doesn't say it again.
    #expect(described(way, .updated, ["note", "updatedAt"]) == "changed Toast")
    #expect(described(recipe, .updated, ["updatedAt"]) == nil)
    #expect(described(recipe, .updated, ["updatedAt", "cooks"]) == nil)
    #expect(described(way, .updated, ["order"]) == nil)

    let second = recipe.addWay(note: "* rye", asOf: start.addingTimeInterval(3_600))
    #expect(described(second, .inserted) == "added another way to Toast")
    #expect(described(cookbook, .inserted) == "shared Cookbook")
    // Core Data marks it changed for every recipe added to it or deleted.
    #expect(described(cookbook, .updated, ["recipes"]) == nil)
    #expect(described(cookbook, .updated, ["name"]) == "updated Cookbook")

    let description = RecipeTrackerModule.describeSharedChange(way, SharedObjectChange(kind: .updated, updatedProperties: ["note"]))
    #expect(description?.rootID == cookbook.objectID)
    #expect(description?.action.contains("bread") == false, "The dish's name, never its note")
}

/// With two timers going in one recipe, the tap used to guess at one.
@MainActor
@Test func aTappedTimerOpensItsOwnLineOfItsOwnWay() throws {
    let recipe = SharedRecipe(name: "Toast", cookbook: makeCookbook())
    let first = recipe.addWay(note: "* simmer 3-4 mins\n* bake 20 mins")
    let second = recipe.addWay(note: "* toast 2 mins")

    let simmer = CookTimers.place(line: first.parsed.lines[0], mark: 0, way: first)
    let opened = try #require(CookingRequest(recipe: recipe, timerPlace: simmer))
    #expect(opened.way == first)
    #expect(opened.line == first.parsed.lines[0].id)

    // Its way has been removed since: the recipe, from wherever it was left.
    let gone = CookTimerPlace(way: "x-coredata://A/SharedRecipeWay/p9", line: 0, mark: 0).string
    let fallback = try #require(CookingRequest(recipe: recipe, timerPlace: gone))
    #expect(fallback.way == second)
    #expect(fallback.line == nil)

    #expect(CookingRequest(recipe: SharedRecipe(name: "Only a name", cookbook: makeCookbook()), timerPlace: nil) == nil)
}

@MainActor
@Test func aWayThatHasComeLooseSaysNothing() throws {
    let recipe = SharedRecipe(name: "Toast", cookbook: makeCookbook())
    let way = recipe.addWay(note: "* bread")
    way.recipe = nil
    #expect(described(way, .updated, ["note"]) == nil)
    recipe.cookbook = nil
    #expect(described(recipe, .updated, ["name"]) == nil)
}

// MARK: - The module

@MainActor
@Test func theModuleOpensOnRecipes() {
    #expect(RecipeTrackerModule.sections.map(\.id) == ["recipes"])
    #expect(RecipeTrackerModule.sections.first?.title == "Recipes")
    #expect(RecipeTrackerModule.accent.name == "Recipes")
}

#if DEBUG
@MainActor
@Test func theSeederFillsAnEmptyStoreOnce() throws {
    let container = makeRecipeContainer()
    let context = container.viewContext
    RecipeDebugSeed.run(context: context, container: container, asOf: start)
    let recipes = try context.fetch(SharedRecipe.fetchRequest())
    #expect(recipes.count == RecipeSamples.all.count)
    #expect(recipes.count { $0.orderedWays.count == 2 } == 2)
    let cooked = recipes.compactMap(\.lastCookedAt)
    #expect(cooked.count == 3)
    #expect(cooked.allSatisfy { $0 <= start && $0 > start.addingTimeInterval(-14 * 86_400) })
    #expect(!context.hasChanges)

    RecipeDebugSeed.run(context: context, container: container, asOf: start)
    #expect(try context.count(for: SharedRecipe.fetchRequest()) == RecipeSamples.all.count, "A second run adds nothing")
}
#endif
