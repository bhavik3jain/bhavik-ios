import Core
import Foundation

/// One day of the plan as the phone lays it out: the stop that matters most on
/// the navy card, and everything else in the order it happens under it.
struct PlanPage {
    /// What the navy card's button does.
    enum LeadAction: Equatable {
        case directions
        case copyCode(String)

        static func of(_ entry: DayPlan.Entry) -> LeadAction? {
            switch entry {
            case .item(let item): TripDirections.canOpen(item) ? .directions : nil
            case .flight(let flight): flight.confirmationCode.isEmpty ? nil : .copyCode(flight.confirmationCode)
            }
        }
    }

    let plan: DayPlan
    /// What's up next today, or a coming day's first stop. None on a day that's
    /// over, or once today is done: nothing on it matters most any more.
    let lead: DayPlan.Entry?
    let timed: [DayPlan.Entry]
    /// Where the NOW line goes among `timed`.
    let nowIndex: Int?
    let anytime: [DayPlan.Entry]
    /// Circles to tick, once the trip has started. Before that there's nothing
    /// to tick off, and the row's menu still can.
    let hasTicks: Bool

    init(_ plan: DayPlan, asOf now: Date) {
        self.plan = plan
        let today = plan.dates.offset(of: now)
        let lead = plan.dayIndex > today ? plan.timed.first { !$0.isDone } : plan.upNext(asOf: now)
        self.lead = lead
        timed = plan.timed.filter { $0.id != lead?.id }
        anytime = plan.untimed.filter { $0.id != lead?.id }
        let before = plan.nowLineIndex(asOf: now).map { index in
            plan.timed.prefix(index).count { $0.id != lead?.id }
        }
        nowIndex = timed.isEmpty ? nil : before
        hasTicks = plan.dates.phase(asOf: now) != .upcoming
    }

    /// "Day 3 of 9 · 8 June · 2 of 4 done", under the day's name.
    static func subtitle(_ plan: DayPlan, asOf now: Date) -> String {
        let dates = plan.dates
        let date = dates.date(forDay: plan.dayIndex).formatted(.dateTime.day().month(.wide))
        var parts = ["Day \(plan.dayIndex + 1) of \(dates.dayCount)", date]
        if dates.offset(of: now) >= plan.dayIndex, plan.itemCount > 0 {
            parts.append("\(plan.doneCount) of \(plan.itemCount) done")
        }
        return parts.joined(separator: " · ")
    }
}

extension DayPlan.Entry {
    /// What's worth saying under its name, if anything.
    var detailLine: String {
        switch self {
        case .item(let item):
            return [item.detail, item.address].filter { !$0.isEmpty }.joined(separator: " · ")
        case .flight(let flight):
            var parts: [String] = []
            if let arrives = flight.arrivesAt { parts.append("Arrives \(ItineraryFormat.time(arrives))") }
            if !flight.seat.isEmpty { parts.append("Seat \(flight.seat)") }
            if !flight.confirmationCode.isEmpty { parts.append(flight.confirmationCode) }
            return parts.joined(separator: " · ")
        }
    }

    /// "1h 30m", or nothing for a stop with no set length.
    var lengthText: String {
        if case .item(let item) = self { ItineraryFormat.duration(minutes: item.durationMinutes) } else { "" }
    }
}

/// The phone's list of trips: the one under way, or the next, on the navy card
/// and the rest in rows.
struct TripsPage {
    let lead: SharedTrip?
    let inProgress: [SharedTrip]
    let upcoming: [SharedTrip]
    let finished: [SharedTrip]

    init(_ groups: TripGroups) {
        let lead = groups.inProgress.first ?? groups.upcoming.first
        self.lead = lead
        inProgress = groups.inProgress.filter { $0 != lead }
        upcoming = groups.upcoming.filter { $0 != lead }
        finished = groups.finished
    }

    /// "Day 3 of 9", "Tomorrow", "14 days", "2026", at the end of a trip's row.
    static func value(_ trip: SharedTrip, asOf now: Date) -> String {
        let dates = trip.dates
        switch dates.phase(asOf: now) {
        case .inProgress: return TripOverview.dayOfTrip(dates, asOf: now) ?? ""
        case .upcoming:
            let days = dates.daysUntilStart(asOf: now)
            return days == 1 ? "Tomorrow" : counted(days, "day")
        case .finished: return dates.start.formatted(.dateTime.year())
        }
    }
}
