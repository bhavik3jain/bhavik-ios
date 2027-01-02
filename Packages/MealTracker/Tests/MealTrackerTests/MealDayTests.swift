import Foundation
import Testing
@testable import MealTracker

func calendar(_ zone: String = "America/New_York", firstWeekday: Int = 1, _ identifier: Calendar.Identifier = .gregorian) -> Calendar {
    var calendar = Calendar(identifier: identifier)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.firstWeekday = firstWeekday
    return calendar
}

func day(_ key: String) -> MealDay { MealDay(key: key)! }

/// Midday in New York on that day.
func noon(_ key: String) -> Date { day(key).date(in: calendar()).addingTimeInterval(12 * 3600) }

let us = Locale(identifier: "en_US")

@Test func aDayReadsBackFromItsKey() {
    for key in ["2026-12-24", "2027-01-01", "2028-02-29"] { #expect(MealDay(key: key)?.key == key) }
    for key in ["", "2026-02-30", "2026-1-1", "2026-12-24T00", "tomorrow"] { #expect(MealDay(key: key) == nil, "\(key)") }
}

@Test func aDayStaysItselfInEveryTimeZone() {
    for zone in ["Pacific/Kiritimati", "Asia/Beirut", "Europe/London", "Pacific/Pago_Pago"] {
        // 29 March 2026 has no midnight in Beirut.
        for key in ["2026-12-21", "2026-03-29"] {
            #expect(MealDay(day(key).date(in: calendar(zone)), in: calendar(zone)) == day(key), "\(zone)")
        }
    }
}

/// A shared plan's week is the same seven days for everyone.
@Test func aWeekIsSundayToSaturdayWhateverTheReadersOwnStartsOn() {
    for firstWeekday in 1...7 {
        for identifier in [Calendar.Identifier.gregorian, .islamicUmmAlQura, .buddhist, .hebrew] {
            let today = MealDay(noon("2026-12-23"), in: calendar(firstWeekday: firstWeekday, identifier))
            let week = MealWeek(containing: today)
            #expect(week.days.map(\.key) == ["2026-12-20", "2026-12-21", "2026-12-22", "2026-12-23", "2026-12-24", "2026-12-25", "2026-12-26"])
        }
    }
    #expect(MealWeek(containing: day("2026-12-20")).start == day("2026-12-20"), "Sunday starts it")
    #expect(MealWeek(containing: day("2026-12-26")).start == day("2026-12-20"), "Saturday ends it")
}

@Test func aWeekRunsAcrossNewYear() {
    let week = MealWeek(containing: day("2027-01-01"))
    #expect(week.start.key == "2026-12-27")
    #expect(week.days.last?.key == "2027-01-02")
    #expect(week.contains(day("2026-12-31")) && !week.contains(day("2027-01-03")))
    #expect(week.next.start.key == "2027-01-03")
    #expect(week.next.previous == week)
    #expect(week.previous < week)
}

/// The clocks change on 8 March and 1 November 2026 in New York, both Sundays.
@Test func aWeekKeepsItsSevenDaysWhenTheClocksChange() {
    for key in ["2026-03-08", "2026-11-01"] {
        let week = MealWeek(containing: day(key))
        #expect(week.start.key == key)
        #expect(Set(week.days).count == 7)
        #expect(week.days.map { MealDay($0.date(in: calendar()), in: calendar()) } == week.days)
        #expect(week.start.days(until: week.next.start) == 7)
    }
}

@Test func daysAreCounted() {
    #expect(day("2026-12-30").days(until: day("2027-01-02")) == 3)
    #expect(day("2027-01-02").days(until: day("2026-12-30")) == -3)
    #expect(day("2026-02-01").days(until: day("2027-02-01")) == 365)
}

/// The arithmetic agrees with the calendar on every day, leap years and the
/// centuries that aren't them included.
@Test func countingDaysAgreesWithTheCalendar() {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = .gmt
    let start = day("1896-02-27")
    let first = start.date(in: utc)
    for offset in 0..<(305 * 365) {
        let date = first.addingTimeInterval(Double(offset) * 86_400)
        let expected = MealDay(date, in: utc)
        let counted = start.adding(days: offset)
        guard counted == expected, start.days(until: expected) == offset, expected.adding(days: -offset) == start,
              counted.weekday == utc.component(.weekday, from: date)
        else {
            Issue.record("\(counted.key) should be \(expected.key)")
            return
        }
    }
}
