import Core
import CoreData
import Foundation
import Testing
@testable import MealTracker

private func extra(_ title: String, _ key: String, _ dayKey: String = "2026-12-21", name: String = "", time: Int? = nil) -> PlannedMeal {
    PlannedMeal(id: "x\(key)\(title)", day: day(dayKey), slot: .extra, title: title, slotKey: key, slotName: name, time: time)
}

@Test func slotsReadAsTheyWereStored() {
    #expect(MealSlot(raw: "breakfast") == .breakfast && MealSlot(raw: "extra") == .extra)
    #expect(MealSlot(raw: "elevenses") == .dinner)
    #expect(MealSlot.daily == [.breakfast, .lunch, .dinner])
}

@Test func aDaysExtrasStayApartAndGoByTheirTime() {
    let meals = [
        meal("Pasta", "2026-12-21"), extra("Cake", "b"), extra("Fruit", "a", name: "Snack", time: 15 * 60),
        extra("Toast", "c", name: "Second Breakfast", time: 10 * 60), extra("Other day", "a", "2026-12-22"),
    ]
    func titles(_ times: MealTimes = MealTimes()) -> [String] {
        MealBoard(meals, week: MealWeek(containing: day("2026-12-21")), roster: household, today: day("2026-12-21"), times: times).days[1].slots.map(\.title)
    }
    #expect(titles() == ["Breakfast", "Second Breakfast", "Lunch", "Snack", "Dinner", "Extra Meal"])
    #expect(titles(MealTimes(breakfast: 11 * 60, lunch: 16 * 60)) == ["Second Breakfast", "Breakfast", "Snack", "Lunch", "Dinner", "Extra Meal"])
    let glance = MealGlance(meals, roster: household, asOf: noon("2026-12-21"), calendar: calendar())
    #expect(glance.breakfast.isEmpty && glance.extras.map(\.summary) == ["Toast", "Fruit", "Cake"])
}

@Test func aMealsOwnTimeComesBeforeTheHouseholds() {
    var late = meal("Pasta", "2026-12-21")
    late.time = 20 * 60
    let times = MealTimes()
    #expect(MealSlotPlan(late.ref, meals: [late], roster: household).minute(in: times) == 1200)
    #expect(MealSlotPlan(MealSlotRef(day: day("2026-12-21"), slot: .breakfast), meals: [], roster: household).minute(in: times) == 480)
    #expect(MealSlotPlan(extra("Cake", "b").ref, meals: [extra("Cake", "b")], roster: household).minute(in: times) == nil)
}

@Test func copyingAWeekBringsItsExtrasOnce() {
    var pasta = meal("Pasta", "2026-12-14")
    pasta.time = 1200
    pasta.prep = [PrepStep(.thaw, "", PrepStep.nightBefore)]
    let meals = [pasta, extra("Cake", "b", "2026-12-14", name: "Snack", time: 900), extra("Fruit", "c", "2026-12-14")]
    let week = MealWeek(containing: day("2026-12-21"))
    func copies(_ there: [PlannedMeal] = []) -> [MealCopy.Copy] { MealCopy.plan(into: week, meals: meals + there, roster: household, today: day("2026-12-20")) }
    #expect(copies().map(\.title) == ["Pasta", "Cake", "Fruit"])
    #expect(copies()[0].time == 1200 && copies()[0].prep.isSame(as: pasta.prep) && copies()[0].prep != pasta.prep)
    #expect(copies()[1].ref.key == "b" && copies()[1].slotName == "Snack" && copies()[1].time == 900)
    #expect(copies([extra("Cake", "b"), extra("fruit", "typed")]).map(\.title) == ["Pasta"], "Copied already, and written in by hand")
}

extension MealMove {
    init(_ from: MealSlotRef, to: MealSlotRef) {
        self.init(from)
        (day, slot) = (to.day, to.slot)
    }
}

// MARK: - In the store

private let lunch = MealSlotRef(day: monday, slot: .lunch)
private let tuesday = MealSlotRef(day: day("2026-12-22"), slot: .dinner)

@MainActor
@Test func severalExtrasADayAreKeptApart() throws {
    let desk = makeDesk()
    let (one, two) = (MealSlotRef.extra(on: monday), MealSlotRef.extra(on: monday))
    try edit(desk, one) { $0.name = "Snack"; $0.time = 900; $0.lines[0].type("Cake") }
    try edit(desk, two) { $0.lines[0].type("Fruit") }
    #expect(try lines(desk, one) == ["Cake"] && lines(desk, two) == ["Fruit"] && lines(desk).isEmpty)
    #expect(try shelf(desk).plan(one).title == "Snack" && shelf(desk).plan(one).time == 900)
    desk.clear(one)
    #expect(try lines(desk, one).isEmpty && lines(desk, two) == ["Fruit"])
}

@MainActor
@Test func aMealMovesWithEverythingAboutIt() throws {
    let desk = makeDesk()
    let step = PrepStep(.soak, "beans", PrepStep.nightBefore)
    try edit(desk) { $0.time = 1200; $0.lines[0].type("Chilli"); $0.lines[0].notes = "mild"; $0.lines[0].prep = [step] }
    let id = try shelf(desk).plan(dinner).meals[0].id
    let saves = Saves(desk)
    desk.move(MealMove(dinner, to: tuesday))
    let moved = try shelf(desk).plan(tuesday)
    #expect(moved.meals.map(\.id) == [id], "The same meal, for a reminder to follow")
    #expect(moved.meals[0].prep == [step] && moved.meals[0].notes == "mild" && moved.time == 1200)
    #expect(try lines(desk).isEmpty && saves.changed.count == 1)
    desk.move(MealMove(tuesday, to: lunch))
    #expect(try shelf(desk).plan(lunch).time == nil, "Eight in the evening isn't lunch")
    desk.move(MealMove(lunch, to: lunch))
    #expect(saves.changed.count == 2)
}

@MainActor
@Test func movingOntoAMealSwapsThem() throws {
    let desk = makeDesk()
    try edit(desk) { $0.time = 1200; $0.lines[0].type("Chilli") }
    try edit(desk, tuesday) {
        $0.lines[0].type("Pasta")
        $0.addException()
        let index = try #require($0.lines.firstIndex { !$0.isForTheRest })
        $0.lines[index].type("Toast")
        $0.addPerson("Mia", to: $0.lines[index].id, among: [])
    }
    let saves = Saves(desk)
    desk.move(MealMove(dinner, to: tuesday))
    #expect(try Set(lines(desk)) == ["Mia: Toast", "Everyone else: Pasta"] && lines(desk, tuesday) == ["Chilli"])
    #expect(try shelf(desk).plan(dinner).time == 1200 && shelf(desk).plan(tuesday).time == nil, "Monday is still at eight")
    #expect(saves.changed.count == 1)
}

@MainActor
@Test func theEditorMovesAndChangesInOneSave() throws {
    let desk = makeDesk()
    let snack = MealSlotRef.extra(on: monday)
    try edit(desk, snack) { $0.name = "Snack"; $0.time = 900; $0.lines[0].type("Cake") }
    let saves = Saves(desk)
    try edit(desk, snack) { $0.lines[0].type("Fruit"); $0.move.day = day("2026-12-23") }
    let there = MealSlotRef(day: day("2026-12-23"), slot: .extra, key: snack.key)
    let plan = try shelf(desk).plan(there)
    #expect(plan.summary == "Fruit" && plan.name == "Snack" && plan.time == 900 && saves.changed.count == 1)
    try edit(desk, there) { $0.time = 1140; $0.move.slot = .dinner }
    let dinner = try shelf(desk).plan(MealSlotRef(day: day("2026-12-23"), slot: .dinner))
    #expect(dinner.summary == "Fruit" && dinner.time == 1140 && dinner.meals[0].slotKey.isEmpty && dinner.name.isEmpty)
}

@MainActor
@Test func mealTimesAreTheHouseholdsAndSavedOnlyWhenChanged() throws {
    let desk = makeDesk()
    desk.addPerson("Mia")
    let saves = Saves(desk)
    desk.setTimes(MealTimes(), over: MealTimes())
    #expect(saves.changed.isEmpty)
    desk.setTimes(MealTimes(dinner: 1170), over: MealTimes())
    let household = try shelf(desk).household
    #expect(household.times == MealTimes(dinner: 1170) && saves.changed.count == 1)
    household.main?.lunchMinute = 9_999
    #expect(household.times.lunch == MealTimes.lunchDefault)
}

@MainActor
@Test func stepsThatCantBeReadAreNone() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Chilli"); $0.lines[0].prep = [PrepStep(.soak, "", PrepStep.nightBefore), PrepStep(.other, " ", PrepStep.nightBefore)] }
    #expect(try shelf(desk).plan(dinner).meals[0].prep.map(\.title) == ["Soak"], "And one nobody wrote isn't kept")
    try desk.context.fetch(SharedMealEntry.fetchRequest())[0].prepEncoded = "{oops"
    #expect(try shelf(desk).plan(dinner).meals[0].prep.isEmpty && lines(desk) == ["Chilli"])
}

@MainActor
@Test func notEatingTakesTheStepsAway() throws {
    let desk = makeDesk()
    try edit(desk) { $0.lines[0].type("Chilli"); $0.lines[0].prep = [PrepStep(.soak, "", PrepStep.nightBefore)] }
    try edit(desk) { $0.lines[0].toggle(.notNeeded) }
    #expect(try shelf(desk).plan(dinner).meals[0].prep.isEmpty)
}

/// A store written before breakfasts, steps and times opens with them empty.
@MainActor
@Test func aStoreFromBeforeTheseOpens() throws {
    let old = MealModel.make()
    let added: Set = ["slotKey", "slotName", "timeMinute", "prepEncoded", "breakfastMinute", "lunchMinute", "dinnerMinute", "recipeKey", "recipeName"]
    for entity in old.entities { entity.properties.removeAll { added.contains($0.name) } }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("MealMigration-\(UUID().uuidString).sqlite")
    defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    func open(_ model: NSManagedObjectModel) throws -> NSManagedObjectContext {
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: url, options: [
            NSMigratePersistentStoresAutomaticallyOption: true, NSInferMappingModelAutomaticallyOption: true,
        ])
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }
    let before = try open(old)
    let planner = NSEntityDescription.insertNewObject(forEntityName: MealModel.EntityName.planner, into: before)
    planner.setValue("Home", forKey: "name")
    let entry = NSEntityDescription.insertNewObject(forEntityName: MealModel.EntityName.entry, into: before)
    for (key, value) in ["title": "Pasta", "dayKey": "2026-12-21", "slotRaw": "dinner"] { entry.setValue(value, forKey: key) }
    entry.setValue(planner, forKey: "planner")
    try before.save()
    for store in before.persistentStoreCoordinator?.persistentStores ?? [] { try before.persistentStoreCoordinator?.remove(store) }

    let after = try open(MealModel.make())
    let read = try #require(try after.fetch(SharedMealEntry.fetchRequest()).first)
    #expect(read.title == "Pasta" && read.time == nil && read.prep.isEmpty && read.planner?.times == MealTimes())
}

// MARK: - Steps from an idea or a recipe

private let soak = PrepStep(.soak, "beans", PrepStep.nightBefore)
private let thaw = PrepStep(.thaw, "", PrepStep.nightBefore)

@Test func pickingSomethingElseTakesItsStepsAway() {
    var line = MealSlotDraft(MealSlotPlan(dinner, meals: [], roster: household)).lines[0]
    line.pick("Chilli", prep: [soak])
    #expect(line.prep.isSame(as: [soak]) && line.prep != [soak])
    line.prep.append(PrepStep(.chop, "", .before(minutes: 30)))
    line.pick("Pizza", prep: [thaw])
    #expect(line.prep.map(\.title) == ["Prep", "Thaw"], "What was added by hand stays")
    line.prep[1].timing = .before(minutes: 90)
    line.pick("Pasta", prep: [])
    #expect(line.prep.map(\.title) == ["Prep", "Thaw"], "And what was changed")
}

@Test func aTypedMealIsOfferedItsIdeasOrRecipesSteps() throws {
    var chilli = MealIdea(id: "1", title: "Chilli")
    chilli.prep = [soak]
    var tacos = MealIdea(id: "2", title: "Tacos")
    (tacos.recipeKey, tacos.recipeName) = ("k", "Fish Tacos")
    let recipes = [
        RecipeCatalogueItem(id: "r", name: "Fish Tacos (new)", linkKey: "k", prep: [thaw]),
        RecipeCatalogueItem(id: "d", name: "Dal", linkKey: "", prep: [soak]),
    ]
    func offer(_ title: String) -> MealPrepOffer? { MealPrepOffer(for: title, ideas: [chilli, tacos], recipes: recipes) }
    #expect(offer("chilli (Mild)")?.source == "Chilli" && offer("Chilli")?.steps == [soak])
    #expect(offer("Tacos")?.steps == [thaw] && offer("dal")?.source == "Dal" && offer("Soup") == nil)
    #expect(offer("Chilli")?.missing(from: [soak.copied()]) == nil)
    #expect(offer("Chilli")?.missing(from: [thaw]) == [soak])
}

@MainActor
@Test func linkingARecipeCopiesItsStepsAndItsName() throws {
    let desk = makeDesk()
    var draft = MealIdeaDraft(title: "Tacos", prep: [soak])
    draft.link(to: RecipeCatalogueItem(id: "x-coredata://here", name: "Fish Tacos", linkKey: "", prep: [soak, thaw]), key: "k")
    desk.addIdeas([draft])
    let idea = try #require(try shelf(desk).ideas.first)
    #expect(idea.recipeKey == "k" && idea.recipeName == "Fish Tacos", "Nothing that only means something on this device")
    #expect(idea.prep.map(\.title) == ["Soak beans", "Thaw"])
    let saves = Saves(desk)
    var edited = MealIdeaDraft(idea)
    edited.unlink()
    desk.apply(edited, over: MealIdeaDraft(idea), to: try #require(try shelf(desk).idea(idea)))
    let after = try #require(try shelf(desk).ideas.first)
    #expect(after.recipeKey.isEmpty && after.recipeName.isEmpty && after.prep.count == 2 && saves.changed.count == 1)
}
