import Core
import Foundation

/// Everything in one or more planners, as values.
struct MealPlanContents: Equatable {
    var people: [MealPerson] = []
    var meals: [PlannedMeal] = []
    var ideas: [MealIdea] = []
}

extension MealPlanContents {
    @MainActor
    init(_ planners: [SharedMealPlanner]) {
        people = MealRoster(planners.flatMap { $0.people ?? [] }.compactMap(MealPerson.init)).people
        meals = planners.flatMap { $0.entries ?? [] }.compactMap(PlannedMeal.init)
        ideas = planners.flatMap { $0.ideas ?? [] }.compactMap(MealIdea.init).sorted(by: MealIdea.isOrdered)
    }
}

/// What bringing one plan into another adds, without what's there already.
struct MealBringIn: Equatable {
    private(set) var people: [MealEater] = []
    /// For the people as the household knows them.
    private(set) var meals: [PlannedMeal] = []
    private(set) var ideas: [MealIdea] = []

    var isEmpty: Bool { people.isEmpty && meals.isEmpty && ideas.isEmpty }

    /// - Parameter keepingDetails: for a plan that's deleted afterwards. A
    ///   meal or idea then only counts as there already when nothing about it
    ///   would be lost: matched by title alone, Leo's pasta went because Mia's
    ///   was there, and an idea's recipe link because the other copy had none.
    init(from plan: MealPlanContents, into household: MealPlanContents, keepingDetails: Bool = false) {
        // Who each of the plan's people is in the household. By name, since
        // two plans give the same person two keys: kept as it was, a meal for
        // Mia was for somebody the household had never heard of.
        var members = household.people.map(\.eater)
        var keys: [String: String] = [:]
        for person in plan.people {
            let member = members.first { $0.key == person.key }
                ?? members.first { MealText.folded($0.name) == MealText.folded(person.name) }
            if member == nil {
                people.append(person.eater)
                members.append(person.eater)
            }
            keys[person.key] = member?.key ?? person.key
        }

        var slots = Dictionary(grouping: household.meals, by: \.ref)
        for var meal in plan.meals.sorted(by: PlannedMeal.isOrdered) {
            let ref = meal.ref
            let there = slots[ref] ?? []
            var seen: Set<String> = []
            meal.eaters = meal.eaters
                .map { eater in
                    let key = keys[eater.key] ?? eater.key
                    return MealEater(key: key, name: members.first { $0.key == key }?.name ?? eater.name)
                }
                .filter { seen.insert($0.key).inserted }
            let adds = { (other: PlannedMeal) in
                keepingDetails && (Set(other.eaters.map(\.key)) != seen || Self.adds(meal.notes, to: other.notes)
                    || Self.adds(meal.slotName, to: other.slotName) || (meal.time != nil && meal.time != other.time)
                    || !other.prep.missing(from: meal.prep).isEmpty)
            }
            // "Not decided" says nothing about a slot that has something in it.
            if meal.state == .undecided, meal.eaters.isEmpty, !there.isEmpty, !keepingDetails || MealText.trimmed(meal.notes) == nil { continue }
            if there.contains(where: { $0.state == meal.state && MealText.folded($0.title) == MealText.folded(meal.title) && !adds($0) }) { continue }
            meal.sortOrder = (there.map(\.sortOrder).max() ?? 0) + 1
            slots[ref, default: []].append(meal)
            meals.append(meal)
        }

        var known = Dictionary(grouping: household.ideas) { MealText.squeezed($0.title) }
        for idea in plan.ideas {
            let title = MealText.squeezed(idea.title)
            let same = known[title] ?? []
            guard keepingDetails ? same.allSatisfy({ Self.adds(idea, to: $0) }) : same.isEmpty else { continue }
            known[title, default: []].append(idea)
            ideas.append(idea)
        }
    }

    /// Whether `text` says something `other` doesn't.
    private static func adds(_ text: String, to other: String) -> Bool {
        guard let text = MealText.trimmed(text) else { return false }
        return text != MealText.trimmed(other)
    }

    private static func adds(_ idea: MealIdea, to other: MealIdea) -> Bool {
        adds(idea.category, to: other.category) || adds(idea.group, to: other.group)
            || adds(idea.link, to: other.link) || adds(idea.notes, to: other.notes)
            || adds(idea.recipeKey, to: other.recipeKey) || adds(idea.recipeName, to: other.recipeName)
            || !other.prep.missing(from: idea.prep).isEmpty
            || !Set(idea.variants.map(MealText.folded)).isSubset(of: other.variants.map(MealText.folded))
    }

    /// "12 meals, 3 people & 1 idea".
    var summary: String {
        MealText.list([
            meals.isEmpty ? nil : counted(meals.count, "meal"),
            people.isEmpty ? nil : counted(people.count, "person", plural: "people"),
            ideas.isEmpty ? nil : counted(ideas.count, "idea"),
        ].compactMap { $0 })
    }
}
