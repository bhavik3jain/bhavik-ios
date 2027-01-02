import Core
import Foundation
import Testing
@testable import MealTracker

private let cal = calendar()
private func at(_ hour: Int) -> Date { cal.date(bySettingHour: hour, minute: 0, second: 0, of: day("2026-12-24").date(in: cal))! }

@Test func dinnerStillToPlanIsWhatToDoOnceNothingElseIsLeft() {
    let toast = meal("Toast", "2026-12-24", .breakfast)
    let tacos = meal("Mushroom tacos", "2026-12-25")
    let morning = MealAhead([toast, tacos], roster: household, asOf: at(7), calendar: cal)
    #expect(morning.openDinner == nil)
    #expect(morning.coming.first?.headline?.title == "Toast")
    let evening = MealAhead([toast, tacos], roster: household, asOf: at(17), calendar: cal)
    #expect(evening.openDinner?.ref == MealSlotRef(day: day("2026-12-24"), slot: .dinner))
    #expect(evening.coming.map(evening.when) == ["Tomorrow"])
}

@Test func thisWeekStartsTodayAndAnyOtherAtItsStart() {
    let today = day("2026-12-24")
    let week = MealWeek(containing: today)
    let this = MealBoard([], week: week, roster: household, today: today).fromToday
    #expect(this.ahead.first?.day == today)
    #expect(this.earlier.map(\.day) + this.ahead.map(\.day) == week.days)
    let next = MealBoard([], week: week.next, roster: household, today: today).fromToday
    #expect(next.ahead.map(\.day) == week.next.days)
    #expect(next.earlier.isEmpty)
    let last = MealBoard([], week: week.previous, roster: household, today: today).fromToday
    #expect(last.ahead.map(\.day) == week.previous.days)
}
