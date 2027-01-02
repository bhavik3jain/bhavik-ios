import Core
import Foundation
import Testing
@testable import MealTracker

private let cal = {
    var calendar = calendar()
    calendar.locale = Locale(identifier: "en_US")
    return calendar
}()

private func at(_ hour: Int, _ minute: Int = 0, on key: String = "2026-12-24") -> Date {
    cal.date(bySettingHour: hour, minute: minute, second: 0, of: day(key).date(in: cal))!
}

private func tile(_ meals: [PlannedMeal], prep: [MealPrepTask] = [], isWaiting: Bool = false, at now: Date) -> HomeTile {
    MealTile.make(meals, roster: household, prep: prep, isWaiting: isWaiting, asOf: now, calendar: cal)
}

private func prep(for meal: PlannedMeal, due: Date) -> MealPrepTask {
    MealPrepTask(keys: ["k"], step: PrepStep(.soak, "Soak beans", .before(minutes: 60)), mealID: meal.id, ref: meal.ref, slotTitle: "Dinner", mealTitle: meal.title, eaters: nil, due: due, mealAt: nil)
}

private let toast = meal("Toast", "2026-12-24", .breakfast)
private let orzo = meal("Lemon orzo", "2026-12-24")
private let tacos = meal("Mushroom tacos", "2026-12-25")

@Test func theNextMealLeadsAndTheOneAfterFollows() {
    let morning = tile([toast, orzo, tacos], at: at(7))
    #expect(morning.top.eyebrow == "Breakfast")
    #expect(morning.top.title == "Toast")
    #expect(morning.fact == "Toast")
    let evening = tile([toast, orzo, tacos], at: at(17))
    #expect(evening.top.eyebrow == "Tonight")
    #expect(evening.top.detail == .rows([.init("Tomorrow", "Mushroom tacos", emphasizesValue: true)]))
    #expect(evening.fact == "Lemon orzo tonight")
    #expect(tile([orzo, tacos], at: at(19)).top.title == "Lemon orzo", "Still tonight's while it's being eaten")
    #expect(tile([orzo, tacos], at: at(20)).top.title == "Mushroom tacos")
}

@Test func whatToPrepComesBeforeTheMealAfter() {
    let step = prep(for: orzo, due: at(15))
    let early = tile([orzo, tacos], prep: [step], at: at(13))
    guard case .rows(let rows) = early.top.detail else { Issue.record("No rows"); return }
    #expect(rows.count == 2)
    #expect(rows[0].title == step.step.title)
    #expect(rows[0].value.hasPrefix("by 3"))
    #expect(!rows[0].isLate)
    guard case .rows(let late) = tile([orzo, tacos], prep: [step], at: at(16)).small.detail else { Issue.record("No rows"); return }
    #expect(late == [.init("Prep now", step.step.title, isLate: true)])
}

@Test func nothingPlannedTonightAsksForDinner() {
    let quiet = tile([toast], at: at(17))
    #expect(quiet.state == .quiet)
    #expect(quiet.top.eyebrow == "Tonight")
    #expect(quiet.top.detail == .button("Plan dinner", .add()))
}

@Test func nothingAtAllSaysWhatMealsIsFor() {
    #expect(tile([], at: at(12)).state == .unused)
    #expect(tile([], isWaiting: true, at: at(12)).small.title == "No shared meals yet", "Theirs haven't arrived: planning one would start a second household")
}

@Test @MainActor func onlyThisWeekOnIsReadButOldMealsStillCountAsSome() {
    let desk = makeDesk()
    let planner = SharedMealPlanner(context: desk.context, name: "Home")
    func add(_ title: String, _ key: String) {
        SharedMealEntry(day: day(key), slot: .dinner, planner: planner).title = title
    }
    let now = at(12, on: "2026-12-24")
    func current() -> CurrentMeals {
        let entries = (try? desk.context.fetch(SharedMealEntry.fetchRequest())) ?? []
        return CurrentMeals(entries, in: MealHousehold(in: desk.context, container: desk.container), asOf: now, calendar: cal)
    }
    #expect(!current().hasAny)
    add("Old soup", "2024-03-02")
    #expect(current().meals.isEmpty)
    #expect(current().hasAny, "Somebody with a year of meals isn't new here")
    add("Monday stew", "2026-12-21")
    add("Lemon orzo", "2026-12-24")
    add("Mushroom tacos", "2027-01-02")
    #expect(Set(current().meals.map(\.title)) == ["Monday stew", "Lemon orzo", "Mushroom tacos"])
    #expect(MealTile.make([], roster: household, hasAny: true, asOf: now, calendar: cal).state == .quiet)
}
