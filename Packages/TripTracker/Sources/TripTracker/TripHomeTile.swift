import Core
import CoreData
import SwiftUI

public extension TripTrackerModule {
    /// Trips on the home screen: the trip under way, or the next one.
    @MainActor
    static func homeTile(trips: [SharedTrip], wishes: [SharedTripWish], asOf now: Date) -> HomeTile {
        let groups = TripGroups(trips.filter { !$0.isGone }, asOf: now)
        if let trip = groups.inProgress.first ?? groups.upcoming.first { return homeTile(for: trip, asOf: now) }
        let ideas = wishes.count { !$0.isGone }
        let saved = ideas > 0 ? "\(counted(ideas, "trip idea")) saved" : ""
        guard !groups.isEmpty || ideas > 0 || trips.contains(where: { !$0.isGone }) else {
            return .prompt(.unused, name: "Trips", title: "No trips yet", message: "Flights, plans and bookings in one place", button: "Add a trip", fact: "No trips yet")
        }
        return .prompt(.quiet, name: "Trips", title: "No trips coming up", message: saved, smallMessage: saved, button: "Plan a trip", fact: saved.isEmpty ? "Nothing coming up" : saved)
    }

    /// One trip's tile, which the list of trips leads with too.
    @MainActor
    static func homeTile(for trip: SharedTrip, asOf now: Date) -> HomeTile {
        trip.dates.phase(asOf: now) == .upcoming ? upcoming(trip, asOf: now) : underWay(trip, asOf: now)
    }

    /// A new trip on its own, over whatever's on screen.
    @MainActor
    static func addView(context: NSManagedObjectContext, container: NSPersistentCloudKitContainer) -> some View {
        TripEditorView(trip: nil)
            .environment(\.managedObjectContext, context)
            .environment(\.tripPersistentContainer, container)
    }

    private static func underWay(_ trip: SharedTrip, asOf now: Date) -> HomeTile {
        let dates = trip.dates
        let day = dates.dayNumber(asOf: now) ?? 1
        let plan = DayPlan(trip: trip, dayIndex: day - 1)
        let next = plan.upNext(asOf: now)
        let nextTime = next.flatMap(plan.start).map { ItineraryFormat.time($0) } ?? ""
        // What follows it today; done and past ones are behind us.
        let rest = plan.entries
            .drop { $0.id != next?.id }
            .dropFirst()
            .filter { !$0.isDone }
            .prefix(1)
            .map { HomeTile.Row($0.title, plan.start(of: $0).map { ItineraryFormat.time($0) } ?? "") }
        let rows = (next.map { [HomeTile.Row($0.title, nextTime)] } ?? [HomeTile.Row(plan.isEmpty ? "Nothing planned today" : "That’s everything for today")]) + rest
        let progress = LookProgress(done: day, total: dates.dayCount)
        let dayText = "Day \(day) of \(dates.dayCount)"
        return HomeTile(
            top: .init(title: trip.title, subtitle: ItineraryFormat.dateRange(dates), figure: .init("\(day)", "of \(counted(dates.dayCount, "day"))"), detail: .rows(rows)),
            small: .init(
                eyebrow: "Trips",
                title: trip.title,
                subtitle: dayText,
                detail: .rows([.init(next == nil ? "Today" : nextTime.isEmpty ? "Up next" : "Next, \(nextTime)", rows[0].title)])
            ),
            wide: .init(
                title: trip.title,
                subtitle: next.map { nextTime.isEmpty ? "Next: \($0.title)" : "\(nextTime): \($0.title)" } ?? rows[0].title,
                figure: .init("Day \(day)"),
                detail: .progress(progress)
            ),
            fact: "\(trip.title), day \(day)"
        )
    }

    private static func upcoming(_ trip: SharedTrip, asOf now: Date) -> HomeTile {
        let dates = trip.dates
        let days = dates.daysUntilStart(asOf: now)
        let long = TileDay.long(dates.start, calendar: dates.calendar)
        let tasks = TripTaskBoard(trip.tasks ?? [])
        let arranged = tasks.isEmpty ? nil : LookProgress(done: tasks.done.count, total: tasks.done.count + tasks.open.count)
        let flight = TripOverview.nextFlight(in: trip, asOf: now).flatMap { flight -> HomeTile.Flight? in
            guard !flight.originCode.isEmpty, !flight.destinationCode.isEmpty else { return nil }
            return HomeTile.Flight(
                from: flight.originCode,
                departs: flight.departsAt.map { ItineraryFormat.time($0) } ?? "",
                to: flight.destinationCode,
                arrives: flight.arrivesAt.map { ItineraryFormat.time($0) } ?? ""
            )
        }
        let items = trip.items ?? []
        let plan = TripOverview.planProgress(dayIndices: items.map(\.dayIndex), flightCount: trip.flights?.count ?? 0, dayCount: dates.dayCount)
        let planned = LookProgress(done: plan.daysPlanned, total: plan.dayCount)
        let arrangedText = arranged.map { "\($0.done) of \($0.total) things arranged" }
        let plannedText = "\(plan.daysPlanned) of \(counted(plan.dayCount, "day")) planned"
        let figure = HomeTile.Figure(days < 1 ? "Today" : "\(days)", days < 1 ? "" : days == 1 ? "day to go" : "days to go")
        let detail: HomeTile.Detail = flight.map(HomeTile.Detail.flight)
            ?? .progress(arranged ?? planned, row: .init(arrangedText ?? plannedText, tasks.next(1).first?.title ?? ""))
        return HomeTile(
            top: .init(title: trip.title, subtitle: long, figure: figure, detail: detail),
            small: .init(
                eyebrow: "Trips",
                title: trip.title,
                subtitle: long,
                figure: .init(figure.value, days < 1 ? "" : days == 1 ? "day" : "days")
            ),
            wide: .init(
                title: trip.title,
                subtitle: arrangedText ?? plannedText,
                figure: .init(figure.value, days < 1 ? "" : days == 1 ? "day" : "days"),
                detail: .progress(arranged ?? planned)
            ),
            fact: "\(trip.title) \(TripOverview.countdown(days: days))"
        )
    }
}
