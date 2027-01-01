import Foundation

/// How long a trip idea would take. Stored as its raw value; one this build
/// doesn't know reads as a weekend.
public enum TripLength: String, CaseIterable, Identifiable, Sendable {
    case quick
    case weekend
    case long

    public var id: String { rawValue }

    /// The editor's choice of one.
    public var displayName: String {
        switch self {
        case .quick: "Quick"
        case .weekend: "Weekend"
        case .long: "Long"
        }
    }

    public var groupName: String { "\(displayName) Trips" }

    /// What stands in for the names while a group has none.
    var hint: String {
        switch self {
        case .quick: "There and back in a day"
        case .weekend: "Friday to Sunday"
        case .long: "A week or more"
        }
    }

    public var symbolName: String {
        switch self {
        case .quick: "sun.max"
        case .weekend: "calendar"
        case .long: "globe"
        }
    }

    /// The dates planning one starts from: the coming Saturday, the coming
    /// Friday to Sunday, or a week from the coming Saturday. Never today, which
    /// would put the new trip straight under In Progress.
    public func defaultDates(asOf now: Date = .now, calendar: Calendar = .current) -> TripDates {
        let friday = 6, saturday = 7
        let (weekday, days) = switch self {
        case .quick: (saturday, 1)
        case .weekend: (friday, 3)
        case .long: (saturday, 7)
        }
        let today = calendar.startOfDay(for: now)
        let ahead = (weekday - calendar.component(.weekday, from: today) + 6) % 7 + 1
        let start = calendar.date(byAdding: .day, value: ahead, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: days - 1, to: start) ?? start
        return TripDates(start: start, end: end, calendar: calendar)
    }
}
