import Core
import Foundation
import SwiftData
import Testing
@testable import GymTracker

private let cal = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    calendar.locale = Locale(identifier: "en_US")
    calendar.firstWeekday = 2
    return calendar
}()

/// A Thursday.
private let now = cal.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 18))!

@MainActor
private func workout(_ name: String, daysAgo days: Int) -> WorkoutSession {
    let session = WorkoutSession(name: name, startedAt: cal.date(byAdding: .day, value: -days, to: now)!)
    session.finishedAt = session.startedAt.addingTimeInterval(3_000)
    return session
}

@MainActor
@Test func theTileMarksTheDaysTrainedThisWeek() {
    let tile = GymTrackerModule.homeTile(sessions: [workout("Legs", daysAgo: 2), workout("Push", daysAgo: 3), workout("Pull", daysAgo: 9)], asOf: now, calendar: cal)
    #expect(tile.small.title == "Legs")
    #expect(tile.small.subtitle == "Tuesday")
    #expect(tile.top.figure == .init("2", "days this week"))
    guard case .week(let days) = tile.small.detail else { Issue.record("No week"); return }
    #expect(days.map(\.initial) == ["M", "T", "W", "T", "F", "S", "S"])
    #expect(days.map(\.isDone) == [true, true, false, false, false, false, false])
    #expect(tile.fact == "Legs on Tuesday")
}

@MainActor
@Test func aWeekNotStartedYetAndNoWorkoutsAtAll() {
    let quiet = GymTrackerModule.homeTile(sessions: [workout("Pull", daysAgo: 9)], asOf: now, calendar: cal)
    #expect(quiet.state == .quiet)
    #expect(quiet.wide.detail == .button("Start", .add()))
    #expect(GymTrackerModule.homeTile(sessions: [], asOf: now, calendar: cal).state == .unused)
}

@MainActor
@Test func aPastWorkoutSaysWhatWasDoneAndHowLongItTook() {
    let session = workout("Legs", daysAgo: 2)
    #expect(WorkoutStats.summaryLine(for: session, calendar: cal) == "No sets done · 50 min · 2026")
    session.finishedAt = nil
    #expect(WorkoutStats.summaryLine(for: session, calendar: cal) == "No sets done · 2026")
}
