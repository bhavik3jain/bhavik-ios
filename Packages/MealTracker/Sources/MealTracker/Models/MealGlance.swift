import Core
import CoreData
import Foundation

/// Meals from outside the module: the home row's line, the long-press peek,
/// and the Mac Overview's card.
struct MealGlance: Equatable {
    let hasAny: Bool
    let lunch: MealSlotPlan
    let dinner: MealSlotPlan
    let tomorrow: MealSlotPlan
    /// Of this week's seven dinners, how many have been settled: a meal, or
    /// not at home.
    let settledDinners: Int
    /// In a shared household nothing has arrived from: not the same as
    /// nothing being planned.
    private(set) var isWaiting = false

    init(_ meals: [PlannedMeal], roster: MealRoster, asOf now: Date = .now, calendar: Calendar = .current) {
        let today = MealDay(now, in: calendar)
        func plan(_ day: MealDay, _ slot: MealSlot) -> MealSlotPlan {
            MealSlotPlan(day: day, slot: slot, meals: meals, roster: roster)
        }
        hasAny = !meals.isEmpty
        lunch = plan(today, .lunch)
        dinner = plan(today, .dinner)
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
        let meals = entries.filter { !$0.isGone && household.shows($0.planner) }.compactMap(PlannedMeal.init)
        self.init(meals, roster: MealRoster(people), asOf: now, calendar: calendar)
        isWaiting = meals.isEmpty && household.choice.isWaiting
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

extension MealSlotPlan {
    /// The slot in a few words, for a place that has none of its own to say
    /// there's nothing.
    var summary: String { isEmpty ? "Not planned" : sentence }
}
