import CloudKit
import CoreData
import Foundation
import Testing
@testable import Core

// The badge cache's rules. The lookup itself needs CloudKit and isn't run here.

private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

@Test func aBadgeIsLookedUpWhenItNeverWasAndAgainOnceStale() {
    #expect(SharingStatusCache.needsLookup(checkedAt: nil, isInFlight: false, asOf: t0))
    #expect(!SharingStatusCache.needsLookup(checkedAt: t0, isInFlight: false, asOf: t0 + 5), "Fresh: shown as is")
    #expect(SharingStatusCache.needsLookup(checkedAt: t0, isInFlight: false, asOf: t0 + SharingStatusCache.maxAge))
}

@Test func aLookupAlreadyRunningIsNeverStartedTwice() {
    // A view body asks on every redraw; without this each redraw while the
    // lookup ran would queue another behind it.
    #expect(!SharingStatusCache.needsLookup(checkedAt: nil, isInFlight: true, asOf: t0))
    #expect(!SharingStatusCache.needsLookup(checkedAt: t0, isInFlight: true, asOf: t0 + 3_600))
}

@Test func noShareReadsAsNotShared() {
    #expect(SharingStatusResolver.status(of: nil) == .notShared)
}

/// Meals deletes a plan nobody shares once it's been moved, so "iCloud didn't
/// say" must never read as "not shared".
@MainActor
@Test func aFailedLookupIsNotAnAnswer() throws {
    let entity = NSEntityDescription()
    entity.name = "CacheItem"
    entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
    let model = NSManagedObjectModel()
    model.entities = [entity]
    let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
    try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil)
    let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
    context.persistentStoreCoordinator = coordinator
    let item = NSManagedObject(entity: entity, insertInto: context)
    try context.obtainPermanentIDs(for: [item])

    let cache = SharingStatusCache()
    cache.recordFailure(for: item.objectID)
    #expect(!cache.isKnown(item.objectID))
    cache.record(.owned(participantCount: 2), for: item.objectID)
    cache.recordFailure(for: item.objectID)
    #expect(cache.isKnown(item.objectID), "What was known before stays")
    cache.record(.notShared, for: item.objectID)
    #expect(cache.isKnown(item.objectID))
}
