#if DEBUG
import Core
import CoreData
import Foundation

/// Fills a plan with a made-up household's meals so the module has something
/// in it on a fresh simulator. Debug builds only, only when launched with
/// `-MealSeed`, and a no-op once any meal, person or idea exists.
public enum MealDebugSeed {
    public static var isRequested: Bool {
        UserDefaults.standard.bool(forKey: "MealSeed")
    }

    /// `-MealSeedJoined YES`, with the above: the made-up household is someone
    /// else's, joined by a person with a small plan of their own. The only way
    /// to see that side of sharing without a second Apple Account.
    public static var isJoined: Bool {
        UserDefaults.standard.bool(forKey: "MealSeedJoined")
    }

    /// `-MealSeedSecondPlan YES`, with the above: a second plan of this
    /// person's own, as two devices can each start one. The way to see it
    /// moved in.
    static var hasSecondPlan: Bool {
        UserDefaults.standard.bool(forKey: "MealSeedSecondPlan")
    }

    private struct Sample {
        var title = ""
        var state = MealState.planned
        var eaters: [String] = []
    }

    @MainActor
    public static func run(
        context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer?,
        asOf now: Date = .now,
        calendar: Calendar = .current,
        isJoined: Bool = Self.isJoined
    ) {
        let counts = [
            try? context.count(for: SharedMealEntry.fetchRequest()),
            try? context.count(for: SharedMealPerson.fetchRequest()),
            try? context.count(for: SharedMealIdea.fetchRequest()),
        ]
        guard counts.allSatisfy({ $0 ?? 0 == 0 }) else { return }

        // Never into a store that syncs: iCloud has no share for it to be in.
        if isJoined, let container, container.cloudKitContainerIdentifier == nil,
           let shared = container.persistentStoreCoordinator.persistentStores.first(where: { $0 != container.privatePersistentStore }) {
            let theirs = SharedMealPlanner(context: context, name: "The Example House")
            context.assign(theirs, to: shared)
            try? context.obtainPermanentIDs(for: [theirs])
            addOwnPlan(in: context, container: container, asOf: now, calendar: calendar)
        }
        let planner = MealPlannerResolver.forWriting(in: context, container: container)
        var household: [String: MealEater] = [:]
        for (index, name) in ["Mia", "Leo", "Nora", "Sam"].enumerated() {
            let person = SharedMealPerson(name: name, planner: planner, asOf: now)
            person.sortOrder = Double(index + 1)
            household[name] = MealEater(key: person.personKey, name: name)
        }

        func add(_ samples: [Sample], day: MealDay, slot: MealSlot) {
            for (index, sample) in samples.enumerated() {
                let entry = SharedMealEntry(day: day, slot: slot, planner: planner, asOf: now)
                entry.title = sample.title
                entry.state = sample.state
                entry.eaters = sample.eaters.compactMap { household[$0] }
                entry.sortOrder = Double(index + 1)
            }
        }
        /// A breakfast for each day, which not every day has.
        func week(_ start: MealWeek, breakfasts: [String] = [], _ days: [(lunch: [Sample], dinner: [Sample])]) {
            for (day, title) in zip(start.days, breakfasts) where !title.isEmpty {
                add([Sample(title: title)], day: day, slot: .breakfast)
            }
            for (day, meals) in zip(start.days, days) {
                add(meals.lunch, day: day, slot: .lunch)
                add(meals.dinner, day: day, slot: .dinner)
            }
        }
        func all(_ title: String) -> [Sample] { [Sample(title: title)] }
        let out = [Sample(state: .notNeeded)]
        let open = [Sample(state: .undecided)]

        let current = MealWeek(containing: MealDay(now, in: calendar))
        // Four weeks with habits for Suggest Meals to find: pizza on Fridays,
        // out on Saturdays, and Mia having something else on Mondays.
        week(current.previous.previous.previous.previous, [
            (all("Pancakes"), all("Risotto")),
            (all("Risotto"), [Sample(title: "Baked Potato", eaters: ["Mia"]), Sample(title: "Chilli + Rice")]),
            (all("Chilli + Rice"), all("Fish Tacos")),
            (out, all("Minestrone + Garlic Bread")),
            (all("Minestrone"), all("Fried Rice")),
            (all("Sandwiches"), all("Pizza")),
            (all("Waffles"), out),
        ])
        week(current.previous.previous.previous, [
            (all("Pancakes"), all("Lasagne")),
            (all("Lasagne"), [Sample(title: "Quesadillas", eaters: ["Mia"]), Sample(title: "Lentil Soup + Garlic Bread")]),
            (all("Sandwiches"), all("Fish Tacos")),
            (out, all("Vegetable Stir-Fry")),
            (all("Vegetable Stir-Fry"), all("Pasta + Garlic Bread")),
            (all("Sandwiches"), all("Pizza")),
            (all("Omelettes"), out),
        ])
        week(current.previous.previous, breakfasts: ["", "Porridge", "Yogurt + Berries", "Porridge", "Toast", "Porridge"], [
            (all("Waffles"), all("Roast Vegetables + Couscous")),
            (all("Grain Bowl"), all("Chilli + Rice")),
            (all("Chilli + Rice"), [Sample(title: "Miso Soup", eaters: ["Sam"]), Sample(title: "Ramen")]),
            (all("Sandwiches"), all("Pasta (Pesto)")),
            (out, all("Fried Rice")),
            (all("Fried Rice"), all("Burgers")),
            (all("Pancakes"), all("Lentil Soup")),
        ])
        week(current.previous, breakfasts: ["", "Yogurt + Berries", "Porridge", "Toast", "Porridge", "Toast"], [
            (all("Omelettes"), all("Lasagne")),
            (all("Lasagne"), [Sample(title: "Baked Potato", eaters: ["Mia"]), Sample(title: "Fish Tacos")]),
            (all("Grain Bowl"), all("Pasta (Tomato) + Garlic Bread")),
            (all("Sandwiches"), [Sample(title: "Baked Potato", eaters: ["Mia", "Nora"]), Sample(title: "Chilli + Rice")]),
            (all("Chilli + Rice"), all("Vegetable Stir-Fry")),
            (out, all("Pizza")),
            (all("Waffles"), out),
        ])
        week(current, breakfasts: ["", "Porridge", "Toast", "Yogurt + Berries"], [
            (all("Pancakes"), all("Roast Vegetables + Couscous")),
            (all("Grain Bowl"), [Sample(title: "Burrito Bowl", eaters: ["Mia"]), Sample(title: "Chilli + Rice")]),
            (all("Chilli + Rice"), all("Pasta + Garlic Bread")),
            ([Sample(state: .notNeeded, eaters: ["Mia", "Leo"]), Sample(title: "Sandwiches")], all("Ramen")),
            (all("Sandwiches"), all("Fish Tacos")),
            (open, [Sample(state: .notNeeded, eaters: ["Leo"]), Sample(state: .undecided)]),
            ([], []),
        ])

        addPrep(planner: planner, today: MealDay(now, in: calendar), asOf: now)

        for (index, sample) in ideas.enumerated() {
            let idea = SharedMealIdea(title: sample.title, planner: planner, asOf: now)
            idea.category = sample.category
            idea.group = sample.group
            idea.variants = sample.variants
            idea.link = sample.link
            idea.prep = prep[sample.title] ?? []
            idea.sortOrder = Double(index + 1)
        }
        // Likewise never where it would sync.
        if !isJoined, hasSecondPlan, let container, container.cloudKitContainerIdentifier == nil {
            addOwnPlan(in: context, container: container, asOf: now, calendar: calendar)
        }
        try? context.saveIfNeeded()
    }

    /// A snack today, and something to get ready for whatever's for dinner
    /// tomorrow: due this evening, so the Week screen has a list to show.
    @MainActor
    private static func addPrep(planner: SharedMealPlanner, today: MealDay, asOf now: Date) {
        let snack = SharedMealEntry(.extra(on: today), planner: planner, asOf: now)
        snack.slotName = "Afternoon Snack"
        snack.time = 15 * 60 + 30
        snack.title = "Hummus + Carrots"
        snack.sortOrder = 1
        let tomorrow = (planner.entries ?? []).first {
            $0.day == today.adding(days: 1) && $0.slot == .dinner && $0.state == .planned && $0.eaters.isEmpty
        }
        let dinner = tomorrow ?? SharedMealEntry(day: today.adding(days: 1), slot: .dinner, planner: planner, asOf: now)
        if tomorrow == nil {
            dinner.title = "Chilli + Rice"
            dinner.sortOrder = 9
        }
        dinner.prep = [PrepStep(.soak, "the beans", PrepStep.nightBefore), PrepStep(.chop, "the vegetables", .before(minutes: 60))]
    }

    private static var prep: [String: [PrepStep]] {
        [
            "Chilli + Rice": [PrepStep(.soak, "the beans", PrepStep.nightBefore)],
            "Fish Tacos": [PrepStep(.thaw, "the fish", .clock(daysBefore: 0, minute: 8 * 60)), PrepStep(.marinate, "", .before(minutes: 120))],
            "Pizza": [PrepStep(.other, "Take the dough out", .before(minutes: 180))],
        ]
    }

    private static func addOwnPlan(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer, asOf now: Date, calendar: Calendar) {
        let own = SharedMealPlanner(context: context, name: SharedMealPlanner.defaultName)
        if let store = container.privatePersistentStore { context.assign(own, to: store) }
        try? context.obtainPermanentIDs(for: [own])
        for name in ["mia", "Ada"] { _ = SharedMealPerson(name: name, planner: own, asOf: now) }
        let today = MealDay(now, in: calendar)
        for (offset, title) in [(-8, "Dumplings"), (8, "Shakshuka")] {
            let entry = SharedMealEntry(day: today.adding(days: offset), slot: .dinner, planner: own, asOf: now)
            entry.title = title
            entry.sortOrder = 1
        }
        for title in ["Dumplings", "Pad Thai"] { _ = SharedMealIdea(title: title, planner: own, asOf: now) }
    }

    private static let ideas: [(title: String, category: String, group: String, variants: [String], link: String)] = [
        ("Chilli + Rice", "Staples", "", ["Black bean", "Mixed bean", "Sweet potato"], ""),
        ("Lentil Soup", "Staples", "", [], ""),
        ("Omelettes", "Staples", "", ["Mushroom", "Cheese", "Herb"], ""),
        ("Baked Potato", "Staples", "", [], ""),
        ("Vegetable Stir-Fry", "Staples", "", [], ""),
        ("Fried Rice", "Staples", "", [], ""),
        ("Pasta", "Italian", "Weeknight", ["Tomato", "Pesto", "Mushroom"], ""),
        ("Gnocchi", "Italian", "Weeknight", [], ""),
        ("Minestrone", "Italian", "Weeknight", [], ""),
        ("Lasagne", "Italian", "Weekend", [], "https://example.com/recipes/lasagne"),
        ("Pizza", "Italian", "Weekend", [], ""),
        ("Risotto", "Italian", "Weekend", [], ""),
        ("Fish Tacos", "Mexican", "", [], "https://example.com/recipes/fish-tacos"),
        ("Burrito Bowl", "Mexican", "", [], ""),
        ("Quesadillas", "Mexican", "", [], ""),
        ("Enchiladas", "Mexican", "", [], ""),
        ("Ramen", "Asian", "", ["Miso", "Shoyu"], ""),
        ("Spring Rolls", "Asian", "", [], ""),
        ("Pad Thai", "Asian", "", [], ""),
        ("Grain Bowl", "Quick", "", [], ""),
        ("Sandwiches", "Quick", "", ["Toasted", "Egg", "Hummus"], ""),
        ("Pancakes", "Quick", "", [], ""),
        ("Waffles", "Quick", "", [], ""),
        ("Burgers", "Quick", "", [], ""),
        ("Porridge", "Breakfast", "", ["Banana", "Apple"], ""),
        ("Yogurt + Berries", "Breakfast", "", [], ""),
        ("Garlic Bread", "", "", [], ""),
    ]
}
#endif
