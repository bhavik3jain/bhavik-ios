import CoreData
import Foundation
import Testing
@testable import FinanceTracker

/// A store written by the version before points, opened by this one. Core Data
/// works the change out by itself as long as everything new has a default; when
/// it can't, the app crashes at launch for everyone who already has it.
@Test @MainActor func aStoreFromBeforePointsStillOpens() throws {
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

    let old = FinanceModel.make()
    let points = ["SharedFinancePointsAccount", "SharedFinancePointsBalance"]
    for entity in old.entities {
        entity.properties.removeAll { property in
            (property as? NSRelationshipDescription)?.destinationEntity?.name.map(points.contains) ?? false
        }
    }
    old.entities.removeAll { points.contains($0.name ?? "") }
    try {
        let container = try open(old)
        let row = NSManagedObject(entity: try #require(old.entitiesByName["SharedFinanceHousehold"]), insertInto: container.viewContext)
        row.setValue("Home", forKey: "name")
        try container.viewContext.save()
        try container.persistentStoreCoordinator.remove(container.persistentStoreCoordinator.persistentStores[0])
    }()

    let context = try open(FinanceModel.make()).viewContext
    let household = try #require(context.fetch(SharedFinanceHousehold.fetchRequest()).first)
    #expect(household.name == "Home")
    #expect(household.sortedPointsAccounts.isEmpty)
    _ = SharedFinancePointsAccount(name: "Travel Card", kind: .creditCard, household: household)
    try context.save()
    #expect(household.sortedPointsAccounts.count == 1)
}
