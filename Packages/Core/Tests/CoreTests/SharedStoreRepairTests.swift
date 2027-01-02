import CloudKit
import CoreData
import Foundation
import Testing
@testable import Core

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 24 * 60 * 60

private func scratchDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "SharedStoreRepairTests-\(UUID().uuidString)"))
}

// MARK: - StuckSharedStore

private func cloudKitError(_ code: CKError.Code, says message: String? = nil, partial: [AnyHashable: any Error] = [:]) -> NSError {
    var info: [String: Any] = [:]
    if let message { info["CKErrorServerDescription"] = message }
    if !partial.isEmpty { info[CKPartialErrorsByItemIDKey] = partial }
    return NSError(domain: CKError.errorDomain, code: code.rawValue, userInfo: info)
}

private let ownZone = CKRecordZone.ID(zoneName: "com.apple.coredata.cloudkit.share.00000000", ownerName: CKCurrentUserDefaultName)
private let refusal = cloudKitError(.invalidArguments, says: "Only shared zones can be accessed in the shared DB")

/// The partner's error, in each shape Core Data hands it over.
@Test func aRefusalForAnOwnZoneInTheSharedDatabaseMeansTheStoreIsStuck() {
    let partial = cloudKitError(.partialFailure, partial: [ownZone: refusal])
    #expect(StuckSharedStore.isCause(of: refusal))
    #expect(StuckSharedStore.isCause(of: partial))
    #expect(StuckSharedStore.isCause(of: NSError(domain: NSCocoaErrorDomain, code: 134_060, userInfo: [NSUnderlyingErrorKey: partial])))
    #expect(StuckSharedStore.isCause(of: NSError(domain: NSCocoaErrorDomain, code: 134_060, userInfo: [NSMultipleUnderlyingErrorsKey: [partial]])))
    let quoted = """
        Request 'ABC' was aborted because the mirroring delegate never successfully initialized due to error: \
        <CKError "Partial Failure" (2/1011); partial errors: { zone:__defaultOwner__ = <CKError "Invalid Arguments" (12/2006); \
        server message = "Only shared zones can be accessed in the shared DB"> }>
        """
    #expect(StuckSharedStore.isCause(of: NSError(domain: NSCocoaErrorDomain, code: 134_060, userInfo: [NSLocalizedFailureReasonErrorKey: quoted])))
    #expect(StuckSharedStore.isCause(of: NSError(domain: NSCocoaErrorDomain, code: 134_060, userInfo: [NSLocalizedDescriptionKey: quoted])))
}

/// A rebuild downloads everything again, so nothing else may ask for one —
/// the same codes with another reason included.
@Test func noOtherFailureMeansTheStoreIsStuck() {
    let others: [NSError] = [
        cloudKitError(.invalidArguments),
        cloudKitError(.invalidArguments, says: "cannot add collapseId to this subscription type"),
        cloudKitError(.partialFailure, partial: [ownZone: cloudKitError(.zoneNotFound), "b": cloudKitError(.invalidArguments)]),
        cloudKitError(.changeTokenExpired),
        cloudKitError(.networkUnavailable),
        cloudKitError(.notAuthenticated),
        cloudKitError(.quotaExceeded),
        cloudKitError(.permissionFailure, says: "shared zones"),
        NSError(domain: NSCocoaErrorDomain, code: 134_060, userInfo: [
            NSLocalizedFailureReasonErrorKey: "Request 'ABC' was aborted because the mirroring delegate never successfully initialized due to error: offline",
        ]),
        NSError(domain: NSCocoaErrorDomain, code: 134_419),
    ]
    for error in others {
        #expect(!StuckSharedStore.isCause(of: error), "\(error)")
    }
}

// MARK: - SharedStoreRepairLedger

@Test func aStuckStoreIsRepairedAtTheNextLaunchAndFlaggedOnce() {
    var ledger = SharedStoreRepairLedger()
    #expect(!ledger.isDue)
    #expect(ledger.foundStuck(asOf: start) == .repairsAtNextLaunch)
    #expect(ledger.isDue)
    #expect(ledger.foundStuck(asOf: start + 60) == .repairsAtNextLaunch)
    ledger.repaired(at: start + 120)
    #expect(!ledger.isDue)
}

@Test func aStoreStuckAgainStraightAfterARepairIsLeftAlone() {
    var ledger = SharedStoreRepairLedger()
    _ = ledger.foundStuck(asOf: start)
    ledger.repaired(at: start)
    #expect(ledger.foundStuck(asOf: start + 60) == .gaveUp)
    #expect(!ledger.isDue, "Or every launch would rebuild it again")
    let first = ledger.shouldSayGaveUp()
    let second = ledger.shouldSayGaveUp()
    #expect(first && !second, "Said once, not at every launch")
    // A week on it's worth one more try.
    #expect(ledger.foundStuck(asOf: start + 8 * day) == .repairsAtNextLaunch)
}

@Test func aStoreThatKeepsGettingStuckIsRepairedOnlySoOften() {
    var ledger = SharedStoreRepairLedger()
    for repair in 0..<SharedStoreRepairLedger.maximumRepairs {
        #expect(ledger.foundStuck(asOf: start + Double(repair) * day) == .repairsAtNextLaunch)
        ledger.repaired(at: start + Double(repair) * day)
        ledger.importFinished()
    }
    #expect(ledger.foundStuck(asOf: start + 3 * day) == .gaveUp)
}

// MARK: - SharedStoreFiles

/// A folder holding a private and a shared store's files, each file's text
/// its own name.
private func storeFolder() throws -> (folder: URL, shared: URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SharedStoreRepairTests-\(UUID().uuidString)", isDirectory: true)
    for stem in ["TripStore", "TripStore-shared"] {
        for directory in [".\(stem)_SUPPORT/_EXTERNAL_DATA", "\(stem)_ckAssets"] {
            let url = folder.appendingPathComponent(directory, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(stem.utf8).write(to: url.appendingPathComponent("blob"))
        }
        for file in ["\(stem).sqlite", "\(stem).sqlite-wal", "\(stem).sqlite-shm"] {
            try Data(file.utf8).write(to: folder.appendingPathComponent(file))
        }
    }
    return (folder, folder.appendingPathComponent("TripStore-shared.sqlite"))
}

private func contents(_ folder: URL) throws -> Set<String> {
    Set(try FileManager.default.subpathsOfDirectory(atPath: folder.path))
}

@Test func onlyTheSharedStoresFilesAreMovedAside() throws {
    let (folder, shared) = try storeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    try SharedStoreFiles.moveAside(storeAt: shared)
    let left = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
    #expect(left == [
        "TripStore.sqlite", "TripStore.sqlite-wal", "TripStore.sqlite-shm", ".TripStore_SUPPORT", "TripStore_ckAssets",
        "TripStore-shared-backup",
    ])
    let backup = Set(try FileManager.default.contentsOfDirectory(atPath: SharedStoreFiles.backup(for: shared).path))
    #expect(backup == Set(SharedStoreFiles.names(for: shared)))
}

@Test func aSecondRepairReplacesTheBackup() throws {
    let (folder, shared) = try storeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    try SharedStoreFiles.moveAside(storeAt: shared)
    try Data("newer".utf8).write(to: shared)
    try SharedStoreFiles.moveAside(storeAt: shared)
    let backup = SharedStoreFiles.backup(for: shared)
    #expect(try FileManager.default.contentsOfDirectory(atPath: backup.path) == ["TripStore-shared.sqlite"])
    #expect(try String(contentsOf: backup.appendingPathComponent("TripStore-shared.sqlite"), encoding: .utf8) == "newer")
}

/// A database left beside another one's write-ahead log can be read as
/// corrupt, so a move that fails partway must leave no trace.
@Test(arguments: 0..<5)
func aMoveThatFailsPutsEverythingBack(failingAt step: Int) throws {
    let (folder, shared) = try storeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let before = try contents(folder)
    var moves = 0
    #expect(throws: CocoaError.self) {
        try SharedStoreFiles.moveAside(storeAt: shared) { source, destination in
            if moves == step { throw CocoaError(.fileWriteNoPermission) }
            moves += 1
            try FileManager.default.moveItem(at: source, to: destination)
        }
    }
    #expect(try contents(folder) == before)
}

@Test func aMoveCutOffPartwayIsFinishedByTheNext() throws {
    let (folder, shared) = try storeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    // As the app being killed after the first move would leave it.
    let partial = SharedStoreFiles.backup(for: shared).appendingPathExtension("partial")
    try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: true)
    let log = "TripStore-shared.sqlite-wal"
    try FileManager.default.moveItem(at: folder.appendingPathComponent(log), to: partial.appendingPathComponent(log))
    try SharedStoreFiles.moveAside(storeAt: shared)
    let backup = Set(try FileManager.default.contentsOfDirectory(atPath: SharedStoreFiles.backup(for: shared).path))
    #expect(backup == Set(SharedStoreFiles.names(for: shared)))
    #expect(!FileManager.default.fileExists(atPath: partial.path))
}

/// The names come from what Core Data really writes, external binary data
/// included, and the store that replaces a moved one starts empty under a new
/// identifier while the private one keeps its rows and its history token.
@MainActor
@Test func aRealStoreIsRebuiltEmptyBesideAnUntouchedPrivateOne() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SharedStoreRepairTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    let blob = NSAttributeDescription()
    blob.name = "blob"
    blob.attributeType = .binaryDataAttributeType
    blob.isOptional = true
    blob.allowsExternalBinaryDataStorage = true
    let entity = NSEntityDescription()
    entity.name = "RepairItem"
    entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
    entity.properties = [blob]
    let model = NSManagedObjectModel()
    model.entities = [entity]

    let urls = ["TripStore.sqlite", "TripStore-shared.sqlite"].map { folder.appendingPathComponent($0) }
    /// A plain container: no CloudKit anywhere near a test.
    func open() throws -> NSPersistentContainer {
        let container = NSPersistentContainer(name: "TripStore", managedObjectModel: model)
        container.persistentStoreDescriptions = urls.map {
            let description = NSPersistentStoreDescription(url: $0)
            description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
            return description
        }
        var failure: (any Error)?
        container.loadPersistentStores { _, error in failure = failure ?? error }
        if let failure { throw failure }
        return container
    }
    func count(in store: NSPersistentStore, of container: NSPersistentContainer) throws -> Int {
        let request = NSFetchRequest<NSManagedObject>(entityName: "RepairItem")
        request.affectedStores = [store]
        return try container.viewContext.count(for: request)
    }

    let first = try open()
    let coordinator = first.persistentStoreCoordinator
    for store in coordinator.persistentStores {
        let item = NSEntityDescription.insertNewObject(forEntityName: "RepairItem", into: first.viewContext)
        item.setValue(Data(count: 2_000_000), forKey: "blob")
        first.viewContext.assign(item, to: store)
    }
    try first.viewContext.save()
    let oldShared = try #require(coordinator.persistentStore(for: urls[1]))
    let oldIdentifier = oldShared.identifier
    let privateStore = try #require(coordinator.persistentStore(for: urls[0]))
    let token = try #require(coordinator.currentPersistentHistoryToken(fromStores: [privateStore]))
    first.viewContext.reset()
    for store in coordinator.persistentStores { try coordinator.remove(store) }

    let defaults = try scratchDefaults()
    SharedStoreRepairs.repairIfDue("RepairTest", storeAt: urls[1], in: defaults)
    #expect(FileManager.default.fileExists(atPath: urls[1].path), "Never without the flag")

    SharedStoreRepairs.update("RepairTest", in: defaults) { _ = $0.foundStuck() }
    SharedStoreRepairs.repairIfDue("RepairTest", storeAt: urls[1], in: defaults)
    #expect(!SharedStoreRepairs.ledger(for: "RepairTest", in: defaults).isDue)
    #expect(SharedStoreRepairs.repairedThisLaunch.contains("RepairTest"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("-shared") } == ["TripStore-shared-backup"])

    let second = try open()
    let newPrivate = try #require(second.persistentStoreCoordinator.persistentStore(for: urls[0]))
    let newShared = try #require(second.persistentStoreCoordinator.persistentStore(for: urls[1]))
    #expect(try count(in: newPrivate, of: second) == 1)
    #expect(try count(in: newShared, of: second) == 0)
    #expect(newShared.identifier != oldIdentifier)
    // What SharedChangeNotifier reads with at the next launch.
    let history = NSPersistentHistoryChangeRequest.fetchHistory(after: token)
    history.affectedStores = [newPrivate]
    let result = try second.viewContext.execute(history) as? NSPersistentHistoryResult
    #expect((result?.result as? [NSPersistentHistoryTransaction])?.isEmpty == true)
}

/// The flag outlives a move that failed, so the next launch tries again.
@MainActor
@Test func aRepairThatCantMoveTheStoreStaysDue() throws {
    let (folder, shared) = try storeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let defaults = try scratchDefaults()
    SharedStoreRepairs.update("RepairFails", in: defaults) { _ = $0.foundStuck() }
    // A file where the backup folder has to go.
    try Data().write(to: SharedStoreFiles.backup(for: shared).appendingPathExtension("partial"))
    SharedStoreRepairs.repairIfDue("RepairFails", storeAt: shared, in: defaults)
    #expect(SharedStoreRepairs.ledger(for: "RepairFails", in: defaults).isDue)
    #expect(!SharedStoreRepairs.repairedThisLaunch.contains("RepairFails"))
    #expect(FileManager.default.fileExists(atPath: shared.path))
}

// MARK: - What the ledger and the Status page know

@Test func onlyASuccessfulImportAfterTheInvitationCounts() {
    var ledger = CloudSyncLedger()
    ledger.record(CloudSyncEvent(storeIdentifier: "shared", kind: .import, startDate: start, endDate: start + 1, succeeded: true))
    #expect(!ledger.importSucceeded(after: start + 5, in: "shared"))
    ledger.record(CloudSyncEvent(storeIdentifier: "shared", kind: .import, startDate: start + 6, endDate: start + 7, succeeded: false))
    ledger.record(CloudSyncEvent(storeIdentifier: "private", kind: .import, startDate: start + 6, endDate: start + 7, succeeded: true))
    #expect(!ledger.importSucceeded(after: start + 5, in: "shared"))
    ledger.record(CloudSyncEvent(storeIdentifier: "shared", kind: .import, startDate: start + 8, endDate: start + 9, succeeded: true))
    #expect(ledger.importSucceeded(after: start + 5, in: "shared"))
}

@Test func theStatusPageNamesStuckStorageFirst() {
    let facts = SharedChangeHealthFacts(
        permission: .denied,
        participatingModuleIDs: ["trips"],
        stuckModuleIDs: ["trips"],
        unrepairedModuleIDs: ["meals"]
    )
    let problems = SharedChangeHealth.problems(facts) { $0.capitalized }
    #expect(problems.map(\.id) == ["stuck.trips", "unrepaired.meals", "denied"])
    #expect(problems.first?.title == "Shared storage for Trips got stuck")
}
