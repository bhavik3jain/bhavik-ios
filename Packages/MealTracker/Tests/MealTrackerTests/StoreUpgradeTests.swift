import CoreData
import Foundation
import Testing
@testable import MealTracker

/// A store written by the version before prep steps and meal times, opened by this one. Core Data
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

    let old = MealModel.make()
    let added: [String: Set<String>] = [
        "SharedMealPlanner": ["breakfastMinute", "lunchMinute", "dinnerMinute"],
        "SharedMealEntry": ["slotKey", "slotName", "timeMinute", "prepEncoded"],
        "SharedMealIdea": ["prepEncoded", "recipeKey", "recipeName"],
    ]
    for (name, properties) in added {
        let entity = try #require(old.entitiesByName[name])
        entity.properties.removeAll { properties.contains($0.name) }
    }
    try {
        let container = try open(old)
        let row = NSManagedObject(entity: try #require(old.entitiesByName["SharedMealEntry"]), insertInto: container.viewContext)
        row.setValue("Lemon orzo", forKey: "title")
        let home = NSManagedObject(entity: try #require(old.entitiesByName["SharedMealPlanner"]), insertInto: container.viewContext)
        home.setValue("Home", forKey: "name")
        try container.viewContext.save()
        try container.persistentStoreCoordinator.remove(container.persistentStoreCoordinator.persistentStores[0])
    }()

    let context = try open(MealModel.make()).viewContext
    let entry = try #require(context.fetch(SharedMealEntry.fetchRequest()).first)
    #expect(entry.title == "Lemon orzo")
    #expect(entry.prep.isEmpty && entry.time == nil && entry.slotKey.isEmpty)
    #expect(try context.fetch(SharedMealPlanner.fetchRequest()).first?.times == MealTimes())
}
