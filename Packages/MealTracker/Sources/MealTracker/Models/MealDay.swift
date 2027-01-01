import Foundation

/// A calendar day with no time and no time zone: 24 December 2026, wherever
/// you are when you look at it.
///
/// What a meal is planned for. Stored as `key`, a string, because a `Date` is
/// a moment: Monday's midnight in Boston is still Sunday in Seattle, so
/// Monday's dinner would have moved to Sunday for someone further west, or for
/// the same person after a flight. The same as To-Do's `TodoDay`, copied and
/// not shared because no feature package imports another.
///
/// Always a Gregorian day, whatever calendar the reader uses, so two people
/// with different calendars mean the same day by the same key. Only what's
/// shown on screen follows the reader's own calendar (`MealDayText`).
public struct MealDay: Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    private init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in `calendar`'s time zone.
    public init(_ date: Date, in calendar: Calendar = .current) {
        self.init(date, timeZone: calendar.timeZone)
    }

    private init(_ date: Date, timeZone: TimeZone) {
        let parts = Self.gregorian(timeZone).dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Reads "2026-12-24", and only that: nil for anything else, a day that
    /// doesn't exist (30 February) included.
    public init?(key: String) {
        let bytes = Array(key.utf8)
        guard bytes.count == 10, bytes[4] == UInt8(ascii: "-"), bytes[7] == UInt8(ascii: "-") else { return nil }
        func number(_ range: Range<Int>) -> Int? {
            bytes[range].reduce(Int?.some(0)) { total, byte in
                guard let total, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) else { return nil }
                return total * 10 + Int(byte - UInt8(ascii: "0"))
            }
        }
        guard let year = number(0..<4), let month = number(5..<7), let day = number(8..<10), year > 0 else { return nil }
        let candidate = MealDay(year: year, month: month, day: day)
        // The calendar turns 30 February into 2 March rather than refusing it.
        guard MealDay(candidate.noonUTC, timeZone: .gmt) == candidate else { return nil }
        self = candidate
    }

    /// "2026-12-24". ASCII digits whatever the locale: written with the
    /// reader's own, an Arabic phone's key couldn't be read anywhere else.
    public var key: String {
        String(format: "%04d-%02d-%02d", locale: Locale(identifier: "en_US_POSIX"), year, month, day)
    }

    /// The moment this day starts in `calendar`'s time zone, for showing it
    /// and for a date picker. Never for storing.
    public func date(in calendar: Calendar = .current) -> Date {
        let gregorian = Self.gregorian(calendar.timeZone)
        // Through noon, which every day has: where the clocks go forward at
        // midnight, that day has no 00:00.
        let noon = gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? noonUTC
        return gregorian.startOfDay(for: noon)
    }

    public func adding(days: Int) -> MealDay {
        MealDay(noonUTC.addingTimeInterval(TimeInterval(days) * 86_400), timeZone: .gmt)
    }

    /// How many days later `other` is; negative for one before.
    public func days(until other: MealDay) -> Int {
        Int((other.noonUTC.timeIntervalSince(noonUTC) / 86_400).rounded())
    }

    /// 1 for Sunday to 7 for Saturday, as `Calendar.firstWeekday` counts.
    public var weekday: Int { Self.gregorian(.gmt).component(.weekday, from: noonUTC) }

    public static func < (lhs: MealDay, rhs: MealDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// Days are counted in UTC, where every one is 24 hours long.
    private var noonUTC: Date {
        Self.gregorian(.gmt).date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    private static func gregorian(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
