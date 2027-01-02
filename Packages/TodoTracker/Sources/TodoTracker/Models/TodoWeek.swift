import Foundation

/// Seven days in a row, starting on the reader's own first day of the week.
public struct TodoWeek: Hashable, Sendable {
    public let start: TodoDay

    public init(containing day: TodoDay, calendar: Calendar = .current) {
        let daysIn = (day.weekday - calendar.firstWeekday + 7) % 7
        start = day.adding(days: -daysIn)
    }

    private init(start: TodoDay) {
        self.start = start
    }

    public var days: [TodoDay] { (0..<7).map { start.adding(days: $0) } }
    public var next: TodoWeek { TodoWeek(start: start.adding(days: 7)) }
    public var previous: TodoWeek { TodoWeek(start: start.adding(days: -7)) }

    public func contains(_ day: TodoDay) -> Bool {
        day >= start && day < start.adding(days: 7)
    }
}

/// A day in words, in the reader's own language and calendar.
enum TodoDayText {
    /// "Monday".
    static func weekday(_ day: TodoDay, calendar: Calendar = .current, locale: Locale = .current) -> String {
        day.date(in: calendar).formatted(style(calendar, locale).weekday(.wide))
    }

    /// "M", for a strip of days.
    static func letter(_ day: TodoDay, calendar: Calendar = .current, locale: Locale = .current) -> String {
        day.date(in: calendar).formatted(style(calendar, locale).weekday(.narrow))
    }

    /// "21".
    static func number(_ day: TodoDay, calendar: Calendar = .current, locale: Locale = .current) -> String {
        day.date(in: calendar).formatted(style(calendar, locale).day())
    }

    /// "21 Dec".
    static func date(_ day: TodoDay, calendar: Calendar = .current, locale: Locale = .current) -> String {
        day.date(in: calendar).formatted(style(calendar, locale).day().month(.abbreviated))
    }

    /// "Mon 21 Dec".
    static func short(_ day: TodoDay, calendar: Calendar = .current, locale: Locale = .current) -> String {
        day.date(in: calendar).formatted(style(calendar, locale).weekday(.abbreviated).day().month(.abbreviated))
    }

    /// "21 – 27 Dec 2026".
    static func range(_ week: TodoWeek, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .day().month(.abbreviated).year()
        return (week.start.date(in: calendar)..<week.start.adding(days: 6).date(in: calendar)).formatted(style)
    }

    private static func style(_ calendar: Calendar, _ locale: Locale) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }
}
