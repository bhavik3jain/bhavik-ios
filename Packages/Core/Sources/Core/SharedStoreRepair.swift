import CloudKit
import CoreData
import Foundation

/// Whether an error means a tracker's shared store can never sync again as it
/// stands, and has to be rebuilt (`SharedStoreRepairs`).
///
/// A partner's Trips link failed (October 2026) with "Request was aborted
/// because the mirroring delegate never successfully initialized", and under
/// it a CKError 2 › 12 for a share zone owned by `__defaultOwner__`: "Only
/// shared zones can be accessed in the shared DB". The shared store had
/// written down a share zone belonging to this person, which is only ever in
/// their *private* database. Setting up mirroring asks the shared one for it,
/// is refused, and gives up — at every launch, so nothing anyone shared with
/// them could arrive in that tracker again. Opening your own invitation link
/// writes such a zone, and so may `share()` on an object in the shared store;
/// `OwnShareCheck` and `SharePreparationPlan` now stop both.
public enum StuckSharedStore {
    /// CloudKit's own sentence for it, and the only thing that counts: the
    /// codes around it (partial failure, invalid arguments) also come with
    /// failures a rebuild would do nothing for.
    static let serverMessage = "Only shared zones can be accessed in the shared DB"

    public static func isCause(of error: any Error) -> Bool {
        says(error as NSError, depth: 0)
    }

    /// Core Data hands the cause over in several shapes: a CKError with the
    /// real one among its partial errors, a wrapper with it underneath, or
    /// only quoted in a sentence.
    private static func says(_ error: NSError, depth: Int) -> Bool {
        guard depth < 8 else { return false }
        if error.localizedDescription.contains(serverMessage) || error.description.contains(serverMessage) { return true }
        if error.userInfo.values.contains(where: { ($0 as? String)?.contains(serverMessage) ?? false }) { return true }
        var inner = error.underlyingErrors
        if let partial = error.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: any Error] {
            inner += Array(partial.values)
        }
        return inner.contains { says($0 as NSError, depth: depth + 1) }
    }
}

/// When a tracker's shared store may be rebuilt: what's remembered between
/// launches, as a value.
///
/// Bounded, because a rebuild downloads everything shared again: a store
/// that's stuck again before a single import got through isn't rebuilt a
/// second time, and one that keeps getting stuck is rebuilt at most
/// `maximumRepairs` times in `window`.
public struct SharedStoreRepairLedger: Codable, Sendable, Equatable {
    public enum Verdict: Sendable, Equatable {
        /// Rebuilt the next time the app starts.
        case repairsAtNextLaunch
        /// Rebuilding it hasn't helped; say so and leave it alone.
        case gaveUp
    }

    static let maximumRepairs = 2
    static let window: TimeInterval = 7 * 24 * 60 * 60

    public private(set) var isDue = false
    private(set) var repairs: [Date] = []
    /// Whether an import has finished in the store since its last rebuild.
    private(set) var hasImportedSinceRepair = true
    /// Whether the person has been told it couldn't be fixed, which is worth
    /// saying once, not at every launch.
    private(set) var hasSaidGaveUp = false

    public init() {}

    public mutating func foundStuck(asOf now: Date = .now) -> Verdict {
        if isDue { return .repairsAtNextLaunch }
        let recent = repairs.filter { now.timeIntervalSince($0) < Self.window }
        guard recent.isEmpty || (hasImportedSinceRepair && recent.count < Self.maximumRepairs) else { return .gaveUp }
        isDue = true
        return .repairsAtNextLaunch
    }

    public mutating func repaired(at now: Date = .now) {
        isDue = false
        repairs = repairs.filter { now.timeIntervalSince($0) < Self.window } + [now]
        hasImportedSinceRepair = false
        hasSaidGaveUp = false
    }

    public mutating func importFinished() {
        hasImportedSinceRepair = true
    }

    /// True the first time only.
    mutating func shouldSayGaveUp() -> Bool {
        defer { hasSaidGaveUp = true }
        return !hasSaidGaveUp
    }
}

/// A shared store's files on disk, and moving them out of the way.
enum SharedStoreFiles {
    /// Everything Core Data keeps for the store at `url`, the database itself
    /// last. Read off a real store: the write-ahead log and its index beside
    /// it, large binary values in the hidden `.<name>_SUPPORT`, and the
    /// mirroring delegate's downloads in `<name>_ckAssets`. Spelled out in
    /// full, never matched by prefix: the private store is next to it, and
    /// its name is the start of this one's.
    static func names(for url: URL) -> [String] {
        let file = url.lastPathComponent
        let stem = url.deletingPathExtension().lastPathComponent
        return ["\(file)-wal", "\(file)-shm", ".\(stem)_SUPPORT", "\(stem)_ckAssets", file]
    }

    static func backup(for url: URL) -> URL {
        url.deletingLastPathComponent()
            .appendingPathComponent(url.deletingPathExtension().lastPathComponent + "-backup", isDirectory: true)
    }

    private static func partial(for url: URL) -> URL {
        backup(for: url).appendingPathExtension("partial")
    }

    /// Moves the store into its backup folder, replacing the backup before
    /// it. Moved rather than deleted: an edit to something shared that never
    /// uploaded is only in there.
    ///
    /// All or nothing, since a database beside another one's write-ahead log
    /// can be read as corrupt: a move that fails puts back what had already
    /// moved and throws, and one cut off partway (the app killed) is carried
    /// on by the next call. The database goes last, so a partial folder that
    /// has it is complete.
    static func moveAside(storeAt url: URL, moving move: (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }) throws {
        let files = FileManager.default
        let folder = url.deletingLastPathComponent()
        let partial = partial(for: url)
        if files.fileExists(atPath: partial.appendingPathComponent(url.lastPathComponent).path) {
            // An earlier repair's, whose last rename didn't happen.
            try finish(url)
        }
        let names = names(for: url)
        guard names.contains(where: { files.fileExists(atPath: folder.appendingPathComponent($0).path) })
                || files.fileExists(atPath: partial.path) else { return }

        try files.createDirectory(at: partial, withIntermediateDirectories: true)
        do {
            for name in names {
                let source = folder.appendingPathComponent(name)
                guard files.fileExists(atPath: source.path) else { continue }
                let destination = partial.appendingPathComponent(name)
                if files.fileExists(atPath: destination.path) { try files.removeItem(at: destination) }
                try move(source, destination)
            }
        } catch {
            for name in names {
                let original = folder.appendingPathComponent(name)
                let moved = partial.appendingPathComponent(name)
                if files.fileExists(atPath: moved.path), !files.fileExists(atPath: original.path) {
                    try? files.moveItem(at: moved, to: original)
                }
            }
            if (try? files.contentsOfDirectory(atPath: partial.path))?.isEmpty ?? false {
                try? files.removeItem(at: partial)
            }
            throw error
        }
        // The store is out of the way from here on, whatever becomes of the
        // folder's name.
        try? finish(url)
    }

    private static func finish(_ url: URL) throws {
        let files = FileManager.default
        let backup = backup(for: url)
        if files.fileExists(atPath: backup.path) { try files.removeItem(at: backup) }
        try files.moveItem(at: partial(for: url), to: backup)
    }
}

/// Rebuilds a tracker's shared store that can't sync any more
/// (`StuckSharedStore`): flagged when it's found, done by
/// `CloudSharedStore.makeContainer` at the next launch, before the store is
/// opened — taking a store away from a running app kills every managed
/// object a view is holding.
///
/// Only ever the shared store. Everything in it is a copy of what other
/// people shared, which iCloud sends again; the private store is this
/// person's own data and is never touched.
///
/// A new store file has a new identifier, which is what the rest of Core
/// keeps its per-store notes under, so each treats it as a fresh install's:
/// `SharedChangeNotifier` has no history token for it and announces nothing
/// until its first import is over, `SharedChangeServerAlerts` deletes no
/// alert until then either, and `SharingStatusCache` has no last answer, so
/// editing what's shared waits for the first lookup. The legacy importers and
/// their gate only look at the private store.
@MainActor
public enum SharedStoreRepairs {
    private static func key(_ name: String) -> String { "sharedStoreRepair.\(name)" }

    /// Containers whose shared store was rebuilt as this launch opened them.
    private(set) static var repairedThisLaunch: Set<String> = []

    static func ledger(for name: String, in defaults: UserDefaults = .standard) -> SharedStoreRepairLedger {
        defaults.data(forKey: key(name)).flatMap { try? JSONDecoder().decode(SharedStoreRepairLedger.self, from: $0) }
            ?? SharedStoreRepairLedger()
    }

    /// Changes `name`'s ledger, saving it only if that changed anything.
    @discardableResult
    static func update<T>(_ name: String, in defaults: UserDefaults = .standard, _ change: (inout SharedStoreRepairLedger) -> T) -> T {
        let before = ledger(for: name, in: defaults)
        var after = before
        let result = change(&after)
        if after != before, let data = try? JSONEncoder().encode(after) {
            defaults.set(data, forKey: key(name))
        }
        return result
    }

    /// Called before the store at `url` is opened. The flag is cleared only
    /// once the files have moved; if they can't be, the store opens as it was
    /// and the next launch tries again.
    static func repairIfDue(_ name: String, storeAt url: URL, in defaults: UserDefaults = .standard, asOf now: Date = .now) {
        guard ledger(for: name, in: defaults).isDue else { return }
        do {
            try SharedStoreFiles.moveAside(storeAt: url)
            update(name, in: defaults) { $0.repaired(at: now) }
            repairedThisLaunch.insert(name)
            ShareLog.logger.notice("\(name, privacy: .public) shared store moved aside; iCloud will download it again")
        } catch {
            ShareLog.logger.error("\(name, privacy: .public) shared store couldn't be moved aside: \(ShareError(error).codeLabel, privacy: .public)")
        }
    }
}
