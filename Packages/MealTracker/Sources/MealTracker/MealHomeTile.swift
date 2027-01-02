import Core
import CoreData
import SwiftUI

public extension MealTrackerModule {
    /// Meals on the home screen: the next meal, and the next thing to do for
    /// one.
    @MainActor
    static func homeTile(entries: [SharedMealEntry], container: NSPersistentCloudKitContainer, asOf now: Date) -> HomeTile {
        let context = container.viewContext
        let household = MealHousehold(in: context, container: container)
        let people = household.visible.flatMap { $0.people ?? [] }.compactMap(MealPerson.init)
        let current = CurrentMeals(entries, in: household, asOf: now)
        let ticked = MealPrepTicks.shared.ticked
        return MealTile.make(
            current.meals,
            roster: MealRoster(people),
            times: household.times,
            prep: MealPrepReminders.tasks(in: context, container: container, asOf: now).filter { !$0.isTicked(in: ticked) },
            hasAny: current.hasAny,
            isWaiting: !current.hasAny && household.choice.isWaiting,
            asOf: now
        )
    }

    /// Plans tonight's dinner, or tomorrow's once tonight's is over, on its
    /// own over whatever's on screen.
    @MainActor
    static func addView(context: NSManagedObjectContext, container: NSPersistentCloudKitContainer) -> some View {
        NextDinnerEditor()
            .environment(\.managedObjectContext, context)
            .environment(\.mealsPersistentContainer, container)
    }
}

enum MealTile {
    static func make(
        _ meals: [PlannedMeal],
        roster: MealRoster,
        times: MealTimes = MealTimes(),
        prep: [MealPrepTask] = [],
        hasAny: Bool? = nil,
        isWaiting: Bool = false,
        asOf now: Date,
        calendar: Calendar = .current
    ) -> HomeTile {
        guard hasAny ?? !meals.isEmpty else {
            guard !isWaiting else {
                return .prompt(.quiet, name: "Meals", title: "No shared meals yet", message: "They arrive when your household plans one", button: "Open Meals", shortButton: "Open", action: .open, fact: "No shared meals yet")
            }
            return .prompt(.unused, name: "Meals", title: "No meals yet", message: "The week’s meals, and what to prep for them", button: "Plan this week", shortButton: "Plan", action: .open, fact: "No meals yet")
        }
        let ahead = MealAhead(meals, roster: roster, times: times, asOf: now, calendar: calendar)
        let (today, coming) = (ahead.today, ahead.coming)
        let prepRow = prep.first.map { task in
            HomeTile.Row(task.step.title, by(task.due, asOf: now, calendar: calendar), isLate: task.due <= now)
        }

        // Dinner still open, and nothing before it: that's the thing to do.
        if ahead.openDinner != nil {
            var tile = HomeTile.prompt(.quiet, name: "Tonight", title: "Nothing planned", smallMessage: "", button: "Plan dinner", fact: "Nothing planned tonight")
            tile.wide.subtitle = prepRow.map { "\($0.title) \($0.value)" } ?? "Tonight"
            tile.top.subtitle = prepRow.map { "\($0.title) \($0.value)" } ?? ""
            return tile
        }
        guard let next = coming.first, let line = next.headline else {
            return .prompt(.quiet, name: "Meals", title: "Nothing planned", message: "For today or tomorrow", smallMessage: "For today or tomorrow", button: "Plan a dinner", shortButton: "Plan", fact: "Nothing planned")
        }
        let when = ahead.when(next)
        let eaters = MealAhead.eaters(line)
        let then = coming.dropFirst().first.flatMap { plan in
            plan.headline.map { HomeTile.Row(ahead.when(plan), $0.title, emphasizesValue: true) }
        }
        let rows = [prepRow, then].compactMap(\.self)
        // On a small tile the step is the news and its time the caption.
        let foot = prep.first.map { task in
            HomeTile.Row(task.due <= now ? "Prep now" : "Prep \(by(task.due, asOf: now, calendar: calendar))", task.step.title, isLate: task.due <= now)
        } ?? then
        return HomeTile(
            top: .init(eyebrow: when, title: line.title, subtitle: eaters, detail: rows.isEmpty ? .none : .rows(rows)),
            small: .init(eyebrow: when, title: line.title, subtitle: eaters, detail: foot.map { .rows([$0]) } ?? .none),
            wide: .init(detail: .rows([.init(line.title, when)] + (rows.first.map { [$0] } ?? []))),
            fact: fact(line.title, next, today: today)
        )
    }

    /// "Lemon orzo tonight", and a breakfast or lunch by name: with its slot too,
    /// More cut it short.
    private static func fact(_ title: String, _ plan: MealSlotPlan, today: MealDay) -> String {
        guard plan.day == today else { return "\(title) tomorrow" }
        return plan.slot == .dinner ? "\(title) tonight" : title
    }

    /// "by 3 PM", "by 8 AM tomorrow", "now".
    private static func by(_ due: Date, asOf now: Date, calendar: Calendar) -> String {
        guard due > now else { return "now" }
        let time = ClockTime.text(ClockTime.minute(of: due, calendar: calendar), calendar: calendar)
        if calendar.isDate(due, inSameDayAs: now) { return "by \(time)" }
        return "by \(time) \(TileDay.inSentence(due, asOf: now, calendar: calendar))"
    }
}

private struct NextDinnerEditor: View {
    private var fetch = MealFetch()
    @State private var opened = Date.now

    var body: some View {
        let shelf = fetch.shelf
        let today = MealDay(opened)
        let isOver = ClockTime.minute(of: opened, calendar: .current) >= shelf.household.times.dinner + MealAhead.stays
        MealSlotEditor(
            plan: shelf.plan(MealSlotRef(day: isOver ? today.adding(days: 1) : today, slot: .dinner)),
            times: shelf.household.times,
            today: today
        )
    }
}
