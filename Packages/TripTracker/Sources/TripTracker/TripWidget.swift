import Core
import Foundation

public extension TripTrackerModule {
    /// The Home Screen widget's lines: the day's plan during a trip, else
    /// what's coming up. Every timed stop and not "up next", which would be
    /// out of date by the afternoon.
    @MainActor
    static func widgetLines(trips: [SharedTrip], asOf now: Date) -> [WidgetLine] {
        let groups = TripGroups(trips, asOf: now)
        guard let current = groups.inProgress.first else {
            // The first one's countdown is the headline.
            return groups.upcoming.prefix(3).map { trip in
                WidgetLine(trip.title, value: TripOverview.toArrange(for: trip, asOf: now) ?? ItineraryFormat.dateRange(trip.dates))
            }
        }
        let plan = DayPlan(trip: current, dayIndex: current.dates.offset(of: now))
        guard !plan.isEmpty else { return [WidgetLine("Nothing planned for today")] }
        return plan.entries.filter { !$0.isDone }.prefix(3).map { entry in
            WidgetLine(entry.title, value: plan.start(of: entry).map(ItineraryFormat.time) ?? "")
        }
    }
}
