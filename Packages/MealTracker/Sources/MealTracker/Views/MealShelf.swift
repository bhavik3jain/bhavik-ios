import Core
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

    @Environment(\.mealsPersistentContainer) private var container

    /// Read it once in a `body` and pass it down: it goes through every meal.
    var shelf: MealShelf {
        MealShelf(entries: Array(entries), people: Array(people), ideas: Array(ideas), planners: Array(planners), container: container)
    }
}

/// The household's meals, people and ideas as values to lay out, and the
/// objects behind them.
@MainActor
struct MealShelf {
    let meals: [PlannedMeal]
    let roster: MealRoster
    let ideas: [MealIdea]
    let household: MealHousehold
    private let objects: [String: NSManagedObject]

    init(entries: [SharedMealEntry], people: [SharedMealPerson], ideas: [SharedMealIdea], planners: [SharedMealPlanner], container: NSPersistentCloudKitContainer?) {
        // A partner's delete can leave a dead object in the results for a
        // moment, and asking it anything crashes.
        let household = MealHousehold(planners, container: container)
        let entries = entries.filter { !$0.isGone && household.shows($0.planner) }
        let people = people.filter { !$0.isGone && household.shows($0.planner) }
        let ideas = ideas.filter { !$0.isGone && household.shows($0.planner) }
        self.household = household
        let alive = ([entries, people, ideas] as [[NSManagedObject]]).flatMap { $0 }
        meals = entries.compactMap(PlannedMeal.init)
        roster = MealRoster(people.compactMap(MealPerson.init))
        self.ideas = ideas.compactMap(MealIdea.init).sorted(by: MealIdea.isOrdered)
        objects = Dictionary(alive.map { ($0.uri, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func person(_ person: MealPerson) -> SharedMealPerson? { objects[person.id] as? SharedMealPerson }
    func idea(_ idea: MealIdea) -> SharedMealIdea? { objects[idea.id] as? SharedMealIdea }

    func plan(_ ref: MealSlotRef) -> MealSlotPlan {
        MealSlotPlan(ref, meals: meals, roster: roster)
    }

    /// Whether to offer adding anything: not to someone whose only household
    /// is one they may just look at. With none yet, the first thing added
    /// makes one.
    var canAdd: Bool { household.home != nil || household.planners.isEmpty }

    /// Whether the object with this URI can be changed; false once it's gone.
    func canEdit(_ id: String, in container: NSPersistentCloudKitContainer?) -> Bool {
        objects[id].map { !$0.isGone && MealTracker.canEdit($0, in: container) } ?? false
    }

    /// Whether anything about the slot can be: one of its meals, or adding one.
    func canEdit(_ plan: MealSlotPlan, in container: NSPersistentCloudKitContainer?) -> Bool {
        canAdd || plan.meals.contains { canEdit($0.id, in: container) }
    }

    /// Whether every meal in it can be, which moving it takes.
    func canEditAll(_ plan: MealSlotPlan, in container: NSPersistentCloudKitContainer?) -> Bool {
        plan.meals.allSatisfy { canEdit($0.id, in: container) }
    }

    /// The people to pick from: those of the household a new meal would go
    /// into. Someone from another one isn't known to whoever's in it.
    var choosable: [MealPerson] {
        roster.people.filter { $0.plannerID == household.choice.home }
    }

    /// Anyone else on screen, without those the household has by name.
    var fromElsewhere: [MealPerson] {
        let names = Set(choosable.map { MealText.folded($0.name) })
        return roster.people.filter { $0.plannerID != household.choice.home && !names.contains(MealText.folded($0.name)) }
    }
}
