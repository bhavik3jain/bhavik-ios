import CloudKit
import Foundation

// What opening someone's share link leads to, as plain values: whether it's
// this person's own, what went wrong, whether the thing shared has arrived,
// and what to say. `ShareAcceptRouter` carries it out.

/// Whether an invitation is to this person's own share.
///
/// iCloud hands the owner's own link to the app like anyone else's, and
/// accepting it into the shared store broke that store for good (see
/// `StuckSharedStore`) — after saying "Share Added".
public enum OwnShareCheck {
    /// - Parameters:
    ///   - role: the invitation's `participantRole`.
    ///   - currentUserRole: the role of the share's current user participant.
    ///   - zoneOwner: the share zone's owner, which reads
    ///     `__defaultOwner__` on the owner's devices and nowhere else: the
    ///     very thing that breaks the store when written into it.
    static func isOwn(
        role: CKShare.ParticipantRole,
        currentUserRole: CKShare.ParticipantRole?,
        zoneOwner: String
    ) -> Bool {
        role == .owner || currentUserRole == .owner || zoneOwner == CKCurrentUserDefaultName
    }

    static func isOwn(_ metadata: CKShare.Metadata) -> Bool {
        isOwn(
            role: metadata.participantRole,
            currentUserRole: metadata.share.currentUserParticipant?.role,
            zoneOwner: metadata.share.recordID.zoneID.ownerName
        )
    }
}

/// Why an invitation couldn't be accepted: enough to say it plainly, with
/// iCloud's own words kept for the log. The alert used to be those words — a
/// screenful of CKError with zone IDs in it.
public struct ShareAcceptFailure: Error, Sendable, Equatable {
    public enum Reason: Sendable, Equatable {
        /// The shared store can't sync; see `StuckSharedStore`.
        case stuckStore
        case offline
        case noAccount
        /// The share has gone, or isn't for this Apple Account.
        case notAvailable
        case other
    }

    public var reason: Reason
    public var technical: String

    public init(reason: Reason, technical: String) {
        self.reason = reason
        self.technical = technical
    }

    public init(_ error: any Error) {
        technical = "\(ShareError(error).codeLabel): \((error as NSError).description)"
        if StuckSharedStore.isCause(of: error) {
            reason = .stuckStore
            return
        }
        let codes = Self.cloudKitCodes(in: error as NSError, depth: 0)
        if !codes.isDisjoint(with: [.networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy]) {
            reason = .offline
        } else if !codes.isDisjoint(with: [.notAuthenticated, .accountTemporarilyUnavailable, .managedAccountRestricted]) {
            reason = .noAccount
        } else if !codes.isDisjoint(with: [.unknownItem, .zoneNotFound, .userDeletedZone, .permissionFailure, .participantMayNeedVerification]) {
            reason = .notAvailable
        } else {
            reason = .other
        }
    }

    /// Worth another try later by itself.
    var isTemporary: Bool { reason == .offline || reason == .noAccount }

    private static func cloudKitCodes(in error: NSError, depth: Int) -> Set<CKError.Code> {
        guard depth < 8 else { return [] }
        var codes: Set<CKError.Code> = []
        if error.domain == CKError.errorDomain, let code = CKError.Code(rawValue: error.code) { codes.insert(code) }
        var inner = error.underlyingErrors
        if let partial = error.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: any Error] { inner += Array(partial.values) }
        for error in inner { codes.formUnion(cloudKitCodes(in: error as NSError, depth: depth + 1)) }
        return codes
    }
}

/// After an invitation is accepted: how long to wait for the thing shared,
/// and what to say meanwhile.
///
/// iCloud accepting an invitation says nothing about the data. "Share Added"
/// was shown at that point, and a partner whose meal plan never downloaded
/// was told it had been.
struct ShareArrivalPlan: Sendable, Equatable {
    enum Step: Sendable, Equatable {
        case wait
        /// Accepted, and taking longer than a moment.
        case sayDownloading
        case added
        /// Gave up waiting. `downloaded`: a download did finish since, so
        /// it's the sharer's device that hasn't uploaded it.
        case notArrived(downloaded: Bool)
    }

    /// Long enough for most shares to arrive, and then one alert says it all.
    static let quiet: TimeInterval = 8
    static let limit: TimeInterval = 120

    /// The longest one look for it is waited on, and the pause after each.
    static let lookLimit: TimeInterval = 10
    static let pause: TimeInterval = 2

    private var hasSaidDownloading = false

    /// How much of a round (a look and a pause) counts as waiting. All of
    /// it, slow looks included: with only the pauses counted, an import
    /// holding up each look put the first word off by most of a minute and
    /// the last by twelve. Never more than a round can take, or an app put
    /// away for an hour would have waited one.
    static func counted(_ round: Duration) -> TimeInterval {
        min(max(round / .seconds(1), 0), lookLimit + pause)
    }

    /// `waited` adds up each round's `counted`, not the clock.
    mutating func next(waited: TimeInterval, hasArrived: Bool, importFinished: Bool) -> Step {
        if hasArrived { return .added }
        if waited >= Self.limit { return .notArrived(downloaded: importFinished) }
        if waited >= Self.quiet, !hasSaidDownloading {
            hasSaidDownloading = true
            return .sayDownloading
        }
        return .wait
    }
}

/// Every message an invitation, or a shared store that stopped syncing, can
/// end in. `tracker` is the name on screen ("Trips").
enum ShareAcceptMessage: Sendable, Equatable {
    case ownShare(tracker: String)
    case madeByOlderVersion
    case noStore(tracker: String)
    /// For a tracker that isn't in the app any more.
    case retired(tracker: String, nowIn: String)
    case failed(ShareAcceptFailure.Reason, tracker: String)
    case downloading(tracker: String)
    case added(tracker: String)
    case notArrived(tracker: String, downloaded: Bool)
    /// The invitation is kept, and finished after the repair.
    case stuckWithInvitation(tracker: String)
    /// Found with no invitation under way.
    case stuck(trackers: [String])
    /// Rebuilding the store didn't help.
    case gaveUp(trackers: [String])

    var title: String {
        switch self {
        case .ownShare: "This Is Your Own Share"
        case .madeByOlderVersion, .noStore, .retired, .failed: "Couldn't Open This Share"
        case .downloading: "Invitation Accepted"
        case .added: "Share Added"
        case .notArrived: "Not Here Yet"
        case .stuckWithInvitation, .stuck: "Close and Reopen Multitrack"
        case .gaveUp: "Shared Storage Is Still Stuck"
        }
    }

    var message: String {
        switch self {
        case .ownShare(let tracker):
            "It's already in \(tracker). The link is for the person you're sharing with: send it to them rather than opening it yourself."
        case .madeByOlderVersion:
            "This share was made by an older version of the app. Ask the person who shared it to open Share on it once more, then tap the link again."
        case .noStore(let tracker):
            "Shared storage for \(tracker) isn't available. Close Multitrack completely, open it again, then tap the link once more."
        case .retired(let tracker, let nowIn):
            "\(tracker) is now part of \(nowIn), so this link doesn't open anything any more. Ask the person who sent it to share \(nowIn) with you instead."
        case .failed(.offline, _):
            "iCloud couldn't be reached. Check your connection, then tap the link again."
        case .failed(.noAccount, _):
            "iCloud isn't available on this device. Check that you're signed in to iCloud in Settings, then tap the link again."
        case .failed(.notAvailable, _):
            "It may have stopped being shared, or been sent to a different Apple Account. Ask the person who shared it to send a new link."
        case .failed(.stuckStore, let tracker), .stuckWithInvitation(let tracker):
            "Shared storage for \(tracker) got stuck. Close Multitrack completely and open it again, and the share will be added."
        case .failed(.other, _):
            "iCloud couldn't add it. Wait a minute, then tap the link again."
        case .downloading(let tracker):
            "iCloud is downloading it now. You'll see a message here once it's in \(tracker)."
        case .added(let tracker):
            "It's in \(tracker), marked Shared with me."
        case .notArrived(let tracker, downloaded: true):
            "You've joined the share, but there's nothing in it on iCloud yet. Ask the person who shared it to open Multitrack and keep it open until it uploads, then refresh \(tracker) here."
        case .notArrived(let tracker, downloaded: false):
            "You've joined the share, but iCloud hasn't finished downloading it. Keep Multitrack open a little longer, then refresh \(tracker). If it still isn't there, ask the person who shared it to open Multitrack and keep it open until it uploads."
        case .stuck(let trackers):
            "Shared storage for \(Self.list(trackers)) got stuck, so what others share with you there isn't updating. Close Multitrack completely and open it again to fix it. Recent changes you made to shared things there may need making again."
        case .gaveUp(let trackers):
            "Shared storage for \(Self.list(trackers)) was rebuilt and got stuck again, so Multitrack has stopped trying for now. Your own data isn't affected. Notification Status in Settings has a report to send to whoever helps you with the app."
        }
    }

    private static func list(_ names: [String]) -> String {
        names.sorted().formatted(.list(type: .and))
    }
}

/// An invitation that couldn't be accepted because the shared store was
/// stuck, kept to be accepted once it's been rebuilt.
struct PendingShareInvitation: Codable, Sendable, Equatable {
    var url: URL
    /// The container whose store has to be rebuilt first.
    var containerName: String
    var savedAt: Date
    var attempts = 0
}

/// The invitations waiting on a repair. On this device only, in UserDefaults:
/// a share link lets whoever holds it ask to join.
struct PendingShareInvitations: Codable, Sendable, Equatable {
    static let defaultsKey = "pendingShareInvitations"
    /// Past this the person has moved on, and a share turning up by itself
    /// would only be a puzzle.
    static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    static let maximumAttempts = 3

    private(set) var items: [PendingShareInvitation] = []

    mutating func add(_ url: URL, containerName: String, at now: Date = .now) {
        // Kept, or a link stuck at every try would never run out of them.
        let attempts = items.first { $0.url == url }?.attempts ?? 0
        remove(url)
        items.append(PendingShareInvitation(url: url, containerName: containerName, savedAt: now, attempts: attempts))
    }

    mutating func remove(_ url: URL) {
        items.removeAll { $0.url == url }
    }

    func contains(_ url: URL) -> Bool {
        items.contains { $0.url == url }
    }

    /// Drops what has expired or run out of tries, and counts a try for each
    /// one `isReady` lets through, returning those.
    mutating func takeReady(asOf now: Date = .now, isReady: (String) -> Bool) -> [PendingShareInvitation] {
        items.removeAll { now.timeIntervalSince($0.savedAt) >= Self.lifetime || $0.attempts >= Self.maximumAttempts }
        for index in items.indices where isReady(items[index].containerName) {
            items[index].attempts += 1
        }
        return items.filter { isReady($0.containerName) }
    }

    /// Undoes the try counted for `url`, when iCloud couldn't be reached and
    /// so nothing was tried. Three launches without a connection used up every
    /// try, and a share the person had been told would be added was dropped
    /// without a word. `lifetime` still ends it.
    mutating func giveBackTry(for url: URL) {
        for index in items.indices where items[index].url == url {
            items[index].attempts = max(items[index].attempts - 1, 0)
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> PendingShareInvitations {
        defaults.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
    }

    /// Loads, changes and saves in one go.
    @discardableResult
    static func update<T>(in defaults: UserDefaults = .standard, _ change: (inout Self) -> T) -> T {
        var invitations = load(from: defaults)
        let result = change(&invitations)
        if invitations.items.isEmpty {
            defaults.removeObject(forKey: defaultsKey)
        } else if let data = try? JSONEncoder().encode(invitations) {
            defaults.set(data, forKey: defaultsKey)
        }
        return result
    }
}
