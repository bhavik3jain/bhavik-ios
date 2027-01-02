import CloudKit
import CoreData

/// Modules register their own `NSPersistentCloudKitContainer` here at launch,
/// keyed by the CloudKit record type of their share root (e.g. "CD_SharedTrip"
/// — Core Data names every record type "CD_" + entity name), so the app
/// shell's share-accept delegate can hand an incoming invitation to the right
/// module's container without importing any module's models.
@MainActor
public final class ShareAcceptRouter: ObservableObject {
    public static let shared = ShareAcceptRouter()
    private init() {}

    /// What the app shows after a tapped invitation, good or bad. Accepting
    /// used to fail without a word: the app opened and nothing happened.
    public struct Outcome: Identifiable, Equatable {
        public let id = UUID()
        public let title: String
        public let message: String
    }

    /// Shown one at a time: one set while another is still up waits for that
    /// to be closed, since an alert on screen doesn't take new words.
    @Published public var outcome: Outcome? {
        didSet {
            guard outcome == nil, !waitingOutcomes.isEmpty else { return }
            Task {
                // Until the alert being closed has gone.
                try? await Task.sleep(for: .milliseconds(700))
                guard outcome == nil, !waitingOutcomes.isEmpty else { return }
                outcome = waitingOutcomes.removeFirst()
            }
        }
    }
    private var waitingOutcomes: [Outcome] = []

    /// Trackers whose shared store was found unable to sync this launch, and
    /// what happens next, by module ID — for the Notification Status page.
    @Published public private(set) var stuckStores: [String: SharedStoreRepairLedger.Verdict] = [:]

    private struct Tracker {
        let moduleID: String
        let name: String
        let container: NSPersistentCloudKitContainer
    }

    /// An invitation from the moment it's handed to Core Data until what was
    /// shared has arrived, or the wait for it is over.
    private struct Invitation {
        let id = UUID()
        let url: URL?
        let shareType: String
        let zoneName: String
        let tracker: Tracker
        let acceptedAt = Date.now
    }

    private var trackersByShareType: [String: Tracker] = [:]
    private var retiredShareTypes: [String: ShareAcceptMessage] = [:]
    private var underWay: [Invitation] = []
    private var monitor: CloudSyncMonitor?
    /// Trackers to name in this launch's one notice about stuck storage.
    private var trackersToMention: Set<String> = []
    private var hasMentionedStuckStores = false

    /// `moduleID` and `moduleName` say which tracker it is, in the messages
    /// here and in the Notification Status page's activity.
    public func register(
        recordTypePrefix: String,
        container: NSPersistentCloudKitContainer,
        moduleID: String,
        moduleName: String
    ) {
        trackersByShareType[recordTypePrefix] = Tracker(moduleID: moduleID, name: moduleName, container: container)
    }

    /// A share root no tracker has any more. Without this its links came up as
    /// made by an older version, with advice that would never have helped.
    public func retire(shareType: String, moduleName: String, nowIn successor: String) {
        retiredShareTypes[shareType] = .retired(tracker: moduleName, nowIn: successor)
    }

    /// What to say of a share of `type` that no tracker here takes.
    func messageForUnclaimed(_ type: String?) -> ShareAcceptMessage {
        type.flatMap { retiredShareTypes[$0] } ?? .madeByOlderVersion
    }

    /// Called once every tracker is registered: listens for shared stores
    /// that can't sync, and accepts the invitations that were waiting for one
    /// to be rebuilt.
    public func start(monitor: CloudSyncMonitor) {
        self.monitor = monitor
        monitor.onSharedStoreEvent = { [weak self] container, event in
            self?.sharedStoreEvent(event, in: container)
        }
        for tracker in trackers where SharedStoreRepairs.repairedThisLaunch.contains(tracker.container.name) {
            record(.sharedStorage, "rebuilt; iCloud is downloading it again", for: tracker)
        }
        let ready = PendingShareInvitations.update { invitations in
            invitations.takeReady { name in
                trackers.contains { $0.container.name == name } && !SharedStoreRepairs.ledger(for: name).isDue
            }
        }
        for invitation in ready {
            Task { await resume(invitation) }
        }
    }

    /// One per container: Trips has two kinds of share.
    private var trackers: [Tracker] {
        var seen: Set<String> = []
        return trackersByShareType.values.filter { seen.insert($0.container.name).inserted }
    }

    /// The value a share of `object` is stamped with, which `accept` routes
    /// on: its record type, the same key its module registered under.
    public nonisolated static func shareType(for object: NSManagedObject) -> String? {
        object.entity.name.map { "CD_\($0)" }
    }

    /// Stamps `share` with the module it belongs to. Returns whether anything
    /// changed, so an existing share is only re-saved when it needs it.
    ///
    /// `NSPersistentCloudKitContainer` shares a whole record zone, and a zone
    /// share has no root record — `metadata.rootRecord` stays nil even when
    /// fetched with `shouldFetchRootRecord`. Routing by root record type
    /// therefore dropped every invitation. `shareType` is a system field of
    /// every CKShare, so writing it needs no schema change.
    @discardableResult
    public nonisolated static func stamp(_ share: CKShare, for object: NSManagedObject) -> Bool {
        guard let type = shareType(for: object),
              share[CKShare.SystemFieldKey.shareType] as? String != type else { return false }
        share[CKShare.SystemFieldKey.shareType] = type as CKRecordValue
        return true
    }

    /// Called from the app shell for every accepted invitation, on both
    /// platforms and on both iOS paths (app already running, or launched by
    /// the tap).
    public func accept(_ metadata: CKShare.Metadata) {
        // Tapped again while it was waiting for a repair: this try replaces
        // that one.
        if let url = metadata.share.url {
            PendingShareInvitations.update { $0.remove(url) }
        }
        handOver(metadata)
    }

    private func handOver(_ metadata: CKShare.Metadata) {
        let shareType = metadata.share[CKShare.SystemFieldKey.shareType] as? String
        guard let type = shareType, let tracker = trackersByShareType[type] else {
            show(messageForUnclaimed(shareType))
            return
        }
        let url = metadata.share.url
        // Before anything else touches the store: see OwnShareCheck.
        if OwnShareCheck.isOwn(metadata) {
            ShareLog.logger.notice("\(tracker.container.name, privacy: .public) invitation is to this account's own share; not accepted")
            if let url { PendingShareInvitations.update { $0.remove(url) } }
            show(.ownShare(tracker: tracker.name))
            return
        }
        let container = tracker.container
        guard let sharedStore = container.sharedPersistentStore else {
            show(.noStore(tracker: tracker.name))
            return
        }
        // Already known to be stuck: accepting would only fail the same way.
        if stuckStores[tracker.moduleID] != nil {
            storeIsStuck(tracker, invitationURL: url)
            return
        }
        let invitation = Invitation(url: url, shareType: type, zoneName: metadata.share.recordID.zoneID.zoneName, tracker: tracker)
        underWay.append(invitation)
        ShareLog.logger.notice("\(container.name, privacy: .public) accepting an invitation, zone \(invitation.zoneName, privacy: .public)")
        // From a background queue: this runs as the app launches from a
        // tapped invitation, and the call waits synchronously on the same
        // executor as `persistUpdatedShare` — see CloudShareCalls.swift.
        container.acceptShareInvitationsInBackground(from: metadata, into: sharedStore) { error in
            let failure = error.map(ShareAcceptFailure.init)
            Task { @MainActor in await self.accepted(invitation.id, failure: failure) }
        }
    }

    private func accepted(_ id: UUID, failure: ShareAcceptFailure?) async {
        // Gone when the store was found stuck in the meantime, which has been
        // said already.
        guard let invitation = underWay.first(where: { $0.id == id }) else { return }
        let tracker = invitation.tracker
        if let failure {
            underWay.removeAll { $0.id == id }
            ShareLog.logger.error("\(tracker.container.name, privacy: .public) invitation failed: \(failure.technical, privacy: .public)")
            if failure.reason == .stuckStore {
                storeIsStuck(tracker, invitationURL: invitation.url, technical: failure.technical)
                return
            }
            record(.invitation, "not accepted, \(failure.technical)", for: tracker)
            if let url = invitation.url, !failure.isTemporary {
                PendingShareInvitations.update { $0.remove(url) }
            }
            show(.failed(failure.reason, tracker: tracker.name))
            return
        }
        ShareLog.logger.notice("\(tracker.container.name, privacy: .public) invitation accepted after \(Int(Date.now.timeIntervalSince(invitation.acceptedAt)), privacy: .public) s")
        // The moment notifications about the other person's changes start to
        // matter — see SharedChangeNotifications. On its own, so the system's
        // question, left unanswered, doesn't hold up word of the share.
        Task {
            await SharedChangeNotifications.requestAuthorizationIfUndetermined()
            SharedChangeServerAlerts.shared.sync(force: true)
        }
        await waitForArrival(of: invitation)
    }

    /// Says "Share Added" only once it's here; see `ShareArrivalPlan`.
    private func waitForArrival(of invitation: Invitation) async {
        let tracker = invitation.tracker
        var plan = ShareArrivalPlan()
        var waited: TimeInterval = 0
        while true {
            let began = ContinuousClock.now
            let arrived = await hasArrived(invitation)
            // The store may have been found stuck while this waited.
            guard underWay.contains(where: { $0.id == invitation.id }) else { return }
            let step = plan.next(waited: waited, hasArrived: arrived, importFinished: importFinished(since: invitation))
            switch step {
            case .wait:
                break
            case .sayDownloading:
                show(.downloading(tracker: tracker.name))
                // Asks iCloud again, in case its own download isn't coming.
                if let monitor, !importFinished(since: invitation) {
                    Task { await monitor.refresh(storesOf: tracker.container.persistentStoreCoordinator) }
                }
            case .added, .notArrived:
                underWay.removeAll { $0.id == invitation.id }
                // It's been accepted either way; only the data is missing,
                // and that comes with any later download.
                if let url = invitation.url { PendingShareInvitations.update { $0.remove(url) } }
                if case .notArrived(let downloaded) = step {
                    record(.invitation, "accepted, but nothing arrived in \(Int(waited)) s (\(downloaded ? "a download finished" : "no download finished"))", for: tracker)
                    show(.notArrived(tracker: tracker.name, downloaded: downloaded))
                } else {
                    record(.invitation, "accepted, and arrived", for: tracker)
                    show(.added(tracker: tracker.name))
                    SharedChangeServerAlerts.shared.sync(force: true)
                }
                return
            }
            try? await Task.sleep(for: .seconds(ShareArrivalPlan.pause))
            waited += ShareArrivalPlan.counted(ContinuousClock.now - began)
        }
    }

    private func importFinished(since invitation: Invitation) -> Bool {
        guard let store = invitation.tracker.container.sharedPersistentStore?.identifier else { return false }
        return monitor?.ledger.importSucceeded(after: invitation.acceptedAt, in: store) ?? false
    }

    /// Whether the thing shared is in the shared store: an object of the kind
    /// this share is stamped with, in the share's own zone.
    private func hasArrived(_ invitation: Invitation) async -> Bool {
        let container = invitation.tracker.container
        // Bounded: it waits on the executor an import may be holding.
        return await Bounded.wait(.seconds(ShareArrivalPlan.lookLimit)) { done in
            container.findSharedRootInBackground(shareType: invitation.shareType, zoneName: invitation.zoneName, completion: done)
        } ?? false
    }

    // MARK: - Stuck stores

    private func sharedStoreEvent(_ event: CloudSyncEvent, in container: NSPersistentCloudKitContainer) {
        guard let tracker = trackers.first(where: { $0.container === container }) else { return }
        guard let technical = event.stuckStoreError else {
            if event.kind == .import, event.succeeded {
                SharedStoreRepairs.update(container.name) { $0.importFinished() }
            }
            return
        }
        // Every later event of a stuck store fails the same way.
        guard stuckStores[tracker.moduleID] == nil else { return }
        let invitations = underWay.filter { $0.tracker.container === container }
        if invitations.isEmpty {
            storeIsStuck(tracker, invitationURL: nil, technical: technical)
        }
        for invitation in invitations {
            underWay.removeAll { $0.id == invitation.id }
            storeIsStuck(tracker, invitationURL: invitation.url, technical: technical)
        }
    }

    /// Flags the store for rebuilding at the next launch, keeps the
    /// invitation for then, and says what to do.
    private func storeIsStuck(_ tracker: Tracker, invitationURL: URL?, technical: String? = nil) {
        let name = tracker.container.name
        let verdict: SharedStoreRepairLedger.Verdict
        if let known = stuckStores[tracker.moduleID] {
            verdict = known
        } else {
            verdict = SharedStoreRepairs.update(name) { $0.foundStuck() }
            stuckStores[tracker.moduleID] = verdict
            let next = verdict == .gaveUp ? "stuck again after being rebuilt; left alone" : "stuck; rebuilt at the next launch"
            ShareLog.logger.error("\(name, privacy: .public) shared store \(next, privacy: .public): \(technical ?? "", privacy: .public)")
            record(.sharedStorage, "\(next)\(technical.map { ", \($0)" } ?? "")", for: tracker)
        }

        guard let invitationURL else {
            trackersToMention.insert(tracker.moduleID)
            mentionStuckStores()
            return
        }
        // Its own message says as much as the notice would.
        trackersToMention.remove(tracker.moduleID)
        switch verdict {
        case .repairsAtNextLaunch:
            PendingShareInvitations.update { $0.add(invitationURL, containerName: name) }
            show(.stuckWithInvitation(tracker: tracker.name))
        case .gaveUp:
            PendingShareInvitations.update { $0.remove(invitationURL) }
            show(.gaveUp(trackers: [tracker.name]))
        }
    }

    /// Once per launch, for every store found stuck by then: several fail
    /// within moments of each other as the app starts, and an invitation that
    /// launched it has its own message.
    private func mentionStuckStores() {
        guard !hasMentionedStuckStores else { return }
        hasMentionedStuckStores = true
        Task {
            try? await Task.sleep(for: .seconds(3))
            let stuck = trackers.filter { trackersToMention.contains($0.moduleID) }
            let repairable = stuck.filter { stuckStores[$0.moduleID] == .repairsAtNextLaunch }
            let beyondRepair = stuck.filter { tracker in
                stuckStores[tracker.moduleID] == .gaveUp
                    && SharedStoreRepairs.update(tracker.container.name) { $0.shouldSayGaveUp() }
            }
            if !repairable.isEmpty { show(.stuck(trackers: repairable.map(\.name))) }
            if !beyondRepair.isEmpty { show(.gaveUp(trackers: beyondRepair.map(\.name))) }
        }
    }

    /// Accepts an invitation kept over a repair, as though its link had been
    /// tapped again.
    private func resume(_ invitation: PendingShareInvitation) async {
        guard let tracker = trackers.first(where: { $0.container.name == invitation.containerName }),
              let identifier = tracker.container.cloudKitContainerIdentifier else { return }
        let answer: Result<CKShare.Metadata, ShareAcceptFailure>? = await Bounded.wait(.seconds(30)) { done in
            CKContainer(identifier: identifier).fetchInvitation(at: invitation.url, completion: done)
        }
        // Tapped again meanwhile, and already taken care of.
        guard PendingShareInvitations.load().contains(invitation.url) else { return }
        switch answer {
        case .success(let metadata)?:
            handOver(metadata)
        case .failure(let failure)? where !failure.isTemporary:
            PendingShareInvitations.update { $0.remove(invitation.url) }
            ShareLog.logger.error("\(invitation.containerName, privacy: .public) kept invitation can't be read: \(failure.technical, privacy: .public)")
            record(.invitation, "link couldn't be read after the rebuild, \(failure.technical)", for: tracker)
            show(.failed(failure.reason, tracker: tracker.name))
        case .failure, nil:
            // Offline, most likely. Still kept: the next launch tries again.
            PendingShareInvitations.update { $0.giveBackTry(for: invitation.url) }
            ShareLog.logger.error("\(invitation.containerName, privacy: .public) kept invitation: iCloud didn't answer, try \(invitation.attempts, privacy: .public)")
        }
    }

    // MARK: - Saying so

    private func show(_ message: ShareAcceptMessage) {
        let new = Outcome(title: message.title, message: message.message)
        if outcome == nil, waitingOutcomes.isEmpty {
            outcome = new
        } else {
            waitingOutcomes.append(new)
        }
    }

    private func record(_ outcome: SharedChangeLogEntry.Outcome, _ detail: String, for tracker: Tracker) {
        // The whole error is in the Sharing log; this is a row on a page.
        SharedChangeActivityLog.record(SharedChangeLogEntry(moduleID: tracker.moduleID, outcome: outcome, detail: String(detail.prefix(500))))
    }
}
