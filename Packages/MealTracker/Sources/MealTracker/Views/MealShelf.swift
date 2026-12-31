import CoreData
import SwiftUI

/// Everything in the store, kept current for whichever screen has one.
@MainActor
struct MealFetch: DynamicProperty {
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedMealEntry.createdAt, ascending: true)])
    private var entries: FetchedResults<SharedMealEntry>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedMealPerson.createdAt, ascending: true)])
    private var people: FetchedResults<SharedMealPerson>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedMealIdea.createdAt, ascending: true)])
    private var ideas: FetchedResults<SharedMealIdea>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedMealPlanner.createdAt, ascending: true)])
    private var planners: FetchedResults<SharedMealPlanner>

    /// Read it once in a `body` and pass it down: it goes through every meal.
    var shelf: MealShelf {
        MealShelf(entries: Array(entries), people: Array(people), ideas: Array(ideas), planners: Array(planners))
    }
}

/// The store as values to lay out, and the objects behind them.
@MainActor
struct MealShelf {
    let meals: [PlannedMeal]
    let roster: MealRoster
    let ideas: [MealIdea]
    let planners: [SharedMealPlanner]
    private let objects: [String: NSManagedObject]

    init(entries: [SharedMealEntry], people: [SharedMealPerson], ideas: [SharedMealIdea], planners: [SharedMealPlanner]) {
        // A partner's delete can leave a dead object in the results for a
        // moment, and asking it anything crashes.
        let alive = ([entries, people, ideas] as [[NSManagedObject]]).flatMap { $0 }.filter { !$0.isGone }
        meals = entries.compactMap(PlannedMeal.init)
        roster = MealRoster(people.compactMap(MealPerson.init))
        self.ideas = ideas.compactMap(MealIdea.init).sorted(by: MealIdea.isOrdered)
        self.planners = planners.filter { !$0.isGone }
        objects = Dictionary(alive.map { ($0.uri, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func person(_ person: MealPerson) -> SharedMealPerson? { objects[person.id] as? SharedMealPerson }
    func idea(_ idea: MealIdea) -> SharedMealIdea? { objects[idea.id] as? SharedMealIdea }

    func plan(_ ref: MealSlotRef) -> MealSlotPlan {
        MealSlotPlan(day: ref.day, slot: ref.slot, meals: meals, roster: roster)
    }

    func canAdd(in container: NSPersistentCloudKitContainer?) -> Bool {
        MealTracker.canAdd(to: planners, in: container)
    }

    /// Whether the object with this URI can be changed; false once it's gone.
    func canEdit(_ id: String, in container: NSPersistentCloudKitContainer?) -> Bool {
        objects[id].map { !$0.isGone && MealTracker.canEdit($0, in: container) } ?? false
    }

    /// Whether anything about the slot can be: one of its meals, or adding one.
    func canEdit(_ plan: MealSlotPlan, in container: NSPersistentCloudKitContainer?) -> Bool {
        canAdd(in: container) || plan.meals.contains { canEdit($0.id, in: container) }
    }

    /// The people to pick from: those of the planner a new meal would go into.
    /// Someone from another one isn't known to whoever that's shared with.
    func choosable(in container: NSPersistentCloudKitContainer?) -> [MealPerson] {
        guard let planner = MealPlannerResolver.current(among: planners, container: container) else { return [] }
        let id = planner.uri
        return roster.people.filter { $0.plannerID == id }
    }
}
