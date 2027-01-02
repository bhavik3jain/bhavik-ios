import CoreData
import Foundation
import Testing
@testable import TripTracker

@MainActor
@Test func whatIsNextLeadsTodayAndTheRestKeepsItsOrder() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    addItem("Colosseum", to: trip, in: context, day: 2, at: (9, 0), done: true)
    addItem("Galleria", to: trip, in: context, day: 2, at: (16, 0))
    addItem("Trattoria", to: trip, in: context, day: 2, at: (20, 0))
    addItem("Gelato", to: trip, in: context, day: 2)
    let page = PlanPage(DayPlan(trip: trip, dayIndex: 2), asOf: day(6, 8, 12))
    #expect(page.lead?.title == "Galleria")
    #expect(page.timed.map(\.title) == ["Colosseum", "Trattoria"])
    #expect(page.nowIndex == 1)
    #expect(page.anytime.map(\.title) == ["Gelato"])
    #expect(page.hasTicks)
}

@MainActor
@Test func aStopUnderWayLeadsWithoutMovingNow() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    addItem("Museum", to: trip, in: context, day: 2, at: (11, 0), minutes: 120)
    addItem("Lunch", to: trip, in: context, day: 2, at: (14, 0))
    let page = PlanPage(DayPlan(trip: trip, dayIndex: 2), asOf: day(6, 8, 12))
    #expect(page.lead?.title == "Museum")
    #expect(page.nowIndex == 0)
}

@MainActor
@Test func aComingDayLeadsWithItsFirstStopAndAPastOneWithNothing() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    addItem("Arrive", to: trip, in: context, day: 0, at: (10, 0))
    addItem("Anytime", to: trip, in: context, day: 4)
    addItem("Boat", to: trip, in: context, day: 4, at: (8, 0))
    let coming = PlanPage(DayPlan(trip: trip, dayIndex: 4), asOf: day(6, 8))
    #expect(coming.lead?.title == "Boat")
    #expect(coming.timed.isEmpty && coming.nowIndex == nil)
    let past = PlanPage(DayPlan(trip: trip, dayIndex: 0), asOf: day(6, 8))
    #expect(past.lead == nil)
    #expect(past.timed.map(\.title) == ["Arrive"])
    #expect(!PlanPage(DayPlan(trip: trip, dayIndex: 0), asOf: day(5, 1)).hasTicks)
}

@MainActor
@Test func theNavyCardOffersWhatItsStopCanDo() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    let placed = addItem("Museum", to: trip, in: context, day: 0, placed: true)
    let loose = addItem("Wander", to: trip, in: context, day: 0)
    let coded = addFlight(("XX", "1"), to: trip, in: context, day: 0, code: "QWERTY")
    let bare = addFlight(("XX", "2"), to: trip, in: context, day: 0)
    #expect(PlanPage.LeadAction.of(.item(placed)) == .directions)
    #expect(PlanPage.LeadAction.of(.item(loose)) == nil)
    #expect(PlanPage.LeadAction.of(.flight(coded)) == .copyCode("QWERTY"))
    #expect(PlanPage.LeadAction.of(.flight(bare)) == nil)
}

@MainActor
@Test func aDaysSubtitleCountsWhatIsDoneOnceItHasCome() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    addItem("Museum", to: trip, in: context, day: 2, done: true)
    addItem("Lunch", to: trip, in: context, day: 2)
    let plan = DayPlan(trip: trip, dayIndex: 2)
    #expect(PlanPage.subtitle(plan, asOf: day(6, 8)).hasSuffix("1 of 2 done"))
    #expect(PlanPage.subtitle(plan, asOf: day(6, 7)).hasPrefix("Day 3 of 9"))
    #expect(!PlanPage.subtitle(plan, asOf: day(6, 7)).contains("done"))
}

@MainActor
@Test func theTripListLeadsWithTheTripUnderWayOrTheNextOne() throws {
    let context = try makeContext()
    let rome = makeRome(in: context)
    let later = SharedTrip(context: context, title: "Lisbon", destination: "", startDate: day(7, 1), endDate: day(7, 3))
    let now = day(6, 8)
    let page = TripsPage(TripGroups([later, rome], asOf: now))
    #expect(page.lead == rome)
    #expect(page.inProgress.isEmpty)
    #expect(page.upcoming == [later])
    #expect(TripsPage(TripGroups([later, rome], asOf: day(6, 20))).lead == later)
    #expect(TripsPage(TripGroups([rome], asOf: day(6, 20))).lead == nil)
    #expect(TripsPage.value(rome, asOf: now) == "Day 3 of 9")
    #expect(TripsPage.value(later, asOf: now) == "23 days")
    #expect(TripsPage.value(later, asOf: day(6, 30)) == "Tomorrow")
    #expect(TripsPage.value(rome, asOf: day(6, 20)).contains("2026"))
}

@Test func everyFaceOfATripIsInThePillOrUnderItsMore() {
    let all = TripSection.pill + TripSection.more
    #expect(all.count == TripSection.allCases.count)
    #expect(Set(all) == Set(TripSection.allCases))
}
