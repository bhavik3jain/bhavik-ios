import Foundation
import Testing
@testable import MealTracker

let mia = MealEater(key: "mia", name: "Mia")
let leo = MealEater(key: "leo", name: "Leo")
let nora = MealEater(key: "nora", name: "Nora")
let household = MealRoster([mia, leo, nora].enumerated().map { MealPerson(id: $1.key, key: $1.key, name: $1.name, sortOrder: Double($0)) })

private nonisolated(unsafe) var serial = 0
private let serialLock = NSLock()

func meal(_ title: String, _ key: String, _ slot: MealSlot = .dinner, for eaters: [MealEater] = [], state: MealState = .planned, order: Double = 0) -> PlannedMeal {
    let id = serialLock.withLock { serial += 1; return serial }
    return PlannedMeal(id: String(format: "%05d", id), day: day(key), slot: slot, title: title, state: state, eaters: eaters, sortOrder: order)
}

private func sentences(_ meals: [PlannedMeal], roster: MealRoster = household) -> [String] {
    MealSlotPlan(day: day("2026-12-21"), slot: .dinner, meals: meals, roster: roster).lines.map(\.sentence)
}

// MARK: - A slot

@Test func aMealForEveryoneIsOneLine() {
    #expect(sentences([meal("Pasta", "2026-12-21"), meal("Soup", "2026-12-22"), meal("Toast", "2026-12-21", .lunch)]) == ["Pasta"])
    #expect(sentences([]).isEmpty)
}

@Test func exceptionsComeFirstAndTheRestAreEveryoneElse() {
    #expect(sentences([
        meal("Curry + Rice", "2026-12-21"),
        meal("Toast", "2026-12-21", for: [nora]),
        meal("Burrito bowl", "2026-12-21", for: [leo, mia]),
    ]) == ["Mia & Leo: Burrito bowl", "Nora: Toast", "Everyone else: Curry + Rice"])
    #expect(sentences([
        meal("", "2026-12-21", for: [mia], state: .notNeeded),
        meal("", "2026-12-21", state: .undecided),
    ]) == ["Mia: Not at home", "Everyone else: Not decided"])
}

@Test func twoDevicesMealsForEveryoneAreBothShown() {
    #expect(sentences([meal("Pasta", "2026-12-21", order: 1), meal("Pizza", "2026-12-21", order: 1)]) == ["Pasta", "Pizza"])
}

@Test func namingTheWholeHouseholdIsEveryone() {
    #expect(sentences([meal("Pasta", "2026-12-21", for: [mia, leo, nora])]) == ["Pasta"])
    #expect(sentences([meal("Pasta", "2026-12-21", for: [mia, leo])]) == ["Mia & Leo: Pasta"])
    #expect(sentences([meal("Pasta", "2026-12-21", for: [mia, leo, nora]), meal("Pizza", "2026-12-21")]) == ["Mia, Leo & Nora: Pasta", "Everyone else: Pizza"])
}

/// Someone who has left is left out, unless that leaves the meal with nobody:
/// it would then have read as everyone's.
@Test func someoneRemovedIsRememberedOnlyWhereTheMealWasTheirs() {
    let sam = MealEater(key: "sam", name: "Sam")
    #expect(sentences([meal("Toast", "2026-12-21", for: [sam, mia]), meal("Pasta", "2026-12-21")]) == ["Mia: Toast", "Everyone else: Pasta"])
    #expect(sentences([meal("Toast", "2026-12-21", for: [sam])]) == ["Sam: Toast"])
    #expect(sentences([meal("Toast", "2026-12-21", for: [MealEater(key: "x", name: "")])]) == ["Someone: Toast"])
}

@Test func aRenamedPersonGoesByTheirNewName() {
    #expect(sentences([meal("Toast", "2026-12-21", for: [MealEater(key: "mia", name: "Old name")])]) == ["Mia: Toast"])
}

@Test func eatersReadBackAndRubbishIsNobody() {
    #expect(MealEater.encode([]) == "")
    #expect(MealEater.decode(MealEater.encode([mia, leo])) == [mia, leo])
    #expect(MealEater.decode("[\"mia\"]") == [MealEater(key: "mia", name: "")])
    #expect(MealEater.decode("{oops").isEmpty)
}

@Test func anUnknownSlotIsDinnerAndAnUntitledMealUndecided() {
    #expect(MealSlot(raw: "brunch") == .dinner)
    #expect(MealState(raw: "whatever", title: "Pasta") == .planned)
    #expect(MealState(raw: "planned", title: " ") == .undecided)
    #expect(MealState(raw: "notNeeded", title: "") == .notNeeded)
}

@Test func aBoardIsSevenDaysOfThreeMeals() {
    let board = MealBoard([meal("Pasta", "2026-12-21"), meal("Old", "2026-12-14")], week: MealWeek(containing: day("2026-12-21")), roster: household, today: day("2026-12-22"))
    #expect(board.slots.count == 21)
    #expect(board.days.filter(\.isToday).map(\.day) == [day("2026-12-22")])
    #expect(board.days.count(where: \.isPast) == 2)
    #expect(board.slots.filter { !$0.isEmpty }.map(\.sentence) == ["Pasta"])
}

// MARK: - Leftovers

@Test func lunchIsOfferedLastNightsDinner() {
    let meals = [meal("Curry", "2026-12-20"), meal("Toast", "2026-12-20", for: [mia]), meal("", "2026-12-20", for: [leo], state: .notNeeded)]
    let lunch = MealSlotRef(day: day("2026-12-21"), slot: .lunch)
    func offered(_ eaters: [MealEater] = [], _ meals: [PlannedMeal]) -> String? { MealLeftovers.title(for: lunch, eaters: eaters, meals: meals, roster: household) }
    #expect(offered([], meals) == "Curry")
    #expect(offered([mia], meals) == "Toast", "Their own")
    #expect(offered([nora], meals) == "Curry")
    #expect(offered([leo], meals) == nil, "Out last night")
    #expect(offered([], [meal("", "2026-12-20", state: .undecided)]) == nil)
    #expect(MealLeftovers.title(for: MealSlotRef(day: day("2026-12-21"), slot: .dinner), meals: meals, roster: household) == nil)
}

// MARK: - Copy last week

@Test func copyingFillsOnlyTheEmptySlots() {
    let meals = [
        meal("Pasta", "2026-12-14"),
        meal("Toast", "2026-12-15", .lunch, for: [mia, MealEater(key: "gone", name: "Sam")], order: 1),
        meal("Soup", "2026-12-15", .lunch, order: 2),
        meal("", "2026-12-16", state: .notNeeded),
        meal("", "2026-12-17", state: .undecided),
        meal("Curry", "2026-12-18", for: [MealEater(key: "gone", name: "Sam")]),
        meal("Pizza", "2026-12-19"), meal("Pizza", "2026-12-19"),
        meal("Already", "2026-12-21"),
    ]
    let week = MealWeek(containing: day("2026-12-21"))
    let copies = MealCopy.plan(into: week, meals: meals, roster: household, today: day("2026-12-20"))
    #expect(copies.map(\.ref.id) == ["2026-12-22.lunch", "2026-12-22.lunch", "2026-12-23.dinner", "2026-12-26.dinner"])
    #expect(copies.map(\.title) == ["Toast", "Soup", "", "Pizza"])
    #expect(copies[0].eaters == [mia])
    #expect(copies[2].state == .notNeeded)
    // Days gone by keep what was, or wasn't, eaten.
    #expect(MealCopy.plan(into: week, meals: meals, roster: household, today: day("2026-12-24")).map(\.title) == ["Pizza"])
    #expect(MealCopy.plan(into: week.next.next, meals: meals, roster: household, today: day("2026-12-20")).isEmpty)
}

// MARK: - History

@Test func pastWeeksAreNewestFirstAndOnlyThoseWithSomething() {
    let meals = [
        meal("Now", "2026-12-21"), meal("Later", "2027-01-05"),
        meal("Pasta", "2026-12-19"), meal("Tacos", "2026-12-13"), meal("Soup", "2026-12-14", .lunch), meal("tacos", "2026-12-15"),
        meal("", "2026-11-30", state: .notNeeded),
    ]
    let weeks = MealHistory.weeks(meals, roster: household, today: day("2026-12-22"))
    #expect(weeks.map(\.id) == ["2026-12-13", "2026-11-29"])
    #expect(weeks.map(\.summary) == ["Tacos, Pasta, Soup", "Nothing at home"])
}

@Test func aLongSummaryIsCutShort() {
    let days = MealWeek(containing: day("2026-12-13")).days
    func summary(_ count: Int) -> String {
        let meals = zip("ABCDEFG", days).prefix(count).map { meal(String($0), $1.key) }
        return MealHistory.weeks(meals, roster: household, today: day("2026-12-22"))[0].summary
    }
    #expect(summary(5) == "A, B, C, D, E")
    #expect(summary(7) == "A, B, C, D and 3 more")
}

@Test func searchFindsEveryDayAMealWasHad() {
    let meals = [
        meal("Lentil Soup", "2026-12-01"), meal("Pasta", "2026-12-01", .lunch),
        meal("Tomato soup", "2026-12-19", .lunch), meal("Miso Soup", "2026-12-19", for: [mia]), meal("Rice", "2026-12-19"),
        meal("Soup", "2026-12-30"),
    ]
    let hits = MealHistory.search(" SOUP ", in: meals, roster: household, today: day("2026-12-22"))
    #expect(hits.map(\.title) == ["Miso Soup", "Tomato soup", "Lentil Soup"], "Not the one still to come")
    #expect(hits.map(\.label) == ["Mia", nil, nil])
    #expect(MealHistory.search("soup lentil", in: meals, roster: household, today: day("2026-12-22")).count == 1)
    #expect(MealHistory.search("  ", in: meals, roster: household, today: day("2026-12-22")).isEmpty)
}

// MARK: - Last had

@Test func anIdeaWasLastHadWheneverItWasOnThePlate() {
    let uses = MealUses([
        meal("Pasta + Garlic Bread", "2026-12-10"), meal("pasta (Pesto)", "2026-12-01"), meal("Curry + Rice (Chickpea)", "2026-12-15"),
        meal("Pasta", "2026-12-24"), meal("Pastasciutta", "2026-12-20"),
    ], today: day("2026-12-22"))
    #expect(uses.use(of: "Pasta") == .init(last: day("2026-12-10"), next: day("2026-12-24")))
    #expect(uses.use(of: "Curry + Rice").last == day("2026-12-15"))
    #expect(uses.use(of: "Curry + Bread").last == nil)
    #expect(uses.use(of: "") == .init())
    #expect(uses.caption(for: "Tacos") == "Not had yet")
    #expect(uses.caption(for: "Curry + Rice") == "Last had 7 days ago")
    #expect(uses.caption(for: "Pasta", calendar: calendar(), locale: us) == "Last had 12 days ago · Planned for Thu, Dec 24")
}

@Test func lastHadInWords() {
    func ago(_ key: String) -> String { MealUses.ago(day(key), today: day("2026-12-22"), calendar: calendar(), locale: us) }
    #expect(ago("2026-12-22") == "Planned for today")
    #expect(ago("2026-12-21") == "Last had yesterday")
    #expect(ago("2026-12-08") == "Last had 2 weeks ago")
    #expect(ago("2026-08-02") == "Last had Sun, Aug 2, 2026")
}

// MARK: - From outside

@Test func theHomeLineIsTonight() {
    func detail(_ meals: [PlannedMeal]) -> String { MealGlance(meals, roster: household, asOf: noon("2026-12-21"), calendar: calendar()).homeDetail }
    #expect(detail([]) == "Plan the week's meals")
    #expect(detail([meal("Soup", "2026-12-20")]) == "Tonight isn't planned")
    #expect(detail([meal("Pasta", "2026-12-21")]) == "Tonight: Pasta")
    #expect(detail([meal("Toast", "2026-12-21", for: [mia]), meal("Pasta", "2026-12-21")]) == "Tonight: Pasta")
    #expect(detail([meal("Toast", "2026-12-21", for: [mia]), meal("", "2026-12-21", state: .notNeeded)]) == "Tonight: Toast for Mia")
    #expect(detail([meal("", "2026-12-21", state: .notNeeded)]) == "Tonight: not at home")
    #expect(detail([meal("", "2026-12-21", state: .undecided)]) == "Tonight: not decided")
}

@Test func theCardCountsDinnersSettled() {
    let glance = MealGlance([
        meal("Pasta", "2026-12-20"), meal("", "2026-12-21", state: .notNeeded), meal("", "2026-12-22", state: .undecided),
        meal("Lunch", "2026-12-23", .lunch), meal("Next week", "2026-12-27"),
    ], roster: household, asOf: noon("2026-12-21"), calendar: calendar())
    #expect(glance.settledDinners == 2)
    #expect(glance.lunch.summary == "Not planned")
    #expect(glance.tomorrow.summary == "Not decided")
}

// MARK: - The editor's draft

private func draft(_ meals: [PlannedMeal] = []) -> MealSlotDraft {
    MealSlotDraft(MealSlotPlan(day: day("2026-12-21"), slot: .dinner, meals: meals, roster: household))
}

@Test func aDraftAlwaysHasALineForEveryone() {
    #expect(draft().rest.count == 1)
    var draft = draft([meal("Toast", "2026-12-21", for: [mia])])
    #expect(draft.lines.map(\.isForTheRest) == [false, true])
    draft.addException()
    #expect(draft.lines.map(\.isForTheRest) == [false, false, true], "Everyone else stays last")
    draft.remove(draft.rest[0].id)
    #expect(draft.rest.count == 1)
}

@Test func nobodyIsOnTwoLines() {
    var draft = draft()
    draft.addException()
    draft.addException()
    let (first, second) = (draft.lines[0].id, draft.lines[1].id)
    draft.toggle(mia, on: first)
    draft.toggle(leo, on: first)
    draft.toggle(mia, on: second)
    #expect(draft.lines.map(\.eaters) == [[leo], [mia], []])
    draft.toggle(mia, on: second)
    #expect(draft.lines[1].eaters.isEmpty)
}

@Test func aNewNameJoinsTheLineOnce() {
    var draft = draft()
    draft.addException()
    let id = draft.lines[0].id
    draft.addPerson(" Sam ", to: id, among: [mia])
    draft.addPerson("sam", to: id, among: [mia])
    draft.addPerson("MIA", to: id, among: [mia])
    draft.addPerson(" ", to: id, among: [mia])
    #expect(draft.newPeople.map(\.name) == ["Sam"])
    #expect(draft.lines[0].eaters.map(\.name) == ["Sam", "Mia"])
}

@Test func anExceptionNeedsSomebodyAndAMeal() {
    var draft = draft()
    draft.addException()
    #expect(draft.problem == nil, "An untouched line is just left out")
    draft.lines[0].type("Toast")
    #expect(draft.problem == "Pick who's having something different.")
    draft.toggle(mia, on: draft.lines[0].id)
    #expect(draft.problem == nil)
    draft.lines[0].type("")
    #expect(draft.problem == "Say what Mia is having.")
    draft.lines[0].toggle(.notNeeded)
    #expect(draft.problem == nil)
}

@Test func typingAMealPlansIt() {
    var line = draft().lines[0]
    line.type("Pasta")
    line.toggle(.undecided)
    #expect(line.savedTitle == "")
    line.toggle(.undecided)
    #expect(line.savedTitle == "Pasta", "Still there on second thoughts")
    line.toggle(.notNeeded)
    line.type("Pasta")
    #expect(line.state == .notNeeded, "A field saying what it already said isn't typing")
    line.type("Pizza")
    #expect(line.state == .planned)
}
