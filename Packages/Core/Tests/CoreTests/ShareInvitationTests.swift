import CloudKit
import Foundation
import Testing
@testable import Core

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private let someoneElse = "_someoneelse"

// MARK: - OwnShareCheck

/// Opening your own link used to say "Share Added" and stop the tracker's
/// shared store syncing for good.
@Test func anInvitationToYourOwnShareIsRecognisedByAnyOfItsSigns() {
    #expect(OwnShareCheck.isOwn(role: .owner, currentUserRole: nil, zoneOwner: someoneElse))
    #expect(OwnShareCheck.isOwn(role: .unknown, currentUserRole: .owner, zoneOwner: someoneElse))
    #expect(OwnShareCheck.isOwn(role: .unknown, currentUserRole: nil, zoneOwner: CKCurrentUserDefaultName))
}

@Test func anInvitationFromSomeoneElseIsNotYourOwn() {
    #expect(!OwnShareCheck.isOwn(role: .privateUser, currentUserRole: .privateUser, zoneOwner: someoneElse))
    #expect(!OwnShareCheck.isOwn(role: .publicUser, currentUserRole: nil, zoneOwner: someoneElse))
    #expect(!OwnShareCheck.isOwn(role: .unknown, currentUserRole: nil, zoneOwner: someoneElse))
}

// MARK: - ShareAcceptFailure

private func cloudKitError(_ code: CKError.Code, _ info: [String: Any] = [:]) -> NSError {
    NSError(domain: CKError.errorDomain, code: code.rawValue, userInfo: info)
}

@Test func aFailureIsSortedByWhatThePersonCanDoAboutIt() {
    #expect(ShareAcceptFailure(cloudKitError(.networkUnavailable)).reason == .offline)
    #expect(ShareAcceptFailure(cloudKitError(.notAuthenticated)).reason == .noAccount)
    #expect(ShareAcceptFailure(cloudKitError(.unknownItem)).reason == .notAvailable)
    #expect(ShareAcceptFailure(cloudKitError(.internalError)).reason == .other)
    let stuck = cloudKitError(.invalidArguments, [NSLocalizedDescriptionKey: StuckSharedStore.serverMessage])
    #expect(ShareAcceptFailure(cloudKitError(.partialFailure, [CKPartialErrorsByItemIDKey: ["zone": stuck] as [AnyHashable: any Error]])).reason == .stuckStore)
    // Core Data wraps CloudKit's error in its own.
    let wrapped = NSError(domain: NSCocoaErrorDomain, code: 134_400, userInfo: [NSUnderlyingErrorKey: cloudKitError(.networkFailure)])
    #expect(ShareAcceptFailure(wrapped).reason == .offline)
}

private let everyMessage: [ShareAcceptMessage] = [
    .ownShare(tracker: "Trips"), .madeByOlderVersion, .noStore(tracker: "Trips"), .retired(tracker: "Points", nowIn: "Finance"),
    .failed(.stuckStore, tracker: "Trips"), .failed(.offline, tracker: "Trips"), .failed(.noAccount, tracker: "Trips"),
    .failed(.notAvailable, tracker: "Trips"), .failed(.other, tracker: "Trips"),
    .downloading(tracker: "Trips"), .added(tracker: "Trips"),
    .notArrived(tracker: "Trips", downloaded: true), .notArrived(tracker: "Trips", downloaded: false),
    .stuckWithInvitation(tracker: "Trips"), .stuck(trackers: ["Trips"]), .gaveUp(trackers: ["Trips"]),
]

/// The alert was once a screenful of CKError.
@Test func noMessageShowsTheErrorItself() {
    for message in everyMessage {
        for jargon in ["CKError", "zone", "mirroring", "error", "__"] {
            #expect(!message.message.contains(jargon), "\(message)")
        }
        #expect(message.message.count < 330, "\(message)")
    }
}

@Test func onlyAShareThatArrivedIsSaidToBeAdded() {
    #expect(everyMessage.filter { $0.title == "Share Added" } == [.added(tracker: "Trips")])
}

@Test func stuckStorageSaysToCloseTheAppAndThatTheShareFollows() {
    let message = ShareAcceptMessage.stuckWithInvitation(tracker: "Meals").message
    #expect(message == "Shared storage for Meals got stuck. Close Multitrack completely and open it again, and the share will be added.")
    #expect(ShareAcceptMessage.stuck(trackers: ["Trips", "Meals"]).message.contains("Meals and Trips"))
}

// MARK: - ShareArrivalPlan

@Test func aShareThatArrivesQuicklyIsSaidOnce() {
    var plan = ShareArrivalPlan()
    #expect(plan.next(waited: 0, hasArrived: false, importFinished: false) == .wait)
    #expect(plan.next(waited: 4, hasArrived: true, importFinished: true) == .added)
}

@Test func aSlowDownloadIsMentionedOnceThenTheArrivalIs() {
    var plan = ShareArrivalPlan()
    #expect(plan.next(waited: 8, hasArrived: false, importFinished: false) == .sayDownloading)
    #expect(plan.next(waited: 10, hasArrived: false, importFinished: true) == .wait)
    #expect(plan.next(waited: 90, hasArrived: true, importFinished: true) == .added)
}

/// The partner's meal plan: joined, and nothing ever came.
@Test func aShareThatNeverArrivesSaysWhichSideItIsWaitingOn() {
    var plan = ShareArrivalPlan()
    #expect(plan.next(waited: 120, hasArrived: false, importFinished: true) == .notArrived(downloaded: true))
    #expect(plan.next(waited: 120, hasArrived: false, importFinished: false) == .notArrived(downloaded: false))
    #expect(plan.next(waited: 120, hasArrived: true, importFinished: false) == .added, "There at the last look is there")
}

/// Only the pauses were counted, so looks held up by an import each added ten
/// seconds nobody saw.
@Test func slowLooksCountAsWaitingButTimeAwayDoesNot() {
    #expect(ShareArrivalPlan.counted(.seconds(2)) == 2)
    #expect(ShareArrivalPlan.counted(.milliseconds(7_500)) == 7.5)
    #expect(ShareArrivalPlan.counted(.seconds(3_600)) == ShareArrivalPlan.lookLimit + ShareArrivalPlan.pause)
}

// MARK: - PendingShareInvitations

private func link(_ name: String) throws -> URL {
    try #require(URL(string: "https://www.icloud.com/share/\(name)"))
}

@Test func aKeptInvitationWaitsForItsStoreToBeRebuilt() throws {
    var invitations = PendingShareInvitations()
    invitations.add(try link("a"), containerName: "TripStore", at: start)
    invitations.add(try link("b"), containerName: "MealStore", at: start)
    let ready = invitations.takeReady(asOf: start + 60) { $0 == "TripStore" }
    #expect(ready.map(\.url) == [try link("a")])
    #expect(invitations.items.map(\.attempts) == [1, 0])
    #expect(invitations.contains(try link("b")))
}

@Test func aKeptInvitationExpiresAndRunsOutOfTries() throws {
    var invitations = PendingShareInvitations()
    invitations.add(try link("a"), containerName: "TripStore", at: start)
    for _ in 0..<PendingShareInvitations.maximumAttempts {
        #expect(invitations.takeReady(asOf: start + 60) { _ in true }.count == 1)
        // Stuck again and kept again: the tries still count.
        invitations.add(try link("a"), containerName: "TripStore", at: start)
    }
    #expect(invitations.takeReady(asOf: start + 60) { _ in true }.isEmpty)
    #expect(invitations.items.isEmpty)

    invitations.add(try link("b"), containerName: "TripStore", at: start)
    #expect(invitations.takeReady(asOf: start + PendingShareInvitations.lifetime) { _ in true }.isEmpty)
    #expect(invitations.items.isEmpty)
}

@Test func launchesWithoutAConnectionUseUpNoTries() throws {
    var invitations = PendingShareInvitations()
    invitations.add(try link("a"), containerName: "TripStore", at: start)
    for _ in 0..<5 {
        #expect(invitations.takeReady(asOf: start + 60) { _ in true }.count == 1)
        invitations.giveBackTry(for: try link("a"))
    }
    #expect(invitations.items.map(\.attempts) == [0])
    #expect(invitations.takeReady(asOf: start + PendingShareInvitations.lifetime) { _ in true }.isEmpty, "Still not kept for ever")
}

@Test func keptInvitationsSurviveARelaunchAndLeaveNothingBehind() throws {
    let defaults = try #require(UserDefaults(suiteName: "ShareInvitationTests-\(UUID().uuidString)"))
    PendingShareInvitations.update(in: defaults) { try? $0.add(link("a"), containerName: "TripStore", at: start) }
    #expect(PendingShareInvitations.load(from: defaults).items.map(\.containerName) == ["TripStore"])
    PendingShareInvitations.update(in: defaults) { try? $0.remove(link("a")) }
    #expect(defaults.data(forKey: PendingShareInvitations.defaultsKey) == nil)
}
