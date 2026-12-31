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
        calendar: Calendar = .current
    ) {
        let counts = [
            try? context.count(for: SharedMealEntry.fetchRequest()),
            try? context.count(for: SharedMealPerson.fetchRequest()),
            try? context.count(for: SharedMealIdea.fetchRequest()),
        ]
        guard counts.allSatisfy({ $0 ?? 0 == 0 }) else { return }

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
        func week(_ start: MealWeek, _ days: [(lunch: [Sample], dinner: [Sample])]) {
            for (day, meals) in zip(start.days, days) {
                add(meals.lunch, day: day, slot: .lunch)
                add(meals.dinner, day: day, slot: .dinner)
            }
        }
        func all(_ title: String) -> [Sample] { [Sample(title: title)] }
        let out = [Sample(state: .notNeeded)]
        let open = [Sample(state: .undecided)]

        let current = MealWeek(containing: MealDay(now, in: calendar))
        week(current.previous.previous.previous, [
            (all("Pancakes"), all("Lasagne")),
            (all("Lasagne"), all("Lentil Soup + Garlic Bread")),
            (all("Sandwiches"), all("Fish Tacos")),
            (out, all("Vegetable Stir-Fry")),
            (all("Vegetable Stir-Fry"), all("Pasta + Garlic Bread")),
            (all("Sandwiches"), all("Pizza")),
            (all("Omelettes"), out),
        ])
        week(current.previous.previous, [
            (all("Waffles"), all("Roast Vegetables + Couscous")),
            (all("Grain Bowl"), all("Chilli + Rice")),
            (all("Chilli + Rice"), [Sample(title: "Miso Soup", eaters: ["Sam"]), Sample(title: "Ramen")]),
            (all("Sandwiches"), all("Pasta (Pesto)")),
            (out, all("Fried Rice")),
            (all("Fried Rice"), all("Burgers")),
            (all("Pancakes"), all("Lentil Soup")),
        ])
        week(current.previous, [
            (all("Omelettes"), all("Lasagne")),
            (all("Lasagne"), all("Fish Tacos")),
            (all("Grain Bowl"), all("Pasta (Tomato) + Garlic Bread")),
            (all("Sandwiches"), [Sample(title: "Baked Potato", eaters: ["Mia", "Nora"]), Sample(title: "Chilli + Rice")]),
            (all("Chilli + Rice"), all("Vegetable Stir-Fry")),
            (out, all("Pizza")),
            (all("Waffles"), out),
        ])
        week(current, [
            (all("Pancakes"), all("Roast Vegetables + Couscous")),
            (all("Grain Bowl"), [Sample(title: "Burrito Bowl", eaters: ["Mia"]), Sample(title: "Chilli + Rice")]),
            (all("Chilli + Rice"), all("Pasta + Garlic Bread")),
            ([Sample(state: .notNeeded, eaters: ["Mia", "Leo"]), Sample(title: "Sandwiches")], all("Ramen")),
            (all("Sandwiches"), all("Fish Tacos")),
            (open, [Sample(state: .notNeeded, eaters: ["Leo"]), Sample(state: .undecided)]),
            ([], []),
        ])

        for (index, sample) in ideas.enumerated() {
            let idea = SharedMealIdea(title: sample.title, planner: planner, asOf: now)
            idea.category = sample.category
            idea.group = sample.group
            idea.variants = sample.variants
            idea.link = sample.link
            idea.sortOrder = Double(index + 1)
        }
        try? context.saveIfNeeded()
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
        ("Garlic Bread", "", "", [], ""),
    ]
}
#endif
