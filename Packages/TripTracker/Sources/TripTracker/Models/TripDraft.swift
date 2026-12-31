import Core
import CoreData
import Foundation

/// The trip editor's working copy: a new trip's defaults, a saved trip, or a
/// trip idea about to be planned.
struct TripDraft: Equatable {
    var title = ""
    var destination = ""
    var latitude: Double?
    var longitude: Double?
    var startDate: Date
    var endDate: Date
    var notes = ""

    /// A new trip: four days from today.
    init(asOf now: Date = .now, calendar: Calendar = .current) {
        startDate = calendar.startOfDay(for: now)
        endDate = calendar.date(byAdding: .day, value: 3, to: startDate) ?? startDate
    }

    init(_ trip: SharedTrip) {
        title = trip.title
        destination = trip.destination
        latitude = trip.latitude
        longitude = trip.longitude
        startDate = trip.startDate
        endDate = trip.endDate
        notes = trip.notes
    }

    /// An idea, on dates to suit its length. A trip has no link of its own, so
    /// the idea's goes under its notes rather than away with the idea.
    init(planning wish: SharedTripWish, asOf now: Date = .now, calendar: Calendar = .current) {
        let dates = wish.length.defaultDates(asOf: now, calendar: calendar)
        title = wish.title
        destination = wish.destination
        latitude = wish.latitude
        longitude = wish.longitude
        startDate = dates.start
        endDate = dates.end
        notes = [wish.notes, wish.link].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Writes the draft to `trip`, or to a new one, and saves. `wish` is the
    /// idea the trip was planned from: it goes in that same save, so there's
    /// never a moment with both, or with neither.
    @MainActor
    @discardableResult
    func save(
        to trip: SharedTrip?,
        in context: NSManagedObjectContext,
        reschedule: ItineraryReschedule? = nil,
        overflow: ItineraryReschedule.Overflow = .nearestDay,
        removing wish: SharedTripWish? = nil,
        calendar: Calendar = .current
    ) -> SharedTrip {
        let target = trip ?? SharedTrip(context: context, title: "", startDate: startDate, endDate: endDate, calendar: calendar)
        target.title = title.trimmingCharacters(in: .whitespaces)
        target.destination = destination
        target.latitude = latitude
        target.longitude = longitude
        target.startDate = calendar.startOfDay(for: startDate)
        target.endDate = calendar.startOfDay(for: max(startDate, endDate))
        target.notes = notes
        reschedule?.apply(to: target, overflow: overflow)
        target.clampPlanToDates()
        if let wish, !wish.isGone { context.delete(wish) }
        try? context.saveIfNeeded()
        return target
    }
}
