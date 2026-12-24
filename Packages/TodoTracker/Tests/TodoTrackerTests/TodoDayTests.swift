import Foundation
import Testing
@testable import TodoTracker

func calendar(_ zone: String = "America/New_York", firstWeekday: Int = 1, _ identifier: Calendar.Identifier = .gregorian) -> Calendar {
    var calendar = Calendar(identifier: identifier)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.firstWeekday = firstWeekday
    return calendar
}

func day(_ key: String) -> TodoDay { TodoDay(key: key)! }

@Test func aDayReadsBackFromItsKey() {
    for key in ["2026-12-24", "2027-01-01", "2028-02-29", "0987-06-05"] {
        #expect(TodoDay(key: key)?.key == key)
    }
}

@Test func onlyARealDayInTheOneFormatIsRead() {
    for key in ["", "2026-12", "2026-02-30", "2027-02-29", "2026-13-01", "2026-00-10", "2026-1-1", "2026/12/24",
                "24-12-2026", "2026-12-24T00", " 2026-12-24", "٢٠٢٦-١٢-٢٤", "0000-01-01", "tomorrow"] {
        #expect(TodoDay(key: key) == nil, "\(key)")
    }
}

@Test func aDayStaysItselfInEveryTimeZone() {
    for zone in ["Pacific/Kiritimati", "Asia/Tokyo", "Europe/London", "America/New_York", "Pacific/Pago_Pago"] {
        let calendar = calendar(zone)
        #expect(TodoDay(day("2026-12-21").date(in: calendar), in: calendar) == day("2026-12-21"), "\(zone)")
    }
}

@Test func oneMomentIsADifferentDayFurtherWest() {
    // 02:00 on the 21st in New York.
    let moment = Date(timeIntervalSince1970: 1_797_836_400)
    #expect(TodoDay(moment, in: calendar("America/New_York")).key == "2026-12-21")
    #expect(TodoDay(moment, in: calendar("America/Los_Angeles")).key == "2026-12-20")
}

/// In Beirut the clocks go forward at midnight: 29 March 2026 starts at 01:00.
@Test func aDayWithNoMidnightIsStillThatDay() {
    let beirut = calendar("Asia/Beirut")
    #expect(TodoDay(day("2026-03-29").date(in: beirut), in: beirut) == day("2026-03-29"))
}

@Test func daysAreCountedAcrossMonthsYearsAndClockChanges() {
    #expect(day("2026-12-31").adding(days: 1) == day("2027-01-01"))
    #expect(day("2027-01-01").adding(days: -1) == day("2026-12-31"))
    #expect(day("2028-02-28").adding(days: 1) == day("2028-02-29"))
    #expect(day("2026-03-07").adding(days: 365) == day("2027-03-07"))
    #expect(day("2026-12-31") < day("2027-01-01"))
    #expect(day("2026-02-10") < day("2026-10-02"))
    #expect(day("2026-12-24").weekday == 5, "A Thursday")
}

/// The key is what two people share; the calendar and digits on screen aren't.
@Test func anotherCalendarAndItsDigitsWriteTheSameKey() {
    let moment = day("2026-12-24").date(in: calendar("Asia/Riyadh"))
    for identifier in [Calendar.Identifier.islamicUmmAlQura, .buddhist, .japanese, .hebrew, .persian] {
        var other = calendar("Asia/Riyadh", identifier)
        other.locale = Locale(identifier: "ar_SA@numbers=arab")
        let today = TodoDay(moment, in: other)
        #expect(today.key == "2026-12-24", "\(identifier)")
        #expect(today.date(in: other) == moment)
        #expect(TodoWeek(containing: today, calendar: other).contains(today))
    }
    // While what's read is in their own.
    let arabic = TodoDayText.date(day("2026-12-24"), calendar: calendar("Asia/Riyadh"), locale: Locale(identifier: "ar_EG@numbers=arab"))
    #expect(arabic.contains("٢٤"))
}

@Test func aWeekStartsOnTheReadersOwnFirstDay() {
    let sunday = TodoWeek(containing: day("2026-12-24"), calendar: calendar(firstWeekday: 1))
    #expect(sunday.days.map(\.key) == ["2026-12-20", "2026-12-21", "2026-12-22", "2026-12-23", "2026-12-24", "2026-12-25", "2026-12-26"])

    let monday = TodoWeek(containing: day("2026-12-24"), calendar: calendar(firstWeekday: 2))
    #expect(monday.start.key == "2026-12-21")
    #expect(TodoWeek(containing: day("2026-12-27"), calendar: calendar(firstWeekday: 2)) == monday, "Sunday ends it")
    #expect(TodoWeek(containing: day("2026-12-20"), calendar: calendar(firstWeekday: 2)) == monday.previous)
}

@Test func aWeekRunsAcrossNewYear() {
    let week = TodoWeek(containing: day("2027-01-01"), calendar: calendar(firstWeekday: 2))
    #expect(week.start.key == "2026-12-28")
    #expect(week.days.last?.key == "2027-01-03")
    #expect(week.contains(day("2026-12-31")) && week.contains(day("2027-01-03")))
    #expect(!week.contains(day("2026-12-27")) && !week.contains(day("2027-01-04")))
    #expect(week.next.start.key == "2027-01-04")
    #expect(week.next.previous == week)
}

@Test func daysAreNamedInTheReadersLanguage() {
    let british = Locale(identifier: "en_GB")
    #expect(TodoDayText.weekday(day("2026-12-21"), calendar: calendar(), locale: british) == "Monday")
    #expect(TodoDayText.weekday(day("2026-12-21"), calendar: calendar("Pacific/Pago_Pago"), locale: british) == "Monday")
    let short = TodoDayText.short(day("2026-12-21"), calendar: calendar(), locale: british)
    #expect(short.contains("Mon") && short.contains("21 Dec"))
    let range = TodoDayText.range(TodoWeek(containing: day("2026-12-24"), calendar: calendar(firstWeekday: 2)), calendar: calendar(), locale: british)
    #expect(range.contains("21") && range.contains("27 Dec 2026"))
}
