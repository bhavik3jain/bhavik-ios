import Core
import CoreData
import Foundation
import Testing
@testable import MealTracker

/// A fresh, uniquely-named in-memory container per test: Swift Testing runs
/// tests in parallel, and two containers under one name share a store URL.
@MainActor
private func makeDesk() -> MealDesk {
    let container = CloudSharedStore.makeContainer(
        name: "MealTests-\(UUID().uuidString)",
        model: MealModel.make(),
        containerID: "iCloud.com.bhavikjain.trackers.tests",
        inMemory: true
    )
    return MealDesk(context: container.viewContext, container: container)
}

private let monday = day("2026-12-21")
private let dinner = MealSlotRef(day: monday, slot: .dinner)

@MainActor
private func shelf(_ desk: MealDesk) throws -> MealShelf {
    MealShelf(
        entries: try desk.context.fetch(SharedMealEntry.fetchRequest()),
        people: try desk.context.fetch(SharedMealPerson.fetchRequest()),
        ideas: try desk.context.fetch(SharedMealIdea.fetchRequest()),
        planners: try desk.context.fetch(SharedMealPlanner.fetchRequest())
    )
}

/// Opens the slot's editor, does `edit`, and presses Done.
@MainActor
private func edit(_ desk: MealDesk, _ ref: MealSlotRef = dinner, _ edit: (inout MealSlotDraft) throws -> Void) throws {
    let original = MealSlotDraft(try shelf(desk).plan(ref))
    var draft = original
    try edit(&draft)
    desk.apply(draft, over: original, asOf: noon("2026-12-20"))
}

@MainActor
private func lines(_ desk: MealDesk, _ ref: MealSlotRef = dinner) throws -> [String] {
    try shelf(desk).plan(ref).lines.map(\.sentence)
}

@MainActor
private final class Saves {
    private(set) var changed: [Set<NSManagedObject>] = []
    private var token: (any NSObjectProtocol)?

    init(_ desk: MealDesk) {
        token = NotificationCenter.default.addObserver(forName: .NSManagedObjectContextDidSave, object: desk.context, queue: nil) { note in
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated {
                let keys = [NSInsertedObjectsKey, NSUpdatedObjectsKey, NSDeletedObjectsKey]
                self.changed.append(keys.reduce(into: []) { $0.formUnion(note.userInfo?[$1] as? Set<NSManagedObject> ?? []) })
            }
        }
    }

    func stop() { token.map(NotificationCenter.default.removeObserver) }
}

// MARK: - The slot editor

@MainActor
@Test func aFirstMealWithSomeoneNewIsOneSave() throws {
    let desk = makeDesk()
    let saves = Saves(desk)
    defer { saves.stop() }
    try edit(desk) { draft in
        draft.lines[0].type(" Curry + Rice ")
        draft.addException()
        draft.addPerson("Mia", to: draft.lines[0].id, among: [])
        draft.lines[0].type("Burrito bowl")
        draft.lines[0].notes = " No beans\n"
        draft.lines[1].addsIdea = true
    }
    #expect(try lines(desk) == ["Mia: Burrito bowl", "Everyone else: Curry + Rice"])
    #expect(try shelf(desk).roster.people.map(\.name) == ["Mia"])
    #expect(try shelf(desk).ideas.map(\.title) == ["Curry + Rice"])
    #expect(try shelf(desk).plan(dinner).lines[0].notes == "No beans")
    #expect(try desk.context.count(for: SharedMealPlanner.fetchRequest()) == 1)
    #expect(saves.changed.count == 1)
    #expect(!desk.context.hasChanges)
}

@MainActor
@Test func openingAndClosingSavesNothing() throws {
    let desk = makeDesk()
    let saves = Saves(desk)
    defer { saves.stop() }
    try edit(desk) { _ in }
    try edit(desk) { draft in
        // Someone added and then not picked, on a line that came to nothing.
        draft.addException()
        draft.addPerson("Mia", to: draft.lines[0].id, among: [])
        draft.toggle(draft.newPeople[0], on: draft.lines[0].id)
    }
    #expect(saves.changed.isEmpty)
    #expect(try desk.context.count(for: SharedMealPlanner.fetchRequest()) == 0)
    #expect(try desk.context.count(for: SharedMealPerson.fetchRequest()) == 0)
}

@MainActor
@Test func doneWritesOnlyWhatWasChanged() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Pasta") }
    let entry = try #require(try desk.context.fetch(SharedMealEntry.fetchRequest()).first)
    try edit(desk) { draft in
        draft.lines[0].notes = "With peas"
        // Somebody else changes the meal meanwhile.
        entry.title = "Pizza"
        try desk.context.save()
    }
    #expect(entry.title == "Pizza")
    #expect(entry.notes == "With peas")

    try edit(desk) { $0.lines[0].toggle(.notNeeded) }
    #expect(entry.stateRaw == "notNeeded")
    #expect(entry.title == "")
    #expect(try lines(desk) == ["Not at home"])
}

@MainActor
@Test func aLineRemovedOrEmptiedIsDeleted() throws {
    let desk = makeDesk()
    desk.addPerson("Mia")
    let mia = try #require(try shelf(desk).roster.people.first).eater
    try edit(desk) { draft in
        draft.lines[0].type("Pasta")
        draft.addException()
        draft.toggle(mia, on: draft.lines[0].id)
        draft.lines[0].type("Toast")
    }
    try edit(desk) { $0.remove($0.lines[0].id) }
    #expect(try lines(desk) == ["Pasta"])
    try edit(desk) { $0.lines[0].type("  ") }
    #expect(try lines(desk).isEmpty)
    #expect(!desk.context.hasChanges)
}

@MainActor
@Test func aMealSomebodyElseTookOffDoesNotComeBack() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Pasta") }
    try edit(desk) { draft in
        draft.lines[0].type("Pizza")
        desk.clear(dinner)
    }
    #expect(try lines(desk).isEmpty)
}

@MainActor
@Test func anUnfinishedExceptionIsNeverSavedAsEveryones() throws {
    let desk = makeDesk()
    try edit(desk) { draft in
        draft.addException()
        draft.lines[0].type("Toast")
    }
    #expect(try lines(desk).isEmpty)
}

@MainActor
@Test func markingFromTheWeekOnlyFillsAnEmptySlot() throws {
    let desk = makeDesk()
    desk.mark(dinner, as: .undecided)
    desk.mark(dinner, as: .notNeeded)
    #expect(try lines(desk) == ["Not decided"])
    desk.clear(dinner)
    #expect(try lines(desk).isEmpty)
}

@MainActor
@Test func copyingAWeekKeepsWhoHadWhat() throws {
    let desk = makeDesk()
    let lastWeek = MealSlotRef(day: monday.adding(days: -7), slot: .dinner)
    try edit(desk, lastWeek) { draft in
        draft.lines[0].type("Pasta")
        draft.addException()
        draft.addPerson("Mia", to: draft.lines[0].id, among: [])
        draft.lines[0].type("Toast")
    }
    let saves = Saves(desk)
    defer { saves.stop() }
    desk.copyWeek(into: MealWeek(containing: monday), today: monday)
    #expect(try lines(desk) == ["Mia: Toast", "Everyone else: Pasta"])
    #expect(try lines(desk, lastWeek) == ["Mia: Toast", "Everyone else: Pasta"])
    desk.copyWeek(into: MealWeek(containing: monday), today: monday)
    #expect(saves.changed.count == 1, "Nothing left to fill")
}

// MARK: - People

@MainActor
@Test func removingSomeoneKeepsThePastAndClearsWhatWasOnlyTheirs() throws {
    let desk = makeDesk()
    desk.addPerson("Mia")
    desk.addPerson("Leo")
    desk.addPerson(" mia ")
    let people = try shelf(desk).roster.people
    #expect(people.map(\.name) == ["Mia", "Leo"])
    let (mia, leo) = (people[0].eater, people[1].eater)
    let refs = [-7, 0, 1].map { MealSlotRef(day: monday.adding(days: $0), slot: .dinner) }
    for (ref, eaters) in zip(refs, [[mia], [mia], [mia, leo]]) {
        try edit(desk, ref) { draft in
            draft.addException()
            for eater in eaters { draft.toggle(eater, on: draft.lines[0].id) }
            draft.lines[0].type("Toast")
        }
    }
    let person = try #require(try shelf(desk).person(people[0]))
    desk.rename(person, to: "Amelia")
    #expect(try lines(desk, refs[0]) == ["Amelia: Toast"])

    desk.remove(person, today: monday)
    #expect(try lines(desk, refs[0]) == ["Amelia: Toast"], "By the name they had when they left")
    #expect(try lines(desk, refs[1]).isEmpty)
    #expect(try shelf(desk).plan(refs[2]).lines.map(\.title) == ["Toast"])
    #expect(try shelf(desk).roster.people.map(\.name) == ["Leo"])
    #expect(!desk.context.hasChanges)
}

@MainActor
@Test func reorderingPeopleWritesOnlyThoseThatMoved() throws {
    let desk = makeDesk()
    for name in ["Mia", "Leo", "Nora"] { desk.addPerson(name) }
    let shelf1 = try shelf(desk)
    let people = shelf1.roster.people.compactMap(shelf1.person)
    let saves = Saves(desk)
    defer { saves.stop() }
    desk.reorder(people, from: [1], to: 1)
    desk.reorder(people, from: [1], to: 2)
    #expect(saves.changed.isEmpty)
    desk.reorder(people, from: [2], to: 1)
    #expect(try shelf(desk).roster.people.map(\.name) == ["Mia", "Nora", "Leo"])
    #expect(saves.changed == [[people[1], people[2]]])
}

// MARK: - Ideas

@MainActor
@Test func ideasRoundTripAndAreNeverDoubled() throws {
    let desk = makeDesk()
    let paste = MealPaste("Basics\n- Soup\n  - Tomato\n  - Leek\n- [Rye](https://example.com/rye)")
    #expect(desk.addIdeas(paste.ideas()) == 2)
    #expect(desk.addIdeas(paste.ideas() + [MealIdeaDraft(title: " ")]) == 0)
    let ideas = try shelf(desk).ideas
    #expect(ideas.map(\.title) == ["Soup", "Rye"])
    #expect(ideas[0].variants == ["Tomato", "Leek"])
    #expect(ideas[1].link == "https://example.com/rye")

    let object = try #require(try shelf(desk).idea(ideas[0]))
    var draft = MealIdeaDraft(ideas[0])
    let original = draft
    draft.category = " Winter "
    draft.variantsText = "Leek"
    object.title = "Soups"
    desk.apply(draft, over: original, to: object)
    #expect(object.title == "Soups", "Changed by somebody else meanwhile")
    #expect(object.category == "Winter")
    #expect(object.variants == ["Leek"])
    desk.delete(object)
    #expect(try shelf(desk).ideas.map(\.title) == ["Rye"])
    #expect(!desk.context.hasChanges)
}

// MARK: - Planners

@MainActor
@Test func newMealsGoInASharedPlanAndShareStaysYours() throws {
    let desk = makeDesk()
    let container = try #require(desk.container)
    try edit(desk) { $0.lines[0].type("Mine") }
    let mine = try #require(try shelf(desk).planners.first)
    let sharedStore = try #require(container.persistentStoreCoordinator.persistentStores.first { $0 != container.privatePersistentStore })
    let theirs = SharedMealPlanner(context: desk.context, name: "Theirs")
    desk.context.assign(theirs, to: sharedStore)
    try desk.context.save()

    let lunch = MealSlotRef(day: monday, slot: .lunch)
    try edit(desk, lunch) { draft in
        draft.lines[0].type("Ours")
        draft.addException()
        draft.addPerson("Mia", to: draft.lines[0].id, among: [])
        draft.lines[0].type("Toast")
    }
    desk.addIdeas([MealIdeaDraft(title: "Pie")])
    let shared = try desk.context.fetch(SharedMealEntry.fetchRequest()).filter { $0.planner == theirs }
    #expect(shared.count == 2)
    #expect(shared.allSatisfy { $0.objectID.persistentStore == sharedStore })
    #expect(theirs.people?.count == 1 && theirs.ideas?.count == 1)
    #expect(try lines(desk) == ["Mine"], "Still shown")
    #expect(MealPlannerResolver.own(in: desk.context, container: container) == mine)
    let planners = try shelf(desk).planners
    #expect(MealPlannerResolver.current(among: planners, container: container) == MealPlannerResolver.forWriting(in: desk.context, container: container))
}

@MainActor
@Test func deletingAPlannerTakesEverythingInIt() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Pasta") }
    desk.addPerson("Mia")
    desk.addIdeas([MealIdeaDraft(title: "Pie")])
    let before = try shelf(desk)
    desk.context.delete(before.planners[0])
    // Deleted but not saved, as a partner's delete is for a moment.
    #expect(try shelf(desk).meals.isEmpty)
    try desk.context.save()
    #expect(try desk.context.count(for: SharedMealEntry.fetchRequest()) == 0)
    #expect(try desk.context.count(for: SharedMealPerson.fetchRequest()) == 0)
    #expect(try desk.context.count(for: SharedMealIdea.fetchRequest()) == 0)
}

@MainActor
@Test func aGoneMealIsLeftOutOfEverything() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Pasta") }
    let entries = try desk.context.fetch(SharedMealEntry.fetchRequest())
    #expect(MealTrackerModule.homeDetail(entries: entries, asOf: monday.date().addingTimeInterval(3600)) == "Tonight: Pasta")
    desk.clear(dinner)
    #expect(MealTrackerModule.homeDetail(entries: entries, asOf: monday.date()) == "Plan the week's meals")
    #expect(MealShelf(entries: entries, people: [], ideas: [], planners: []).meals.isEmpty)
}

@MainActor
@Test func everyAttributeHasADefaultAndEveryRelationshipAnInverse() {
    for entity in MealModel.make().entities {
        #expect(entity.name == entity.managedObjectClassName.components(separatedBy: ".").last)
        for attribute in entity.attributesByName.values { #expect(attribute.defaultValue != nil, "\(attribute.name)") }
        for relationship in entity.relationshipsByName.values { #expect(relationship.inverseRelationship != nil, "\(relationship.name)") }
    }
}

#if DEBUG
@MainActor
@Test func theSeedFillsAPlanOnce() throws {
    let desk = makeDesk()
    for _ in 1...2 { MealDebugSeed.run(context: desk.context, container: desk.container, asOf: noon("2026-12-22"), calendar: calendar()) }
    let shelf = try shelf(desk)
    #expect(shelf.roster.people.map(\.name) == ["Mia", "Leo", "Nora", "Sam"])
    #expect(shelf.ideas.count == 25)
    let today = day("2026-12-22")
    #expect(MealHistory.weeks(shelf.meals, roster: shelf.roster, today: today).count == 3)
    let board = MealBoard(shelf.meals, week: MealWeek(containing: today), roster: shelf.roster, today: today)
    #expect(board.days[1].dinner.lines.map(\.sentence) == ["Mia: Burrito Bowl", "Everyone else: Chilli + Rice"])
    #expect(board.days[3].lunch.lines.map(\.sentence) == ["Mia & Leo: Not at home", "Everyone else: Sandwiches"])
    #expect(board.days[6].slots.allSatisfy { $0.isEmpty })
    #expect(!desk.context.hasChanges)
}
#endif

// MARK: - What the others are told

@MainActor
private func described(_ object: NSManagedObject, _ kind: SharedChangeKind, _ properties: Set<String> = []) -> String? {
    MealTrackerModule.describeSharedChange(
        object,
        SharedObjectChange(kind: kind, updatedProperties: properties),
        asOf: noon("2026-12-21"),
        calendar: calendar(),
        locale: us
    )?.action
}

@MainActor
@Test func sharedChangesSayWhichMealAndWhatBecameOfIt() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Pasta") }
    desk.addPerson("Mia")
    let entry = try #require(try desk.context.fetch(SharedMealEntry.fetchRequest()).first)
    let mia = try #require(try desk.context.fetch(SharedMealPerson.fetchRequest()).first)

    #expect(described(entry, .inserted) == "planned \"Pasta\" for Monday dinner")
    #expect(described(entry, .updated, ["title"]) == "changed Monday dinner to \"Pasta\"")
    #expect(described(entry, .updated, ["notes"]) == "edited the notes for Monday dinner")
    #expect(described(entry, .updated, ["eatersEncoded"]) == "changed who's having what for Monday dinner")
    #expect(described(entry, .deleted) == "cleared Monday dinner")
    entry.eaters = [MealEater(key: mia.personKey, name: "Mia")]
    #expect(described(entry, .inserted) == "planned \"Pasta\" for Monday dinner (Mia)")
    entry.state = .notNeeded
    #expect(described(entry, .updated, ["stateRaw", "title"]) == "marked Monday dinner as not at home for Mia")
    entry.eaters = []
    entry.state = .undecided
    entry.dayKey = "2026-12-28"
    entry.slot = .lunch
    #expect(described(entry, .inserted) == "left Mon, Dec 28 lunch undecided")

    #expect(described(mia, .inserted) == "added Mia to the household")
    #expect(described(mia, .updated, ["name"]) == "renamed someone to Mia")
}

@MainActor
@Test func sharedIdeasAndWhatIsNotNews() throws {
    let desk = makeDesk()
    desk.addIdeas([MealIdeaDraft(title: "Pie")])
    desk.addPerson("Mia")
    try edit(desk) { $0.lines[0].type("Pasta") }
    let idea = try #require(try desk.context.fetch(SharedMealIdea.fetchRequest()).first)
    let person = try #require(try desk.context.fetch(SharedMealPerson.fetchRequest()).first)
    let entry = try #require(try desk.context.fetch(SharedMealEntry.fetchRequest()).first)
    let planner = try #require(idea.planner)
    #expect(described(idea, .inserted) == "added \"Pie\" to Ideas")
    #expect(described(idea, .updated, ["link"]) == "edited \"Pie\" in Ideas")
    for object in [idea, person, entry] as [NSManagedObject] { #expect(described(object, .updated, ["sortOrder"]) == nil) }
    // Core Data marks the planner changed for everything added to it.
    #expect(described(planner, .updated, ["entries", "ideas"]) == nil)
    #expect(described(planner, .updated, ["name"]) == "updated Meals")
    #expect(described(planner, .inserted) == "shared Meals")
    let description = MealTrackerModule.describeSharedChange(idea, SharedObjectChange(kind: .inserted))
    #expect(description?.rootID == planner.objectID && description?.rootTitle == "Meals")
}
