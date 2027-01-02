import Core
import CoreData
import Testing
@testable import ExploreTracker

/// Kept for the whole run: a guide's id is only good while its store is.
@MainActor
private let container = CloudSharedStore.makeContainer(
    name: "ExploreHomeTileTests-\(UUID().uuidString)",
    model: GuideModel.make(),
    containerID: "iCloud.com.bhavikjain.trackers.tests",
    inMemory: true
)

/// With the id of a real guide, as the other Explore tests have.
@MainActor
private func guide(_ name: String, places: Int, tried: Int, pinned: Bool = false) -> GuideSummary {
    let id = SharedGuide(context: container.viewContext, name: name).objectID
    return GuideSummary(id: id, name: name, areaLabel: "", placeCount: places, triedCount: tried, counts: [:], region: nil, isPinned: pinned)
}

@MainActor
@Test func theTileIsTheGuideWithMostLeftUnlessOneIsPinned() {
    let (lisbon, porto) = (guide("Lisbon", places: 20, tried: 5), guide("Porto", places: 8, tried: 6, pinned: true))
    #expect(ExploreTile.make([lisbon, guide("Faro", places: 3, tried: 0)]).top.title == "Lisbon")
    let pinned = ExploreTile.make([lisbon, porto])
    #expect(pinned.top.title == "Porto")
    #expect(pinned.top.detail == .dots(LookProgress(done: 6, total: 8), done: "6 tried", left: "2 to go"))
    #expect(pinned.small.subtitle == "6 of 8 places tried")
    #expect(pinned.fact == "17 places to try", "Every guide's")
    #expect(ExploreTile.make([guide("Porto", places: 8, tried: 8, pinned: true), lisbon]).top.title == "Lisbon", "A pinned one that's finished has nothing to say")
}

@MainActor
@Test func everythingTriedAndNothingYet() {
    let done = ExploreTile.make([guide("Porto", places: 8, tried: 8)])
    #expect(done.state == .quiet)
    #expect(done.fact == "8 places tried")
    #expect(ExploreTile.make([guide("Porto", places: 0, tried: 0)]).fact == "1 guide")
    #expect(ExploreTile.make([]).state == .unused)
}

@MainActor
@Test func theListLeadsWithAGuideOnlyWhileOneHasSomethingToTry() {
    let (lisbon, porto) = (guide("Lisbon", places: 20, tried: 5), guide("Porto", places: 8, tried: 8, pinned: true))
    #expect(ExploreTile.lead([porto, lisbon]) == lisbon)
    #expect(ExploreTile.lead([porto]) == nil)
    #expect(ExploreTile.lead([]) == nil)
    #expect(ExploreTile.tile(lisbon).fact == "15 places to try", "Its own, on its own")
}
