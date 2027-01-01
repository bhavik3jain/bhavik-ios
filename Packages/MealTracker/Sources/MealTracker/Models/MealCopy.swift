import Foundation

/// Copy Last Week: the week before's meals, into the slots with nothing in
/// them yet.
enum MealCopy {
    struct Copy: Equatable {
        let ref: MealSlotRef
        let title: String
        let state: MealState
        let eaters: [MealEater]
        let notes: String
        let sortOrder: Double
    }

    /// What copying into `week` would add. Never into a day that's gone: filled
    /// in on a Wednesday, Sunday's lunch would be in Past Weeks as something
    /// they'd eaten. A slot last week left undecided is still undecided, so
    /// there's nothing to copy.
    static func plan(into week: MealWeek, meals: [PlannedMeal], roster: MealRoster, today: MealDay) -> [Copy] {
        let source = week.previous
        return week.days.filter { $0 >= today }.flatMap { day in
            MealSlot.allCases.flatMap { slot -> [Copy] in
                guard !meals.contains(where: { $0.day == day && $0.slot == slot }) else { return [] }
                let previous = day.adding(days: -7)
                assert(source.contains(previous))
                var copies: [Copy] = []
                for meal in meals.filter({ $0.day == previous && $0.slot == slot }).sorted(by: PlannedMeal.isOrdered) {
                    // Someone who has left the household isn't planned for.
                    let eaters = meal.eaters.filter { roster.position(of: $0) != nil }
                    guard meal.state != .undecided, eaters.isEmpty == meal.eaters.isEmpty else { continue }
                    // The same meal written by two devices is copied once.
                    guard !copies.contains(where: { $0.title == meal.title && $0.state == meal.state && $0.eaters == eaters }) else { continue }
                    copies.append(Copy(
                        ref: MealSlotRef(day: day, slot: slot),
                        title: meal.title,
                        state: meal.state,
                        eaters: eaters,
                        notes: meal.notes,
                        sortOrder: meal.sortOrder
                    ))
                }
                return copies
            }
        }
    }
}
