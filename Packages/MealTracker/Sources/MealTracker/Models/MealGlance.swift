import Core
import CoreData
import Foundation

/// Meals from outside the module: the home row's line, the long-press peek,
/// and the Mac Overview's card.
struct MealGlance: Equatable {
    let hasAny: Bool
    /// Today's, for when there is one: a household that doesn't plan
    /// breakfast isn't told so every morning.
    let breakfast: MealSlotPlan
    let lunch: MealSlotPlan
    let dinner: MealSlotPlan
    /// Today's others, in the order of the day.
    let extras: [MealSlotPlan]
    let tomorrow: MealSlotPlan
    /// Of this week's seven dinners, how many have been settled: a meal, or
    /// not at home.
    let settledDinners: Int
    /// In a shared household nothing has arrived from: not the same as
    /// nothing being planned.
    private(set) var isWaiting = false

    init(_ meals: [PlannedMeal], roster: MealRoster, hasAny: Bool? = nil, asOf now: Date = .now, calendar: Calendar = .current) {
        let today = MealDay(now, in: calendar)
        func plan(_ day: MealDay, _ slot: MealSlot) -> MealSlotPlan {
            MealSlotPlan(day: day, slot: slot, meals: meals, roster: roster)
        }
        self.hasAny = hasAny ?? !meals.isEmpty
        let day = MealBoard.Day(day: today, today: today, meals: meals.filter { $0.day == today }, roster: roster, times: MealTimes())
        (breakfast, lunch, dinner, extras) = (day.breakfast, day.lunch, day.dinner, day.extras)
        tomorrow = plan(today.adding(days: 1), .dinner)
        settledDinners = MealWeek(containing: today).days.count { day in
            plan(day, .dinner).lines.contains { $0.state != .undecided }
        }
    }

    /// The same household the module shows: with a plan of their own left out
    /// of the week, its dinner was still tonight's on the home screen.
    @MainActor
    init(_ entries: [SharedMealEntry], container: NSPersistentCloudKitContainer?, asOf now: Date = .now, calendar: Calendar = .current) {
        let household: MealHousehold
        if let container {
            household = MealHousehold(in: container.viewContext, container: container)
        } else {
            household = MealHousehold(Set(entries.filter { !$0.isGone }.compactMap(\.planner)), container: nil)
        }
        let people = household.visible.flatMap { $0.people ?? [] }.compactMap(MealPerson.init)
        let current = CurrentMeals(entries, in: household, asOf: now, calendar: calendar)
        self.init(current.meals, roster: MealRoster(people), hasAny: current.hasAny, asOf: now, calendar: calendar)
        isWaiting = !current.hasAny && household.choice.isWaiting
    }

    /// "Tonight: Pasta".
    var homeDetail: String {
        guard hasAny else { return isWaiting ? "No shared meals yet" : "Plan the week's meals" }
        guard let line = dinner.headline else { return "Tonight isn't planned" }
        switch line.state {
        case .planned:
            // Only somebody's exception is planned: say whose.
            guard !line.isForTheRest, let label = line.label else { return "Tonight: \(line.title)" }
            return "Tonight: \(line.title) for \(label)"
        case .notNeeded: return "Tonight: not at home"
        case .undecided: return "Tonight: not decided"
        }
    }
}

/// The household's meals from this week on, and whether there are any at all.
/// The home screen works its tile out again on every change, and the widget a
/// week of days at once: reading every meal ever planned took 60 ms a time with
/// four years of them.
@MainActor
struct CurrentMeals {
    let meals: [PlannedMeal]
    let hasAny: Bool

    init(_ entries: [SharedMealEntry], in household: MealHousehold, asOf now: Date, calendar: Calendar = .current) {
        let today = MealDay(now, in: calendar)
        // Yesterday's too, when the week starts today. String keys sort as days do.
        let from = min(MealWeek(containing: today).days.first?.key ?? today.key, today.adding(days: -1).key)
        meals = entries.filter { !$0.isGone && $0.dayKey >= from && household.shows($0.planner) }.compactMap(PlannedMeal.init)
        hasAny = !meals.isEmpty || entries.contains { household.shows($0.planner) && PlannedMeal($0) != nil }
    }
}

extension MealSlotPlan {
    /// The slot in a few words, for a place that has none of its own to say
    /// there's nothing.
    var summary: String { isEmpty ? "Not planned" : sentence }
}
