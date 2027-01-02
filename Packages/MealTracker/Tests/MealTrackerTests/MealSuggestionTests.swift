import Core
import Foundation
import Testing
@testable import MealTracker

/// Tuesday 22 December, in the week of the 20th.
private let today = day("2026-12-22")
private let thisWeek = MealWeek(containing: today)
private let nextWeek = thisWeek.next

private func idea(_ title: String, _ category: String = "", _ variants: [String] = [], order: Double = 0) -> MealIdea {
    MealIdea(id: title, title: title, category: category, variants: variants, sortOrder: order)
}

private func engine(_ meals: [PlannedMeal], _ ideas: [MealIdea] = [], week: MealWeek = nextWeek, today: MealDay = today) -> MealSuggestionEngine {
    MealSuggestionEngine(meals: meals, ideas: ideas, roster: household, week: week, today: today)
}

private func slot(_ slots: [MealOpenSlot], _ key: String, _ slot: MealSlot = .dinner) throws -> MealOpenSlot {
    try #require(slots.first { $0.ref == MealSlotRef(day: day(key), slot: slot) })
}

/// Four weeks of dinners and lunches, different most days, pizza every Friday.
private let history: [PlannedMeal] = (1...28).flatMap { ago -> [PlannedMeal] in
    let day = today.adding(days: -ago)
    let isFriday = day.weekday == 6
    return [
        PlannedMeal(id: "d\(ago)", day: day, slot: .dinner, title: isFriday ? "Pizza" : "Dinner \(ago % 13)"),
        PlannedMeal(id: "l\(ago)", day: day, slot: .lunch, title: "Lunch \(ago % 11)"),
    ]
}

// MARK: - One dish

@Test func aDishIsItsPartsWhateverItsMadeWith() {
    #expect(MealDish("Pasta (Pesto) + Garlic Bread").parts == ["pasta", "garlic bread"])
    #expect(MealDish("Curry + Rice (Chickpea, Pea)").key == MealDish("rice + CURRY").key)
    #expect(MealDish("Curry (Chickpea, Pea)").parts == ["curry"] && MealDish("Curry (Pea)").variants == ["pea"])
    #expect(MealDish("(Leftovers)").parts == ["(leftovers)"])
    #expect(MealDish("Pasta").isPart(of: MealDish("Pasta + Salad")) && !MealDish("Pasta + Salad").isPart(of: MealDish("Pasta")))
    #expect(MealDish("Pasta + Salad").repeats(MealDish("Pasta + Garlic Bread")))
    #expect(!MealDish("Chilli + Rice").repeats(MealDish("Curry + Rice")))
    #expect(!MealDish("").isPart(of: MealDish("Pasta")))
}

// MARK: - Which slots

@Test func onlyOpenSlotsFromTodayOn() {
    let meals = [
        meal("Soup", "2026-12-22", .lunch),
        meal("", "2026-12-23", .lunch, state: .notNeeded),
        meal("", "2026-12-23", state: .undecided),
        // Not decided for the rest, and for nobody else.
        meal("", "2026-12-24", .lunch, for: [leo], state: .notNeeded), meal("", "2026-12-24", .lunch, state: .undecided),
        meal("Toast", "2026-12-24", for: [mia]),
    ]
    #expect(MealSuggestionEngine.openSlots(in: thisWeek, meals: meals, roster: household, today: today).map(\.id) == [
        "2026-12-22.dinner", "2026-12-23.dinner", "2026-12-24.lunch",
        "2026-12-25.lunch", "2026-12-25.dinner", "2026-12-26.lunch", "2026-12-26.dinner",
    ])
    #expect(MealSuggestionEngine.openSlots(in: thisWeek.previous, meals: meals, roster: household, today: today).isEmpty)
    #expect(MealSuggestionEngine.openSlots(in: nextWeek, meals: meals, roster: household, today: today).count == 14)
}

@Test func breakfastIsOnlySuggestedToWhoeverPlansIt() throws {
    func breakfasts(_ meals: [PlannedMeal], _ ideas: [MealIdea] = []) -> [MealOpenSlot] {
        engine(meals, ideas).suggest().filter { $0.ref.slot == .breakfast }
    }
    #expect(breakfasts(history, [idea("Waffles", "Quick")]).isEmpty)
    let porridge = [meal("Porridge", "2026-12-15", .breakfast), meal("Toast", "2026-12-16", .breakfast)]
    let had = breakfasts(history + porridge)
    #expect(!had.isEmpty && had.flatMap(\.candidates).allSatisfy { ["Porridge", "Toast"].contains($0.title) }, "Not last night's curry")
    #expect(had.allSatisfy { $0.pick != nil }, "No line for one with nothing to put in it")
    let filed = breakfasts(history, [idea("Yogurt", "Breakfast"), idea("Waffles", "Quick")])
    #expect(Set(filed.flatMap(\.candidates).map(\.title)) == ["Yogurt"])
    #expect(!engine(history, [idea("Yogurt", "Breakfast")]).suggest().contains { $0.ref.slot != .breakfast && $0.pick?.title == "Yogurt" })
}

@Test func anExtraIsNeitherOpenNorAHabit() {
    let snack = (1...3).map { PlannedMeal(id: "s\($0)", day: today.adding(days: -7 * $0), slot: .extra, title: "Crisps", slotKey: "k") }
    let slots = engine(history + snack).suggest()
    #expect(!slots.contains { $0.ref.slot == .extra })
    #expect(!slots.flatMap(\.candidates).contains { $0.title == "Crisps" })
}

@MainActor
@Test func aSuggestionBringsItsIdeasStepsUnlessTurnedDown() throws {
    let steps = [PrepStep(.soak, "beans", PrepStep.nightBefore), PrepStep(.chop, "", .before(minutes: 60))]
    var chilli = idea("Chilli")
    chilli.prep = steps
    var draft = MealSuggestionDraft(engine([], [chilli]).suggest())
    let ref = try #require(draft.accepted.first { $0.title == "Chilli" }?.ref)
    draft.toggle(steps[1].id, ref)
    let accepted = try #require(draft.accepted.first { $0.ref == ref })
    #expect(accepted.prep == [steps[0]])
    let desk = makeDesk()
    #expect(desk.add([accepted], today: today) == 1)
    let saved = try shelf(desk).plan(ref).meals[0].prep
    #expect(saved.isSame(as: [steps[0]]) && saved[0].id != steps[0].id, "A copy")
}

// MARK: - What it learns

@Test func aWeeklyHabitIsPutOnItsDayAndSaysSo() throws {
    let slots = engine(history).suggest()
    let friday = try slot(slots, "2027-01-01")
    #expect(friday.pick?.title == "Pizza")
    #expect(friday.pick?.reason == "Had for dinner on 4 of the last 4 Fridays")
    #expect(engine(history).basis == "From your last 4 weeks.")
}

@Test func nothingRepeatsInTheWeekOrSoonAfterItWasHad() {
    let planned = history + [meal("Tacos", "2026-12-29"), meal("Curry + Rice", "2026-12-26")]
    let ideas = [idea("Tacos"), idea("Curry + Rice"), idea("Risotto"), idea("Gnocchi")]
    let slots = engine(planned, ideas).suggest()
    let picks = slots.compactMap { slot in slot.pick.map { (slot.ref, $0) } }
    for (index, (ref, pick)) in picks.enumerated() {
        #expect(!picks.dropFirst(index + 1).contains { $0.1.dish.repeats(pick.dish) }, "\(pick.title) twice")
        #expect(pick.title != "Tacos", "Already in the week")
        for meal in planned where abs(meal.day.days(until: ref.day)) <= MealSuggestionEngine.gap {
            #expect(!MealDish(meal.title).repeats(pick.dish), "\(pick.title) on \(ref.id) is too soon")
        }
        if pick.dish.main == "curry" { #expect(ref.day > day("2026-12-31")) }
    }
    #expect(picks.count == 13)
}

@Test func favouritesAreMixedWithIdeasNotHadLately() {
    let ideas = (1...20).map { idea("Idea \($0)", order: Double($0)) }
    let picks = engine(history, ideas).suggest().compactMap(\.pick)
    let fresh = picks.count { $0.timesHad == 0 }
    #expect(picks.count == 14)
    #expect((4...6).contains(fresh), "\(fresh) of 14")
}

@Test func lunchesStayLunchesAndIdeasFollowTheOnesTheyreFiledWith() throws {
    let meals = (1...4).map { meal("Pancakes", today.adding(days: -7 * $0).key, .lunch) } + [meal("Lasagne", "2026-12-13")]
    let slots = engine(meals, [idea("Pancakes", "Quick"), idea("Waffles", "Quick"), idea("Lasagne", "Italian"), idea("Risotto", "Italian")]).suggest()
    for slot in slots {
        guard let title = slot.pick?.title else { continue }
        #expect(["Pancakes", "Waffles"].contains(title) == (slot.ref.slot == .lunch), "\(title) for \(slot.ref.slot)")
    }
    #expect(slots.compactMap(\.pick).count == 4)
}

@Test func aNightUsuallyOutIsProposedLastAndSaysSo() throws {
    let out = (0...2).map { meal("", day("2026-12-05").adding(days: 7 * $0).key, state: .notNeeded) }
    let slots = engine(history.filter { $0.day.weekday != 7 || $0.slot == .lunch } + out).suggest()
    #expect(try slot(slots, "2027-01-02").awayNote == "Not at home on 3 of the last 4 Saturdays")
    let draft = MealSuggestionDraft(slots)
    #expect(draft.rows.last?.isKept == false && draft.rows.dropLast().allSatisfy(\.isKept))
    #expect(!draft.accepted.contains { $0.ref.day == day("2027-01-02") && $0.ref.slot == .dinner })
}

@Test func someoneWhoUsuallyHasSomethingDifferentIsMentioned() throws {
    let different = [7, 14, 21].map { meal("Toast", day("2026-12-28").adding(days: -$0).key, for: [mia]) }
    let slots = engine(history + different).suggest()
    #expect(try slot(slots, "2026-12-28").differentNote == "Mia had something different on 3 of the last 4 Mondays")
    #expect(try slot(slots, "2026-12-29").differentNote == nil)
    #expect(!slots.contains { $0.candidates.contains { $0.title == "Toast" } }, "Hers isn't the household's")
}

@Test func plannedIsNotHad() throws {
    // Tonight's and Friday's are still to come.
    let meals = [meal("Ramen", "2026-12-08"), meal("Ramen", "2026-12-15"), meal("Ramen", "2026-12-22")]
    let tuesday = engine(meals).suggest().flatMap(\.candidates).first
    #expect(tuesday?.reason == "Had for dinner on 2 of the last 2 Tuesdays" || tuesday?.reason == "Had twice in the last 2 weeks")
    #expect(tuesday?.facts.contains { $0.contains("Last had") || $0.contains("Not had") } == false, "It's planned for tonight")
}

@Test func whatSomeoneHadOnTheirOwnIsTooSoonToo() {
    let meals = [meal("Ramen", "2026-12-26", for: [mia]), meal("Curry", "2026-12-30", for: [leo])]
    let slots = engine(meals, [idea("Ramen"), idea("Curry"), idea("Soup")]).suggest()
    for slot in slots {
        #expect(!slot.candidates.contains { $0.title == "Curry" }, "Leo's having it that week")
        #expect(!slot.candidates.contains { $0.title == "Ramen" } || slot.ref.day > day("2026-12-31"), "\(slot.ref.id)")
    }
}

@Test func everyoneWhoUsuallyHasSomethingDifferentIsMentioned() throws {
    let mondays = [7, 14, 21].map { day("2026-12-28").adding(days: -$0).key }
    let both = engine(history + mondays.map { meal("Toast", $0, for: [mia, leo]) }).suggest()
    #expect(try slot(both, "2026-12-28").differentNote == "Mia & Leo had something different on 3 of the last 4 Mondays")
    let uneven = engine(history + mondays.map { meal("Toast", $0, for: [mia]) } + (mondays + [day("2026-11-30").key]).map { meal("Wrap", $0, for: [leo]) }).suggest()
    #expect(try slot(uneven, "2026-12-28").differentNote
        == "Mia had something different on 3 of the last 4 Mondays, Leo on 4 of the last 4 Mondays")
}

/// It's worked out on the main thread as the sheet opens. Seven seconds once,
/// and half of one now; the limit leaves room for a slow machine.
@Test func yearsOfMealsAreNoSlower() {
    let meals = (1...1_100).flatMap { ago in
        MealSlot.daily.map { PlannedMeal(id: "\(ago)\($0)", day: today.adding(days: -ago), slot: $0, title: "Meal \(ago % 90) + Side \(ago % 7)") }
    }
    let ideas = (1...90).map { idea("Meal \($0)", "Kind \($0 % 8)", order: Double($0)) }
    let started = ContinuousClock.now
    let slots = engine(meals, ideas).suggest()
    let took = ContinuousClock.now - started
    #expect(slots.count == 21 && took < .seconds(4), "\(took)")
}

// MARK: - With less to go on

@Test func itSaysHowManyWeeksItUsed() {
    let week = history.filter { $0.day >= today.adding(days: -7) }
    #expect(engine(week).basis == "From 1 week of your meals.")
    #expect(engine(history.filter { $0.day >= today.adding(days: -14) }, [idea("Soup")]).basis == "From 2 weeks of your meals and your ideas.")
    #expect(engine(history.filter { $0.day >= today.adding(days: -14) }).suggest().flatMap(\.candidates).allSatisfy { !$0.reason.contains("last 4") })
}

@Test func ideasAloneAreEnoughAndNothingIsNothing() {
    let only = engine([], [idea("Soup"), idea("Stew")])
    #expect(only.basis == "From your ideas." && only.weeksUsed == 0)
    #expect(only.suggest().compactMap(\.pick).map(\.reason) == ["From your ideas, not had yet", "From your ideas, not had yet"])
    let empty = engine([])
    #expect(empty.hasNothing && empty.basis.isEmpty && empty.suggest().allSatisfy { $0.pick == nil })
}

// MARK: - Ideas

@Test func anIdeaTurnsToTheVariationHadLongestAgo() throws {
    let pasta = idea("Pasta", "Italian", ["Tomato", "Pesto", "Mushroom"])
    func title(_ meals: [PlannedMeal]) -> MealCandidate? { engine(meals, [pasta]).suggest().compactMap(\.pick).first }
    let had = [meal("Pasta (Tomato)", "2026-12-01"), meal("Pasta (Pesto) + Garlic Bread", "2026-12-08")]
    #expect(title(had)?.title == "Pasta (Mushroom)")
    #expect(title(had)?.facts.contains("No Pasta for 2 weeks") == true, "What's counted is pasta, not mushroom pasta")
    #expect(title(had + [meal("Pasta (Mushroom)", "2026-12-10")])?.title == "Pasta (Tomato)")
    #expect(title(had + [meal("Pasta", "2026-12-10")])?.title == "Pasta", "They don't say which any more")
}

@Test func aSideIsNotAMeal() {
    let meals = [meal("Soup + Garlic Bread", "2026-12-01")]
    let titles = engine(meals, [idea("Garlic Bread"), idea("Soup")]).suggest().flatMap(\.candidates).map(\.title)
    #expect(titles.contains("Soup") && !titles.contains("Garlic Bread"))
}

@Test func suggestAgainHasSomethingElseToSayAndIsOtherwiseTheSame() {
    let engine = engine(history, (1...30).map { idea("Idea \($0)", order: Double($0)) })
    let first = engine.suggest()
    #expect(first == engine.suggest())
    let seen = Dictionary(uniqueKeysWithValues: first.compactMap(\.pick).map { ($0.id, 1) })
    let again = Set(engine.suggest(seen: seen).compactMap { $0.pick?.id })
    #expect(again.intersection(seen.keys).count <= 2, "\(again.intersection(seen.keys))")
    let fixed = first[3]
    let chosen = first[0].candidates.last!
    let kept = engine.suggest(seen: seen, chosen: [fixed.ref: chosen])
    #expect(kept[3].pick == chosen && kept.count { $0.pick?.dish.repeats(chosen.dish) == true } == 1)
}

// MARK: - Looking it over

@Test func swappingGoesRoundWithoutRepeatingAnotherSlot() throws {
    var draft = MealSuggestionDraft(engine(history, (1...6).map { idea("Idea \($0)", order: Double($0)) }).suggest())
    let ref = draft.rows[2].ref
    let others = draft.rows.filter { $0.ref != ref }.compactMap { $0.candidate?.id }
    var seen: [String] = []
    for _ in 0..<30 {
        draft.swap(ref)
        let id = try #require(draft.rows[2].candidate?.id)
        #expect(!others.contains(id))
        if seen.contains(id) { break }
        seen.append(id)
    }
    #expect(seen.count > 2 && draft.rows[2].isChosen)
    #expect(draft.choices(for: ref).count <= MealSuggestionDraft.choiceCount)
    #expect(draft.choices(for: ref).allSatisfy { !others.contains($0.id) && $0.id != draft.rows[2].candidate?.id })
}

@Test func skippedAndFilledSlotsAreNotAdded() {
    var draft = MealSuggestionDraft(engine(history).suggest())
    let (first, second) = (draft.rows[0].ref, draft.rows[1].ref)
    draft.setKept(false, first)
    draft.keep(only: draft.rows.map(\.ref).filter { $0 != second })
    #expect(!draft.accepted.contains { $0.ref == first || $0.ref == second })
    #expect(draft.accepted.count == draft.rows.count - 1)
    // Picking something for a slot that was turned down is wanting it.
    if let choice = draft.choices(for: first).first { draft.choose(choice, for: first) }
    #expect(draft.accepted.contains { $0.ref == first })
}

// MARK: - What the model is told and answers

private func brief(wish: String = "", ideas count: Int = 30) -> (slots: [MealOpenSlot], brief: MealSuggestionBrief) {
    let slots = engine(history, (1...count).map { idea("Idea \($0)", "Italian", order: Double($0)) }).suggest()
    return (slots, MealSuggestionBrief(slots: slots, wish: wish, people: ["Mia", "Leo"]))
}

@Test func theBriefNumbersEveryMealOnceAndNamesNobody() {
    let (slots, brief) = brief(wish: "  something\nlighter ")
    let options = brief.slots.flatMap(\.options)
    #expect(options.map(\.number) == Array(1...options.count))
    #expect(zip(brief.slots, slots).allSatisfy { $0.options.first?.candidate == $1.pick })
    for (index, option) in options.enumerated() {
        #expect(!options.dropFirst(index + 1).contains { $0.candidate.dish.repeats(option.candidate.dish) })
    }
    let text = brief.prompt(maxTokens: 10_000)
    #expect(text.hasPrefix("They asked for: something lighter\n"))
    #expect(text.contains("Slot 1, Sunday lunch:\n1. "))
    #expect(!text.contains("Mia"))
    #expect(MealSuggestionBrief.clip(String(repeating: "ab ", count: 200)).count == 120)
}

@Test func theBriefIsCutToFit() {
    let (_, brief) = brief()
    let full = MealSuggestionBrief.estimatedTokens(brief.prompt(maxTokens: 10_000))
    for budget in [full - 1, full / 2, 300, 120] {
        let text = brief.prompt(maxTokens: budget)
        #expect(MealSuggestionBrief.estimatedTokens(text) <= budget)
        #expect(text.contains("Slot 1,"))
    }
    #expect(MealSuggestionBrief.promptBudget(contextSize: 0) == MealSuggestionBrief.promptBudget(contextSize: 4_096))
}

@Test func onlyASlotsOwnNumbersCount() {
    let (slots, brief) = brief()
    let second = brief.slots[0].options[1]
    let checked = brief.check([
        MealPick(slot: 1, meal: second.number, why: "A nice change. It always goes down well."),
        MealPick(slot: 1, meal: 1, why: "Again"),
        MealPick(slot: 2, meal: 1, why: "Slot one's"),
        MealPick(slot: 3, meal: 999, why: "None"),
        MealPick(slot: 99, meal: 1, why: "None"),
    ])
    #expect(checked == [slots[0].ref: MealCheckedPick(candidate: second.candidate, reason: "A nice change")])
    let draft = MealSuggestionDraft(slots, picks: checked)
    #expect(draft.rows[0].candidate == second.candidate && draft.rows[0].reason == "A nice change. \(second.candidate.reason)")
    #expect(draft.rows[1].candidate == slots[1].pick && draft.rows[1].reason == slots[1].pick?.reason)
}

@Test func aReasonGivenTwiceIsNoReason() {
    let (_, brief) = brief()
    let whys = ["Hearty and good", "hearty and  good", "Bright and crisp"]
    let checked = brief.check((0..<3).map { MealPick(slot: $0 + 1, meal: brief.slots[$0].options[0].number, why: whys[$0]) })
    #expect(brief.slots.prefix(3).map { checked[$0.ref]?.reason } == [nil, nil, "Bright and crisp"])
}

@Test func aModelsPickNeverLeavesTheWeekWithARepeat() throws {
    // The brief can't offer one, so this hands the draft one it made up.
    let slots = engine(history).suggest()
    let stolen = try #require(slots[1].pick)
    let draft = MealSuggestionDraft(slots, picks: [slots[0].ref: MealCheckedPick(candidate: stolen, reason: nil)])
    let picks = draft.rows.compactMap(\.candidate)
    #expect(picks.count { $0.dish.repeats(stolen.dish) } == 1)
    #expect(draft.rows[0].candidate == stolen && draft.rows[0].reason == stolen.reason)
}

@Test(arguments: [
    ("A crisp, easy favourite.", true),
    ("Had for dinner on 3 of the last 4 Tuesdays", true),
    ("You had it for dinner on three of the last four Tuesdays, so it fits", true),
    ("Had on 2 of the last 4 Tuesdays", false),
    ("Had for dinner on the last 4 Tuesdays", false),
    ("Had 4 times", false),
    ("Had twice", false),
    ("Ready in 20 minutes", false),
    ("Ready in twenty minutes", false),
    ("On the table in under an hour", false),
    ("A vegan plate", false),
    ("Healthy and bright", false),
    ("Perfect for Tuesday", true),
    ("Perfect for Friday", false),
    ("A weekend treat", false),
    ("You always love it", false),
    ("Something new to try", false),
    ("You haven't had it in ages", false),
    ("Quick to put together", false),
    ("Mia will like it", false),
    ("A change from ramen", false),
    ("Straight from Mexico", false),
    ("A light Mexican plate", true),
    ("", false),
    (String(repeating: "very ", count: 40) + "good", false),
])
func aReasonSaysOnlyWhatTheFactsDo(reason: String, isAllowed: Bool) {
    let tacos = MealCandidate(
        id: "fish tacos", title: "Fish Tacos", dish: MealDish("Fish Tacos"),
        facts: ["Had for dinner on 3 of the last 4 Tuesdays", "Last had 7 days ago", "From your ideas"],
        reason: "", timesHad: 3, isIdea: true, category: "Mexican"
    )
    #expect(MealReasonCheck(candidate: tacos, people: ["Mia"], dishes: [MealDish("Ramen"), tacos.dish]).allows(reason) == isAllowed)
}

@Test func aNumberInTheMealsOwnNameIsFine() {
    let noodles = MealCandidate(id: "x", title: "5 Spice Noodles", dish: MealDish("5 Spice Noodles"), facts: ["Not had yet"], reason: "", timesHad: 0, isIdea: true, category: "", isNew: true)
    #expect(MealReasonCheck(candidate: noodles).allows("Warm 5 spice noodles"))
    #expect(!MealReasonCheck(candidate: noodles).allows("Ready in 6 minutes"))
}

@Test func aMealNeverHadIsNoFavourite() {
    let new = MealCandidate(id: "risotto", title: "Risotto", dish: MealDish("Risotto"), facts: ["Not had yet", "From your ideas"], reason: "", timesHad: 0, isIdea: true, category: "", isNew: true)
    #expect(!MealReasonCheck(candidate: new).allows("A household favourite"))
    #expect(MealReasonCheck(candidate: new).allows("Something new from your ideas"))
}

@Test func askingForSomethingQuickDoesntMakeItQuick() {
    let lasagne = MealCandidate(id: "lasagne", title: "Lasagne", dish: MealDish("Lasagne"), facts: ["Last had 9 days ago"], reason: "", timesHad: 1, isIdea: true, category: "Italian")
    let slot = MealOpenSlot(ref: MealSlotRef(day: day("2026-12-28"), slot: .dinner), candidates: [lasagne], pick: lasagne, awayNote: nil, differentNote: nil)
    func reason(_ why: String) -> String? {
        MealSuggestionBrief(slots: [slot], wish: "something quick").check([MealPick(slot: 1, meal: 1, why: why)])[slot.ref]?.reason
    }
    #expect(reason("Quick and cheesy") == nil)
    #expect(reason("Rich and cheesy") == "Rich and cheesy")
    #expect(reason("A regular favourite") == nil, "They've had it once")
}

// MARK: - While it's open

#if DEBUG
@MainActor
private func wait(for session: MealSuggestionSession) async throws {
    for _ in 0..<500 where session.isChoosing { try await Task.sleep(for: .milliseconds(10)) }
    #expect(!session.isChoosing)
}

@MainActor
@Test func theModelsChoicesReplaceTheEnginesAndDecisionsStay() async throws {
    let engine = engine(history, (1...30).map { idea("Idea \($0)", order: Double($0)) })
    let session = MealSuggestionSession()
    session.suggest(from: engine, advisor: StubMealAdvisor())
    #expect(session.isChoosing && session.draft == MealSuggestionDraft(engine.suggest()), "The engine's week shows at once")
    try await wait(for: session)
    #expect(session.usedModel && session.draft.rows.contains { $0.words != nil })

    let (pinned, skipped) = (session.draft.rows[0].ref, session.draft.rows[1].ref)
    session.swap(pinned)
    session.setKept(false, skipped)
    let before = session.draft.rows
    session.suggest(from: engine, advisor: StubMealAdvisor())
    try await wait(for: session)
    #expect(session.draft.rows[0].candidate == before[0].candidate)
    #expect(!session.draft.rows[1].isKept && session.draft.rows[2].isKept)
    #expect(zip(before, session.draft.rows).count { $0.candidate != $1.candidate } > 9)
}

@MainActor
@Test func whatSuitsTheWishGoesFirst() async throws {
    let engine = engine(history, (1...6).map { idea("Idea \($0)", order: Double($0)) } + [idea("Broth", "Light", order: 7), idea("Salad", "Light", order: 8)])
    #expect(await engine.wanted("light", by: StubMealAdvisor()) == ["broth", "salad"])
    #expect(await engine.wanted(" ", by: StubMealAdvisor()).isEmpty)
    #expect(await engine.wanted("light", by: StubMealAdvisor(failure: .unavailable(.notReady))).isEmpty)
    let session = MealSuggestionSession()
    session.suggest(from: engine, wish: "light", advisor: StubMealAdvisor(picks: []))
    try await wait(for: session)
    #expect(session.usedModel && session.draft.rows.count { ["Broth", "Salad"].contains($0.candidate?.title) } == 2)
}

@Test func whatOnlyOnePersonHadWasStillHad() {
    let only = engine([meal("Toast", "2026-12-08", for: [mia])], [idea("Toast")]).suggest().compactMap(\.pick).first
    #expect(only?.reason == "From your ideas, not had for 2 weeks")
}

@MainActor
@Test func anyFailureIsTheEnginesWeek() async throws {
    let engine = engine(history)
    let plain = MealSuggestionDraft(engine.suggest())
    let advisors: [(any MealAdvising)?] = [
        nil,
        UnavailableMealAdvisor(),
        StubMealAdvisor(failure: .unavailable(.notReady)),
        StubMealAdvisor(picks: []),
        StubMealAdvisor(picks: [MealPick(slot: 4, meal: 1, why: "x")]),
        // Never answers.
        StubMealAdvisor(delay: .seconds(600)),
    ]
    for advisor in advisors {
        let session = MealSuggestionSession(patience: .milliseconds(300))
        session.suggest(from: engine, advisor: advisor)
        try await wait(for: session)
        #expect(session.draft == plain && !session.usedModel)
    }
}

@MainActor
@Test func aSlotFilledWhileItWasChoosingStaysGone() async throws {
    let engine = engine(history)
    let session = MealSuggestionSession()
    session.suggest(from: engine, advisor: StubMealAdvisor(delay: .milliseconds(50)))
    session.keep(only: Array(engine.open.dropFirst()))
    try await wait(for: session)
    #expect(session.usedModel && session.draft.rows.map(\.ref) == Array(engine.open.dropFirst()))
}
#endif

@Test func settingsHidesTheSwitchOnlyWhereItCanNeverRun() {
    #expect(!MealAdvisorAvailability.deviceNotEligible.showsSetting && !MealAdvisorAvailability.unsupportedOS.showsSetting)
    for availability in [MealAdvisorAvailability.available, .notEnabled, .notReady, .unsupportedLanguage, .turnedOff] {
        #expect(availability.showsSetting, "\(availability)")
    }
    #expect(UnavailableMealAdvisor(availability: .available).availability(isEnabled: false) == .turnedOff)
    #expect(MealAdvisorAvailability.turnedOff.footnote(usedModel: false) == nil)
}

// MARK: - Adding them

@MainActor
@Test func whatWasKeptGoesInAsOneSaveAndOnlyWhereItsStillOpen() throws {
    let desk = makeDesk()
    desk.addPerson("Mia")
    desk.mark(MealSlotRef(day: day("2026-12-23"), slot: .lunch), as: .undecided)
    desk.mark(MealSlotRef(day: day("2026-12-23"), slot: .dinner), as: .notNeeded)
    try edit(desk, MealSlotRef(day: day("2026-12-24"), slot: .dinner)) { $0.lines[0].type("Partner's Pie") }
    let saves = Saves(desk)
    defer { saves.stop() }
    func at(_ key: String, _ slot: MealSlot, _ title: String) -> MealAcceptance { MealAcceptance(ref: MealSlotRef(day: day(key), slot: slot), title: title) }
    let count = desk.add([
        at("2026-12-21", .dinner, "Yesterday's"),
        at("2026-12-22", .dinner, "Ramen"),
        at("2026-12-22", .dinner, "Ramen Again"),
        at("2026-12-23", .lunch, "Soup"),
        at("2026-12-23", .dinner, "Out"),
        at("2026-12-24", .dinner, "Pasta"),
    ], today: today)
    #expect(count == 2 && saves.changed.count == 1 && !desk.context.hasChanges)
    #expect(try lines(desk, MealSlotRef(day: today, slot: .dinner)) == ["Ramen"])
    #expect(try lines(desk, MealSlotRef(day: day("2026-12-23"), slot: .lunch)) == ["Soup"], "Not beside \"Not decided\"")
    #expect(try lines(desk, MealSlotRef(day: day("2026-12-24"), slot: .dinner)) == ["Partner's Pie"])
    #expect(try desk.context.count(for: SharedMealPlanner.fetchRequest()) == 1)
    #expect(desk.add([at("2026-12-22", .dinner, "Late")], today: today) == 0 && desk.add([], today: today) == 0)
    #expect(saves.changed.count == 1)
}

/// A second plan of this person's own is on screen too, and nobody they share
/// the household with can see it.
@MainActor
@Test func aSuggestionOverNotDecidedGoesInTheHousehold() throws {
    let desk = makeDesk()
    desk.addPerson("Mia")
    let home = try #require(MealHousehold(in: desk.context, container: desk.container).home)
    let second = SharedMealPlanner(context: desk.context, name: "Second")
    second.createdAt = home.createdAt.addingTimeInterval(60)
    let ref = MealSlotRef(day: day("2026-12-26"), slot: .dinner)
    let open = SharedMealEntry(day: ref.day, slot: ref.slot, planner: second, asOf: noon("2026-12-22"))
    open.state = .undecided
    try desk.context.save()
    #expect(MealHousehold(in: desk.context, container: desk.container).home == home)
    let saves = Saves(desk)
    defer { saves.stop() }
    #expect(desk.add([MealAcceptance(ref: ref, title: "Gnocchi")], today: today) == 1)
    let entries = try desk.context.fetch(SharedMealEntry.fetchRequest())
    #expect(entries.map(\.title) == ["Gnocchi"] && entries.first?.planner == home && saves.changed.count == 1)
}

#if DEBUG
@MainActor
@Test func whatsAddedGoesInTheHouseholdThatWasJoined() throws {
    let desk = makeDesk()
    MealDebugSeed.run(context: desk.context, container: desk.container, asOf: noon("2026-12-22"), calendar: calendar(), isJoined: true)
    let ref = MealSlotRef(day: day("2026-12-26"), slot: .dinner)
    #expect(desk.add([MealAcceptance(ref: ref, title: "Gnocchi")], today: today) == 1)
    let entry = try #require(try desk.context.fetch(SharedMealEntry.fetchRequest()).first { $0.title == "Gnocchi" })
    #expect(entry.planner?.name == "The Example House")
}

@MainActor
@Test func theSeedHasHabitsToFind() async throws {
    let desk = makeDesk()
    var report: [String] = []
    await MealAdvisorProbe.run(context: desk.context, container: desk.container, advisor: StubMealAdvisor(), asOf: noon("2026-12-22"), calendar: calendar()) { report.append($0) }
    let text = report.joined(separator: "\n")
    #expect(text.contains("2027-01-01 dinner: Pizza — Had for dinner on 3 of the last 4 Fridays"))
    #expect(text.contains("note: Not at home on 3 of the last 4 Saturdays"))
    #expect(text.contains("note: Mia had something different on 3 of the last 4 Mondays"))
    #expect(text.contains("[kept]: Stub: ") && text.contains("[model]"))
    #expect(!desk.context.hasChanges)
}
#endif
