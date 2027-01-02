import Core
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
        var slotName = ""
        var time: Int?
        /// Copies, for a tick on last week's to have nothing to do with.
        var prep: [PrepStep] = []
    }

    /// What copying into `week` would add. Never into a day that's gone: filled
    /// in on a Wednesday, Sunday's lunch would be in Past Weeks as something
    /// they'd eaten. A slot last week left undecided is still undecided, so
    /// there's nothing to copy.
    static func plan(into week: MealWeek, meals: [PlannedMeal], roster: MealRoster, today: MealDay) -> [Copy] {
        let source = week.previous
        return week.days.filter { $0 >= today }.flatMap { day in
            let previous = day.adding(days: -7)
            assert(source.contains(previous))
            // An extra keeps the key it had last week, which is how a second
            // copy knows it's there. One somebody has written in meanwhile,
            // the same snack under the same name, is there too.
            let extras = Set(meals.filter { $0.day == previous && $0.slot == .extra }.map(\.ref)).sorted { $0.id < $1.id }
            return (MealSlot.daily.map { MealSlotRef(day: previous, slot: $0) } + extras).flatMap { from -> [Copy] in
                let ref = MealSlotRef(day: day, slot: from.slot, key: from.key)
                guard !meals.contains(where: { $0.ref == ref }), from.slot != .extra || !hasSame(as: from, on: day, meals) else { return [] }
                var copies: [Copy] = []
                for meal in meals.filter({ $0.ref == from }).sorted(by: PlannedMeal.isOrdered) {
                    // Someone who has left the household isn't planned for.
                    let eaters = meal.eaters.filter { roster.position(of: $0) != nil }
                    guard meal.state != .undecided, eaters.isEmpty == meal.eaters.isEmpty else { continue }
                    // The same meal written by two devices is copied once.
                    guard !copies.contains(where: { $0.title == meal.title && $0.state == meal.state && $0.eaters == eaters }) else { continue }
                    copies.append(Copy(
                        ref: ref,
                        title: meal.title,
                        state: meal.state,
                        eaters: eaters,
                        notes: meal.notes,
                        sortOrder: meal.sortOrder,
                        slotName: meal.slotName,
                        time: meal.time,
                        prep: meal.prep.map { $0.copied() }
                    ))
                }
                return copies
            }
        }
    }

    private static func hasSame(as from: MealSlotRef, on day: MealDay, _ meals: [PlannedMeal]) -> Bool {
        func said(_ meals: [PlannedMeal]) -> Set<String> { Set(meals.map { MealText.folded("\($0.slotName): \($0.title)") }) }
        let wanted = said(meals.filter { $0.ref == from })
        return Dictionary(grouping: meals.filter { $0.day == day && $0.slot == .extra }, by: \.ref).values.contains { said($0) == wanted }
    }
}
