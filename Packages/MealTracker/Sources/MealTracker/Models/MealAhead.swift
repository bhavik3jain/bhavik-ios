import Core
import Foundation

/// What's still to be eaten today, and tomorrow: what the home tile and the
/// phone's week both lead with.
struct MealAhead: Equatable {
    /// A meal stays the next one for an hour after it starts.
    static let stays = 60

    let today: MealDay
    /// The planned ones, soonest first.
    let coming: [MealSlotPlan]
    /// Tonight's, when nothing is planned for it or before it: that's the
    /// thing to do.
    let openDinner: MealSlotPlan?

    init(_ meals: [PlannedMeal], roster: MealRoster, times: MealTimes = MealTimes(), asOf now: Date, calendar: Calendar = .current) {
        let today = MealDay(now, in: calendar)
        let minute = ClockTime.minute(of: now, calendar: calendar)
        func board(_ day: MealDay) -> MealBoard.Day {
            MealBoard.Day(day: day, today: today, meals: meals.filter { $0.day == day }, roster: roster, times: times)
        }
        // An extra with no time could be any time, so it's there all day.
        let left = board(today).slots.filter { ($0.minute(in: times) ?? .max - Self.stays) + Self.stays > minute }
        let planned = left.filter(\.hasPlannedMeal)
        self.today = today
        openDinner = planned.isEmpty ? left.first { $0.slot == .dinner && $0.isEmpty } : nil
        coming = planned + board(today.adding(days: 1)).slots.filter(\.hasPlannedMeal)
    }

    /// "Tonight", "Lunch", "Tomorrow’s breakfast".
    func when(_ plan: MealSlotPlan) -> String {
        guard plan.day == today else { return plan.slot == .dinner ? "Tomorrow" : "Tomorrow’s \(plan.titleInSentence)" }
        return plan.slot == .dinner ? "Tonight" : plan.title
    }

    /// "For Ana", when it's not for everyone.
    static func eaters(_ line: MealSlotPlan.Line) -> String {
        line.isForTheRest ? "" : line.label.map { "For \($0)" } ?? ""
    }
}

extension MealBoard {
    /// The days in the order the phone shows them. This week starts today,
    /// with the days gone by after it: opened on a Friday, the list began with
    /// Monday's breakfast.
    var fromToday: (ahead: [Day], earlier: [Day]) {
        guard days.contains(where: \.isToday) else { return (days, []) }
        return (days.filter { !$0.isPast }, days.filter(\.isPast))
    }
}
