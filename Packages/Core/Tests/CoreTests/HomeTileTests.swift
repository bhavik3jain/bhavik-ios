import Foundation
import Testing
@testable import Core

private let known = ["trips", "explore", "gym", "tv", "parcels", "fuel", "finance", "recipes", "todo", "meals", "fantasy"]

// MARK: - Which trackers have a tile

@Test func homeStartsWithTripsToDoFinanceAndOrders() {
    #expect(HomeLayout.standard.tiles(visible: known) == ["trips", "todo", "finance", "parcels"])
    #expect(HomeLayout.standard.others(visible: known) == ["explore", "gym", "tv", "fuel", "recipes", "meals", "fantasy"])
    #expect(Set(HomeLayout.standardOrder) == Set(known))
}

@Test func aHiddenTrackersPlaceGoesToAnotherAndComesBackWithIt() {
    let visible = known.filter { $0 != "todo" }
    #expect(HomeLayout.standard.tiles(visible: visible) == ["trips", "explore", "finance", "parcels"])
    #expect(HomeLayout.standard.tiles(visible: known)[1] == "todo")
}

@Test func lookingAtEditHomeKeepsAHiddenTrackersPlace() {
    let visible = known.filter { $0 != "todo" }
    let untouched = HomeLayoutDraft(HomeLayout.standard.tiles(visible: visible)).layout(visible: visible)
    #expect(HomeLayout.standard.adopting(untouched, visible: visible) == .standard)
    var moved = HomeLayoutDraft(HomeLayout.standard.tiles(visible: visible))
    moved.move("finance", to: 0)
    let edited = moved.layout(visible: visible)
    #expect(HomeLayout.standard.adopting(edited, visible: visible) == edited)
}

@Test func oddStoredLayoutsStillFillFourPlaces() {
    #expect(HomeLayout(chosen: ["tv", "tv", "points", "gym", "fuel"]).tiles(visible: known) == ["tv", "trips", "explore", "gym"], "A repeat and a tracker that's gone")
    #expect(HomeLayout(chosen: []).tiles(visible: known) == ["trips", "explore", "gym", "tv"])
    #expect(HomeLayout.standard.tiles(visible: ["gym", "tv"]) == ["gym", "tv"])
    #expect(HomeLayout.standard.tiles(visible: []).isEmpty)
}

@Test func aLayoutSurvivesBeingSaved() throws {
    let layout = HomeLayout(chosen: ["meals", "tv", "gym", "trips"])
    #expect(try JSONDecoder().decode(HomeLayout.self, from: JSONEncoder().encode(layout)) == layout)
}

@Test(arguments: 0...6)
func everyTileHasASizeAndOnlyOneIsOnTop(count: Int) {
    let sizes = HomeLayout.sizes(count: count)
    #expect(sizes.count == min(count, 4))
    #expect(sizes.count { $0 == .top } == min(count, 1))
    #expect(sizes.count { $0 == .small } % 2 == 0)
}

@Test func theOrderIsTheirsOnceTheyHaveOne() {
    #expect(HomeLayout.ordered(.default(for: known), known: known) == HomeLayout.standardOrder)
    #expect(HomeLayout.ordered(TrackerLayout(order: known.reversed()), known: known) == known.reversed())
}

// MARK: - Edit Home

@Test func aTileTakenOffLeavesAPlaceForTheNextOneAdded() {
    var draft = HomeLayoutDraft(["trips", "todo", "finance", "parcels"])
    draft.remove("todo")
    #expect(draft.places == ["trips", nil, "finance", "parcels"])
    #expect(!draft.isFull)
    draft.add("meals")
    #expect(draft.places == ["trips", "meals", "finance", "parcels"])
    draft.add("meals")
    draft.add("gym")
    #expect(draft.places == ["trips", "meals", "finance", "gym"], "With all four taken, the last one gives way")
}

@Test func draggingShufflesTheOthersAlong() {
    var draft = HomeLayoutDraft(["trips", "todo", "finance", "parcels"])
    draft.move("parcels", to: 0)
    #expect(draft.places == ["parcels", "trips", "todo", "finance"])
    draft.move("parcels", to: 9)
    draft.move("gym", to: 0)
    #expect(draft.places == ["parcels", "trips", "todo", "finance"], "Nowhere, and nothing")
}

@Test func whatIsSavedIsAlwaysFour() {
    var draft = HomeLayoutDraft(["trips", "todo", "finance", "parcels"])
    draft.remove("trips")
    draft.remove("finance")
    #expect(draft.layout(visible: HomeLayout.standardOrder).chosen == ["trips", "todo", "finance", "parcels"], "Left empty, a place goes to whoever is next")
    #expect(draft.layout(visible: ["gym", "tv", "todo", "parcels"]).chosen == ["gym", "todo", "tv", "parcels"])
}

@Test func fewerThanFourTrackersMeanFewerPlaces() {
    var draft = HomeLayoutDraft(["gym", "tv"], places: 2)
    draft.remove("tv")
    draft.add("tv")
    #expect(draft.places == ["gym", "tv"])
    var none = HomeLayoutDraft([], places: 0)
    none.add("gym")
    #expect(none.places.isEmpty)
}

// MARK: - A tile's pieces

@Test func progressStaysWithinItsTotal() {
    #expect(LookProgress(done: 9, total: 4).done == 4)
    #expect(LookProgress(done: -1, total: 4).done == 0)
    #expect(LookProgress(done: 1, total: 0).fraction == 0)
    #expect(LookProgress(done: 1, total: 4).segments == 4)
    #expect(LookProgress(done: 1, total: 25).segments == nil, "Slivers")
}

@Test func aPromptSaysOneThingAtEverySize() {
    let tile = HomeTile.prompt(.unused, name: "Orders", title: "No orders yet", message: "Add a tracking number", button: "Add an order", shortButton: "Add", fact: "No orders yet")
    #expect(tile.state == .unused)
    for size in HomeTile.Size.allCases { #expect(tile.content(size).title == "No orders yet") }
    #expect(tile.top.detail == .button("Add an order", .add()))
    #expect(tile.wide.detail == .button("Add", .add()))
    #expect(tile.small.subtitle.isEmpty, "No room for it")
}

@Test func daysAreNamedNearAndDatedFar() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    calendar.locale = Locale(identifier: "en_GB")
    // A Thursday, late.
    let now = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 23, minute: 30))!
    func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))! }
    func name(_ offset: Int) -> String { TileDay.name(day(offset), asOf: now, calendar: calendar) }
    #expect([-1, 0, 1].map(name) == ["Yesterday", "Today", "Tomorrow"])
    #expect(name(6) == "Wednesday")
    #expect(name(7) == "22 January", "Next Thursday isn't Thursday")
    #expect(name(-7) == "8 January")
    #expect(TileDay.inSentence(day(1), asOf: now, calendar: calendar) == "tomorrow")
    #expect(TileDay.inSentence(day(-3), asOf: now, calendar: calendar) == "on Monday")
}

@Test func aheadOfAnEvenPaceIsNeitherGoodNorOver() {
    func pace(_ x: Double, _ y: Double, isOver: Bool = false) -> HomeTile.Pace {
        HomeTile.Pace(points: [.init(x: 0, y: 0), .init(x: x, y: y)], isOver: isOver)
    }
    #expect(pace(0.5, 0.4).meaning == .under)
    #expect(pace(0.5, 0.5).meaning == .under)
    #expect(pace(0.5, 0.6).meaning == .ahead)
    #expect(pace(0.5, 1.2, isOver: true).meaning == .over)
    #expect(HomeTile.Pace(points: [], isOver: false).meaning == .under)
}

@Test func aMonthsFirstDaysAreDrawnCloserUp() {
    func window(_ x: Double) -> Double { HomeTile.Pace(points: [.init(x: x, y: 0.1)], isOver: false).window }
    #expect(window(0.01) == 0.1)
    #expect(abs(window(0.1) - 0.3) < 0.0001)
    #expect(window(0.4) == 1)
    #expect(window(1) == 1)
}
