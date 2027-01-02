import Core
import Foundation

/// What an order says about itself, worked out once for the home tile, the
/// list and its own page.
@MainActor
struct OrderFacts {
    let parcel: Parcel
    var now: Date = .now
    var calendar: Calendar = .current

    var name: String { parcel.name.isEmpty ? parcel.trackingNumber : parcel.name }

    /// The estimate, unless its day has gone by: then it's no longer when
    /// it's coming.
    var due: Date? {
        parcel.estimatedDelivery.flatMap { $0 >= calendar.startOfDay(for: now) ? $0 : nil }
    }

    /// "Today", "Thursday", "12 Jan"; empty when nobody knows.
    var dueText: String { due.map { Self.shortDay($0, asOf: now, calendar: calendar) } ?? "" }

    var status: String {
        switch parcel.status {
        case .exception: "Needs a look"
        case .unknown: "No news yet"
        default: parcel.status.displayName
        }
    }

    var progress: LookProgress { LookProgress(done: parcel.status.stage, total: 4) }

    /// Who has it, and whether its status is set by hand: "UPS · Set by hand".
    var carrier: String {
        parcel.isManual ? "\(parcel.carrier.displayName) · Set by hand" : parcel.carrier.displayName
    }

    /// The day it arrived, from its own history.
    var arrived: Date? { parcel.status == .delivered ? parcel.orderedEvents.first?.occurredAt : nil }

    var arrivedText: String { arrived.map { TileDay.name($0, asOf: now, calendar: calendar) } ?? "" }

    /// The ones still coming, the nearest first.
    static func coming(_ parcels: [Parcel], asOf now: Date = .now, calendar: Calendar = .current) -> [Parcel] {
        func due(_ parcel: Parcel) -> Date {
            OrderFacts(parcel: parcel, now: now, calendar: calendar).due ?? .distantFuture
        }
        return parcels.filter { !$0.status.isSettled }.sorted {
            (due($0), $1.status.stage, $0.addedAt) < (due($1), $0.status.stage, $1.addedAt)
        }
    }

    /// A whole month name doesn't fit beside an order's.
    static func shortDay(_ date: Date, asOf now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        guard abs(days) > 6 else { return TileDay.name(date, asOf: now, calendar: calendar) }
        return date.formatted(Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated))
    }
}
