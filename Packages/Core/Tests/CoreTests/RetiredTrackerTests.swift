import Foundation
import Testing
@testable import Core

@Test func aTrackerThatMovedOpensTheOneItMovedInto() throws {
    #expect(RetiredTracker.current("points") == "finance")
    #expect(RetiredTracker.current("trips") == "trips")
    #expect(RetiredTracker.current("unheard of") == "unheard of")
    // What a widget still showing it links to.
    let link = try #require(TrackerLink.url("points"))
    #expect(TrackerLink.trackerID(link).map(RetiredTracker.current) == "finance")
}

@Test func aSavedLayoutNamingARetiredTrackerKeepsTheRest() {
    let known = ["trips", "finance", "todo"]
    let saved = TrackerLayout(order: ["points", "todo", "finance", "trips"], hidden: ["points", "trips"])
    #expect(saved.resolved(against: known) == TrackerLayout(order: ["todo", "finance", "trips"], hidden: ["trips"]))
    // Only the one that's gone was showing: the home screen still isn't empty.
    let onlyPoints = TrackerLayout(order: ["points", "trips", "finance", "todo"], hidden: ["trips", "finance", "todo"])
    #expect(onlyPoints.resolved(against: known).visible == ["trips"])
}

@MainActor
@Test func aLinkToARetiredShareSaysWhereItWent() {
    let router = ShareAcceptRouter.shared
    router.retire(shareType: "CD_RetiredTest", moduleName: "Points", nowIn: "Finance")
    #expect(router.messageForUnclaimed("CD_RetiredTest") == .retired(tracker: "Points", nowIn: "Finance"))
    #expect(router.messageForUnclaimed("CD_Unheard") == .madeByOlderVersion)
    #expect(router.messageForUnclaimed(nil) == .madeByOlderVersion)
    let message = ShareAcceptMessage.retired(tracker: "Points", nowIn: "Finance")
    #expect(message.title == "Couldn't Open This Share")
    #expect(message.message.contains("share Finance with you"))
}
