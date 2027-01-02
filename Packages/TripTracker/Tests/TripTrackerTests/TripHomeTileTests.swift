import Core
import CoreData
import Foundation
import Testing
@testable import TripTracker

@MainActor
@Test func theNextTripCountsDownWithItsFlight() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    let before = TripTrackerModule.homeTile(trips: [trip], wishes: [], asOf: day(5, 29))
    #expect(before.state == .active)
    #expect(before.top.title == "Rome & Amalfi")
    #expect(before.top.figure == .init("8", "days to go"))
    guard case .progress = before.top.detail else { Issue.record("No flight: how far along the plan is"); return }

    let flight = SharedFlight(context: context, airlineCode: "XX", number: "1", originCode: "JFK", destinationCode: "FCO", dayIndex: 0)
    flight.departsAt = day(6, 6, 18, 40)
    flight.trip = trip
    guard case .flight(let drawn) = TripTrackerModule.homeTile(trips: [trip], wishes: [], asOf: day(5, 29)).top.detail else { Issue.record("No flight"); return }
    #expect((drawn.from, drawn.to, drawn.arrives) == ("JFK", "FCO", ""))
    #expect(!drawn.departs.isEmpty)
}

@MainActor
@Test func whatIsArrangedShowsInsteadOfTheDaysPlanned() throws {
    let trip = makeRome(in: try makeContext())
    let booked = SharedTripTask(title: "Book hotel", kind: TripTaskKind.allCases[0], trip: trip)
    booked.completedAt = day(5, 1)
    _ = SharedTripTask(title: "Book train", kind: TripTaskKind.allCases[0], trip: trip)
    let tile = TripTrackerModule.homeTile(trips: [trip], wishes: [], asOf: day(6, 5))
    #expect(tile.wide.subtitle == "1 of 2 things arranged")
    #expect(tile.wide.detail == .progress(LookProgress(done: 1, total: 2)))
    #expect(tile.wide.figure == .init("1", "day"))
}

@MainActor
@Test func aTripUnderWayShowsWhatIsNextToday() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    addItem("Colosseum", to: trip, in: context, day: 2, at: (9, 0), done: true)
    addItem("Galleria", to: trip, in: context, day: 2, at: (16, 0), sortOrder: 1)
    addItem("Trattoria", to: trip, in: context, day: 2, at: (20, 0), sortOrder: 2)
    let tile = TripTrackerModule.homeTile(trips: [trip], wishes: [], asOf: day(6, 8, 12))
    #expect(tile.top.figure == .init("3", "of 9 days"))
    guard case .rows(let rows) = tile.top.detail else { Issue.record("No rows"); return }
    #expect(rows.map(\.title) == ["Galleria", "Trattoria"])
    #expect(tile.fact == "Rome & Amalfi, day 3")
}

@MainActor
@Test func noTripComingUpAndNoneAtAll() throws {
    let trip = makeRome(in: try makeContext())
    #expect(TripTrackerModule.homeTile(trips: [trip], wishes: [], asOf: day(8, 1)).state == .quiet)
    #expect(TripTrackerModule.homeTile(trips: [], wishes: [], asOf: day(8, 1)).state == .unused)
}
