import Core
import CoreData
import Foundation
import Testing
@testable import MealTracker

private func facts(
    _ id: String, _ age: Double, theirs: Bool = false, editable: Bool = true, sharedByMe: Bool? = false, empty: Bool = false, invited: Bool = false
) -> MealPlanFacts {
    MealPlanFacts(
        id: id, createdAt: Date(timeIntervalSince1970: age), isTheirs: theirs, isEditable: editable, isSharedByMe: sharedByMe, isEmpty: empty, isInvitedTo: invited
    )
}

/// A planner in the store of what others share with this device.
@MainActor
private func sharedPlanner(_ desk: MealDesk, _ name: String = "Theirs", createdAt: Date = .now) throws -> SharedMealPlanner {
    let container = try #require(desk.container)
    let store = try #require(container.persistentStoreCoordinator.persistentStores.first { $0 != container.privatePersistentStore })
    let planner = SharedMealPlanner(context: desk.context, name: name)
    planner.createdAt = createdAt
    desk.context.assign(planner, to: store)
    try desk.context.save()
    return planner
}

@MainActor
private func household(_ desk: MealDesk) -> MealHousehold { MealHousehold(in: desk.context, container: desk.container) }

// MARK: - Which one is the household

@Test func onePlanOfYourOwnIsTheHousehold() {
    #expect(MealHouseholdChoice([]).home == nil)
    let choice = MealHouseholdChoice([facts("a", 1)])
    #expect(choice.home == "a" && choice.visible == ["a"] && !choice.isJoined && choice.outside.isEmpty)
}

@Test func joiningSomeoneLeavesAPlanOnlyYouSeeOutOfIt() {
    let choice = MealHouseholdChoice([facts("mine", 1), facts("theirs", 2, theirs: true)])
    #expect(choice.home == "theirs")
    #expect(choice.visible == ["theirs"])
    #expect(choice.outside == ["mine"])
    #expect(choice.isJoined && !choice.isWaiting)
    // Until the share's been looked up, nothing's said about it.
    #expect(MealHouseholdChoice([facts("mine", 1, sharedByMe: nil), facts("theirs", 2, theirs: true)]).outside.isEmpty)
    #expect(MealHouseholdChoice([facts("mine", 1, empty: true), facts("theirs", 2, theirs: true)]).outside.isEmpty)
}

@Test func twoWhoSharedWithEachOtherSettleOnOnePlan() {
    let hers = MealHouseholdChoice([facts("a", 1, sharedByMe: true), facts("b", 2, theirs: true)])
    let his = MealHouseholdChoice([facts("a", 1, theirs: true), facts("b", 2, sharedByMe: true)])
    #expect(hers.home == "a" && his.home == "a")
    #expect(hers.visible == ["a", "b"] && his.visible == ["a", "b"])
    #expect(hers.outside.isEmpty && his.outside.isEmpty)
}

@Test func anEmptyPlanNeverTakesTheNewMeals() {
    #expect(MealHouseholdChoice([facts("a", 1, empty: true), facts("b", 2)]).home == "b")
    #expect(MealHouseholdChoice([facts("a", 1, theirs: true, empty: true), facts("b", 2, theirs: true)]).home == "b")
    // The one people are in comes first, whatever's in it.
    let choice = MealHouseholdChoice([facts("a", 1), facts("b", 2, sharedByMe: true, empty: true)])
    #expect(choice.home == "b" && choice.outside == ["a"] && choice.visible == ["a", "b"])
}

/// Moving it out would leave whoever's been invited to join an empty one.
@Test func aPlanSomeoneIsInvitedToIsTheHouseholdAndNeverEmptied() {
    let one = MealHouseholdChoice([facts("a", 1), facts("b", 2, empty: true, invited: true)])
    #expect(one.home == "b" && one.outside == ["a"])
    let both = MealHouseholdChoice([facts("a", 1, invited: true), facts("b", 2, invited: true)])
    #expect(both.home == "a" && both.outside.isEmpty)
    // A household they've joined still comes first, and only copies.
    let joined = MealHouseholdChoice([facts("a", 1, invited: true), facts("b", 2, theirs: true)])
    #expect(joined.home == "b" && joined.outside == ["a"])
    // Only one side knows who's invited, so it can't decide between two shared ones.
    #expect(MealHouseholdChoice([facts("a", 1, theirs: true), facts("b", 2, sharedByMe: true, invited: true)]).home == "a")
}

@Test func aHouseholdToLookAtTakesNothingNew() {
    let looking = facts("theirs", 2, theirs: true, editable: false)
    #expect(MealHouseholdChoice([looking]).home == nil)
    #expect(MealHouseholdChoice([looking]).visible == ["theirs"])
    let both = MealHouseholdChoice([facts("mine", 1), looking])
    #expect(both.home == "mine" && both.visible == ["mine", "theirs"] && !both.isJoined)
}

@Test func waitingIsForWhatWasSharedWithYou() {
    #expect(!MealHouseholdChoice([facts("a", 1, empty: true)]).isWaiting)
    #expect(MealHouseholdChoice([facts("a", 1), facts("b", 2, theirs: true, empty: true)]).isWaiting)
    #expect(!MealHouseholdChoice([facts("a", 1, sharedByMe: true), facts("b", 2, theirs: true, empty: true)]).isWaiting)
}

// MARK: - In the store

@MainActor
@Test func newMealsGoInTheHouseholdYouJoined() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Mine") }
    desk.addIdeas([MealIdeaDraft(title: "Pie")])
    let theirs = try sharedPlanner(desk)
    let lunch = MealSlotRef(day: monday, slot: .lunch)
    try edit(desk, lunch) { draft in
        draft.lines[0].type("Ours")
        draft.addException()
        draft.addPerson("Mia", to: draft.lines[0].id, among: [])
        draft.lines[0].type("Toast")
    }
    #expect(desk.addIdeas([MealIdeaDraft(title: "Pie")]) == 1, "Having it in your own plan isn't having it in theirs")
    desk.mark(dinner, as: .notNeeded)
    #expect(theirs.entries?.count == 3 && theirs.people?.count == 1 && theirs.ideas?.count == 1)
    for part in [theirs.entries ?? [], theirs.people ?? [], theirs.ideas ?? []] as [Set<NSManagedObject>] {
        #expect(part.allSatisfy { $0.objectID.persistentStore == theirs.objectID.persistentStore })
    }
    #expect(try lines(desk) == ["Not at home"], "Your own plan is left out")
    #expect(try desk.context.count(for: SharedMealPlanner.fetchRequest()) == 2)

    desk.clear(dinner)
    #expect(try desk.context.fetch(SharedMealEntry.fetchRequest()).contains { $0.title == "Mine" }, "And left alone")
    let entries = try desk.context.fetch(SharedMealEntry.fetchRequest())
    #expect(MealTrackerModule.homeDetail(entries: entries, container: desk.container, asOf: monday.date()) == "Tonight isn't planned")
}

@MainActor
@Test func leavingShowsYourOwnPlanAgain() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Mine") }
    let theirs = try sharedPlanner(desk)
    #expect(try lines(desk).isEmpty)
    // What `leaveShareInBackground`'s purge does to this device's copy.
    desk.context.delete(theirs)
    try desk.context.save()
    #expect(try lines(desk) == ["Mine"])
}

@MainActor
@Test func anEmptySharedHouseholdIsNotAnUnplannedWeek() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Mine") }
    #expect(MealTrackerModule.homeDetail(entries: [], container: desk.container, asOf: monday.date()) == "Plan the week's meals")
    _ = try sharedPlanner(desk)
    let entries = try desk.context.fetch(SharedMealEntry.fetchRequest())
    #expect(MealTrackerModule.homeDetail(entries: entries, container: desk.container, asOf: monday.date()) == "No shared meals yet")
    #expect(try shelf(desk).household.choice.isWaiting)
}

@MainActor
@Test func nothingIsBroughtInBeforeTheHouseholdHasArrived() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Mine") }
    let theirs = try sharedPlanner(desk)
    #expect(household(desk).waitingOn == theirs && !household(desk).canBringIn)
    #expect(desk.bringInOtherPlans() == nil)
    #expect(theirs.entries?.isEmpty != false)
    desk.addPerson("Mia")
    #expect(household(desk).waitingOn == nil)
    #expect(desk.bringInOtherPlans()?.meals.count == 1)
}

@MainActor
@Test func namingTheHouseholdSavesOnceAndStartsOneIfNeeded() throws {
    let desk = makeDesk()
    let saves = Saves(desk)
    defer { saves.stop() }
    desk.renameHousehold(to: "  ")
    #expect(household(desk).planners.isEmpty)
    desk.renameHousehold(to: " The Example House ")
    desk.renameHousehold(to: "The Example House")
    #expect(household(desk).home?.name == "The Example House")
    #expect(saves.changed.count == 1)

    let theirs = try sharedPlanner(desk)
    desk.renameHousehold(to: "Ours")
    #expect(theirs.name == "Ours" && household(desk).planners.count == 2)
}

// MARK: - Bringing a plan in

private func person(_ key: String, _ name: String, _ order: Double = 1) -> MealPerson {
    MealPerson(id: key, key: key, name: name, sortOrder: order)
}

private func planned(_ title: String, _ eaters: [MealEater] = [], _ state: MealState = .planned, slot: MealSlot = .dinner, order: Double = 1) -> PlannedMeal {
    PlannedMeal(id: UUID().uuidString, day: monday, slot: slot, title: title, state: state, eaters: eaters, sortOrder: order)
}

@Test func theSamePersonIsKnownByName() {
    let plan = MealPlanContents(
        people: [person("1", "MÍA"), person("2", "Ada", 2), person("3", "ada", 3)],
        meals: [planned("Toast", [MealEater(key: "1", name: "Mia"), MealEater(key: "gone", name: "Nora")]), planned("Soup", [MealEater(key: "2", name: ""), MealEater(key: "3", name: "")])]
    )
    let bringIn = MealBringIn(from: plan, into: MealPlanContents(people: [person("h", "Mia")]))
    #expect(bringIn.people == [MealEater(key: "2", name: "Ada")])
    let eaters = Dictionary(uniqueKeysWithValues: bringIn.meals.map { ($0.title, $0.eaters) })
    #expect(eaters["Toast"] == [MealEater(key: "h", name: "Mia"), MealEater(key: "gone", name: "Nora")])
    #expect(eaters["Soup"] == [MealEater(key: "2", name: "Ada")], "Two of one person is one eater")
}

@Test func whatIsThereAlreadyIsNotAddedAgain() {
    let plan = MealPlanContents(
        meals: [
            planned("pasta "), planned("Pizza", order: 2), planned("PIZZA", order: 3), planned("", [], .undecided),
            planned("Pasta", slot: .lunch), planned("", [], .notNeeded),
        ],
        ideas: [MealIdea(id: "1", title: "Flat bread"), MealIdea(id: "2", title: "Pie"), MealIdea(id: "3", title: "pie")]
    )
    let there = MealPlanContents(meals: [planned("Pasta", order: 4)], ideas: [MealIdea(id: "4", title: "Flatbread")])
    let bringIn = MealBringIn(from: plan, into: there)
    #expect(Set(bringIn.meals.map { "\($0.slot.rawValue) \($0.title)\($0.state.label)" }) == ["dinner Pizza", "dinner Not at home", "lunch Pasta"])
    #expect(bringIn.meals.filter { $0.slot == .dinner }.allSatisfy { $0.sortOrder > 4 })
    #expect(bringIn.ideas.map(\.title) == ["Pie"])
    #expect(bringIn.summary == "3 meals & 1 idea")
    #expect(MealBringIn(from: there, into: there).isEmpty)
}

/// What's brought in by moving is deleted where it was.
@Test func movingAPlanLosesNoDetails() {
    let mia = MealEater(key: "1", name: "Mia")
    var noted = planned("Pizza")
    noted.notes = "Half the cheese"
    let plan = MealPlanContents(
        people: [person("1", "Mia")],
        meals: [planned("Pasta", [mia]), noted, planned("Soup")],
        ideas: [
            MealIdea(id: "1", title: "Pie", link: "https://example.com/pie"), MealIdea(id: "2", title: "Curry", variants: ["Lentil"]),
            MealIdea(id: "3", title: "Stew"),
        ]
    )
    let there = MealPlanContents(
        people: [person("h", "Mia")],
        meals: [planned("Pasta"), planned("Pizza"), planned("Soup")],
        ideas: [MealIdea(id: "4", title: "Pie"), MealIdea(id: "5", title: "Curry", variants: ["lentil", "Chickpea"]), MealIdea(id: "6", title: "Stew", notes: "Slow")]
    )
    #expect(MealBringIn(from: plan, into: there).summary == "", "A copy leaves the original where it was")
    let moved = MealBringIn(from: plan, into: there, keepingDetails: true)
    #expect(Set(moved.meals.map(\.title)) == ["Pasta", "Pizza"])
    #expect(moved.meals.first { $0.title == "Pasta" }?.eaters.map(\.key) == ["h"])
    #expect(moved.ideas.map(\.title) == ["Pie"])
    #expect(MealBringIn(from: there, into: there, keepingDetails: true).isEmpty)
}

@MainActor
@Test func bringingYourPlanIntoTheirsCopiesItInOneSave() throws {
    let desk = makeDesk()
    for name in ["mia", "Ada"] { desk.addPerson(name) }
    let mia = try #require(try shelf(desk).roster.people.first).eater
    try edit(desk) { draft in
        draft.lines[0].type("Pasta")
        draft.addException()
        draft.toggle(mia, on: draft.lines[0].id)
        draft.lines[0].type("Toast")
        draft.lines[0].notes = "No crusts"
    }
    desk.addIdeas([MealIdeaDraft(title: "Pie", category: "Baking", variantsText: "Apple\nCherry")])
    #expect(desk.bringInOtherPlans() == nil, "There's nowhere to bring it")

    let theirs = try sharedPlanner(desk)
    desk.addPerson("Mia")
    let saves = Saves(desk)
    defer { saves.stop() }
    #expect(household(desk).bringIn?.summary == "2 meals, 1 person & 1 idea")
    #expect(desk.bringInOtherPlans() != nil)
    #expect(saves.changed.count == 1)
    #expect(try lines(desk) == ["Mia: Toast", "Everyone else: Pasta"])
    #expect(try shelf(desk).roster.people.map(\.name) == ["Mia", "Ada"])
    #expect(try shelf(desk).plan(dinner).lines[0].notes == "No crusts")
    #expect(try shelf(desk).ideas.map(\.variants) == [["Apple", "Cherry"]])
    #expect(theirs.entries?.allSatisfy { $0.objectID.persistentStore == theirs.objectID.persistentStore } == true)

    // Yours is as it was, and a second time adds nothing.
    let mine = try #require(household(desk).outside.first)
    #expect(mine.entries?.count == 2 && mine.people?.count == 2 && mine.ideas?.count == 1)
    _ = desk.bringInOtherPlans()
    #expect(saves.changed.count == 1)
}

@MainActor
@Test func aSecondPlanOfYourOwnIsMovedNotDoubled() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Pasta") }
    desk.addPerson("Mia")
    // What a second device made before the first one's plan reached it.
    let second = SharedMealPlanner(context: desk.context, name: "Meals")
    desk.context.assign(second, to: try #require(desk.container?.privatePersistentStore))
    for title in ["Pasta", "Pizza"] { SharedMealEntry(day: monday, slot: .dinner, planner: second).title = title }
    _ = SharedMealPerson(name: "Mia", planner: second)
    try desk.context.save()
    #expect(try lines(desk).count == 3, "Nothing of theirs is hidden before they've said")
    #expect(household(desk).bringsInByMoving)

    desk.bringInOtherPlans()
    #expect(try lines(desk).sorted() == ["Pasta", "Pizza"])
    #expect(try shelf(desk).roster.people.count == 1)
    #expect(household(desk).bringIn == nil)
}

// MARK: - What it says

@Test func aHouseholdIsNamedAfterWhoeverSharedIt() {
    #expect(MealHouseholdTitle("Meals").text == "Your household")
    #expect(MealHouseholdTitle("Meals", isTheirs: true, owner: "Mia").text == "Mia's household")
    #expect(MealHouseholdTitle(" ", isTheirs: true, owner: "").text == "The shared household")
    #expect(MealHouseholdTitle("The Example House", isTheirs: true, owner: "Mia").text == "The Example House")
    #expect(MealHouseholdTitle("Meals", isTheirs: true).sharedBy == "Shared with you")
}

@Test func someoneInvitedIsNotYetInIt() {
    #expect(MealMember(name: "Mia", isOwner: true, isYou: true).title == "You")
    #expect(MealMember(name: "Mia", isOwner: true).detail == "Owner")
    #expect(MealMember(name: "Leo", hasJoined: false, isViewOnly: true).detail == "Hasn't joined yet")
    #expect(MealMember(hasJoined: false).title == "Someone invited")
    #expect(MealMember(name: "Leo").detail == nil)
}

@Test func nothingIsSharedBeforeThereIsSomethingInIt() {
    let new = MealHouseholdSetup(hasName: true, hasPeople: false, isEmpty: true)
    #expect(!new.canInvite)
    #expect(new.steps.map(\.isDone) == [true, false, false])
    #expect(MealHouseholdSetup(hasName: false, hasPeople: true, isEmpty: false).canInvite)
}

@Test func theOfferIsMadeOnceAndNotWhileWaiting() {
    let bringIn = MealBringIn(from: MealPlanContents(meals: [planned("Pasta")]), into: MealPlanContents())
    let joined = MealHouseholdChoice([facts("mine", 1), facts("theirs", 2, theirs: true)])
    let waiting = MealHouseholdChoice([facts("mine", 1), facts("theirs", 2, theirs: true, empty: true)])
    func notice(_ choice: MealHouseholdChoice, isDownloading: Bool = false, _ bringIn: MealBringIn?, isAnswered: Bool = false) -> MealHouseholdNotice? {
        .current(household: "Mia's household", choice: choice, isDownloading: isDownloading, bringIn: bringIn, isAnswered: isAnswered)
    }
    guard case .offer(let title, let message) = notice(joined, bringIn) else { Issue.record("No offer"); return }
    #expect(title == "You're in Mia's household" && message.contains("1 meal from your own plan"))
    #expect(notice(joined, bringIn, isAnswered: true) == nil)
    #expect(notice(joined, MealBringIn(from: MealPlanContents(), into: MealPlanContents())) == nil)
    #expect(notice(MealHouseholdChoice([facts("a", 1), facts("b", 2)]), bringIn) == nil, "Their own two plans aren't a household they joined")
    guard case .waiting(let arriving, _) = notice(waiting, isDownloading: true, bringIn, isAnswered: true) else { Issue.record("Not waiting"); return }
    #expect(arriving == "Downloading Mia's household")
    guard case .waiting = notice(waiting, bringIn) else { Issue.record("Not waiting"); return }
}

#if DEBUG
@MainActor
@Test func theJoinedSeedIsSomeoneElsesHousehold() throws {
    let desk = makeDesk()
    MealDebugSeed.run(context: desk.context, container: desk.container, asOf: noon("2026-12-22"), calendar: calendar(), isJoined: true)
    let household = household(desk)
    #expect(household.choice.isJoined && household.home?.name == "The Example House")
    #expect(household.bringIn?.summary == "2 meals, 1 person & 1 idea")
}
#endif
