import CoreData
import Foundation
import Testing
@testable import RecipeTracker

/// A store written by the version before prep steps, opened by this one. Core Data
/// works the change out by itself as long as everything new has a default; when
/// it can't, the app crashes at launch for everyone who already has it.
@Test @MainActor func aStoreFromBeforePrepStepsStillOpens() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "upgrade-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    func open(_ model: NSManagedObjectModel) throws -> NSPersistentContainer {
        let container = NSPersistentContainer(name: "Upgrade", managedObjectModel: model)
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: folder.appending(path: "Upgrade.sqlite"))]
        var failure: (any Error)?
        container.loadPersistentStores { failure = $1 }
        if let failure { throw failure }
        return container
    }

    let old = RecipeModel.make()
    let added: [String: Set<String>] = [
        "SharedRecipe": ["prepEncoded", "linkKey"],
    ]
    for (name, properties) in added {
        let entity = try #require(old.entitiesByName[name])
        entity.properties.removeAll { properties.contains($0.name) }
    }
    try {
        let container = try open(old)
        let row = NSManagedObject(entity: try #require(old.entitiesByName["SharedRecipe"]), insertInto: container.viewContext)
        row.setValue("Fish tacos", forKey: "name")
        try container.viewContext.save()
        try container.persistentStoreCoordinator.remove(container.persistentStoreCoordinator.persistentStores[0])
    }()

    let context = try open(RecipeModel.make()).viewContext
    let recipe = try #require(context.fetch(SharedRecipe.fetchRequest()).first)
    #expect(recipe.name == "Fish tacos")
    #expect(recipe.prep.isEmpty && recipe.linkKey.isEmpty)
}
