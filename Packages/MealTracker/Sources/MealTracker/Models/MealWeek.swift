import Core
import Foundation

/// Seven days, always Sunday to Saturday.
///
/// Not the reader's own first day of the week, as To-Do has it: a plan is
/// shared, and "next week" has to be the same seven days for everyone in it.
public struct MealWeek: Hashable, Comparable, Sendable, Identifiable {
    public let start: MealDay

    public var id: String { start.key }

    public init(containing day: MealDay) {
        start = day.adding(days: 1 - day.weekday)
    }

    public var days: [MealDay] { (0..<7).map { start.adding(days: $0) } }
    public var next: MealWeek { MealWeek(containing: start.adding(days: 7)) }
    public var previous: MealWeek { MealWeek(containing: start.adding(days: -7)) }

    public func contains(_ day: MealDay) -> Bool {
        day >= start && day < start.adding(days: 7)
    }

    public static func < (lhs: MealWeek, rhs: MealWeek) -> Bool { lhs.start < rhs.start }
}

/// A day in words, in the reader's own language and calendar.
enum MealDayText {
    /// "Monday".
    static func weekday(_ day: MealDay, calendar: Calendar = .current, locale: Locale = .current) -> String {
        day.date(in: calendar).formatted(style(calendar, locale).weekday(.wide))
    }

    /// "21 Dec".
    static func date(_ day: MealDay, calendar: Calendar = .current, locale: Locale = .current) -> String {
        day.date(in: calendar).formatted(style(calendar, locale).day().month(.abbreviated))
    }

    /// "Mon 21 Dec".
    static func short(_ day: MealDay, calendar: Calendar = .current, locale: Locale = .current) -> String {
        day.date(in: calendar).formatted(style(calendar, locale).weekday(.abbreviated).day().month(.abbreviated))
    }

    /// "Mon 21 Dec 2026".
    static func full(_ day: MealDay, calendar: Calendar = .current, locale: Locale = .current) -> String {
        day.date(in: calendar).formatted(style(calendar, locale).weekday(.abbreviated).day().month(.abbreviated).year())
    }

    /// "Today at 8:00 PM", "Was due today at 3:30 PM".
    static func due(_ date: Date, asOf now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let (day, today) = (MealDay(date, in: calendar), MealDay(now, in: calendar))
        let name = switch today.days(until: day) {
        case -1: "yesterday"
        case 0: "today"
        case 1: "tomorrow"
        default: short(day, calendar: calendar, locale: locale)
        }
        let text = "\(name) at \(ClockTime.text(ClockTime.minute(of: date, calendar: calendar), calendar: calendar, locale: locale))"
        return date <= now ? "Was due \(text)" : text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "20 – 26 Dec 2026".
    static func range(_ week: MealWeek, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .day().month(.abbreviated).year()
        return (week.start.date(in: calendar)..<week.start.adding(days: 6).date(in: calendar)).formatted(style)
    }

    private static func style(_ calendar: Calendar, _ locale: Locale) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }
}
