import Foundation
import Testing
@testable import RecipeTracker

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    calendar.locale = Locale(identifier: "en_US")
    return calendar
}()

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

private func entry(_ name: String, _ notes: [String]) -> RecipeListEntry {
    RecipeListEntry(id: name, name: name, text: notes.joined(separator: "\n"), outline: RecipeOutline(notes: notes.map { RecipeNote.parse($0) }))
}

private let entries = [
    entry("Tacos", ["* soak beans overnight", "* 1 can beans"]), entry("Broth", ["* Barley\n* Crème fraîche"]),
    entry("apple pie", ["Oven:\n* bake"]), entry("Toast", [""]), entry("Loaf", ["https://example.com/loaf"]),
]

// MARK: - The list

@Test func theListIsInOrderWithTheUnwrittenApart() {
    let shelf = RecipeShelf(entries)
    #expect(shelf.written.map(\.name) == ["apple pie", "Broth", "Tacos"], "Capitals don't come first")
    #expect(shelf.unwritten.map(\.name) == ["Loaf", "Toast"])
    #expect(shelf.chips.map { "\($0.filter.title) \($0.count)" } == ["All 5", "Night before 1", "Two ways 1"])
}

@Test func aChipGoesWithItsLastRecipe() {
    #expect(RecipeShelf([entries[1], entries[2]]).chips.isEmpty, "Only All is left, which filters nothing")
    #expect(RecipeShelf([]).chips.isEmpty)
    #expect(RecipeShelf([]).isEmpty)
    // Picked, and then its last recipe changed: everything, not nothing.
    let shelf = RecipeShelf([entries[1], entries[2]], filter: .twoWays)
    #expect(shelf.filter == .all)
    #expect(shelf.written.count == 2)
}

@Test func filteringAndSearchingGoTogether() {
    #expect(RecipeShelf(entries, filter: .nightBefore).written.map(\.name) == ["Tacos"])
    #expect(RecipeShelf(entries, filter: .twoWays).written.map(\.name) == ["Tacos"])
    #expect(RecipeShelf(entries, search: "TOAST").unwritten.map(\.name) == ["Toast"])
    #expect(RecipeShelf(entries, search: "barley").written.map(\.name) == ["Broth"], "By something in it")
    #expect(RecipeShelf(entries, search: "creme").written.map(\.name) == ["Broth"], "Accents don't have to be typed")
    #expect(RecipeShelf(entries, search: "beans taco").written.map(\.name) == ["Tacos"], "Every word, wherever it is")
    #expect(RecipeShelf(entries, filter: .nightBefore, search: "barley").isEmpty)
    #expect(RecipeShelf(entries, search: "  ").written.count == 3)
    #expect(RecipeShelf(entries, search: "barley").chips.first?.count == 5, "The counts are of everything")
}

@MainActor
@Test func anEntryReadsEveryWay() throws {
    let recipe = SharedRecipe(name: " Toast ", cookbook: makeCookbook())
    recipe.addWay(note: "Pan:\n* butter")
    recipe.addWay(note: "Oven:\n* oil")
    let entry = RecipeListEntry(recipe)
    #expect(entry.name == "Toast")
    #expect(entry.matches(["butter"]) && entry.matches(["oil"]))
    #expect(entry.outline.wayCount == 2)
    #expect(entry.outline.icon == .place(.oven))
    #expect(entry.id == recipe.uri)
}

// MARK: - Days

@Test(arguments: [
    (date(2026, 12, 13, 1), "Today", "today"), (date(2026, 12, 12, 23), "Yesterday", "yesterday"), (date(2026, 12, 14), "Tomorrow", "tomorrow"),
    (date(2026, 12, 9), "Wednesday", "on Wednesday"), (date(2026, 12, 7), "Monday", "on Monday"), (date(2026, 12, 18), "Friday", "on Friday"),
    (date(2026, 12, 6), "Dec 6", "on Dec 6"), (date(2025, 12, 30), "Dec 30, 2025", "on Dec 30, 2025"),
])
func daysAreNamedAsSomeoneWould(day: Date, name: String, inSentence: String) {
    let now = date(2026, 12, 13, 9)
    #expect(RecipeDay.name(day, asOf: now, calendar: calendar) == name)
    #expect(RecipeDay.inSentence(day, asOf: now, calendar: calendar) == inSentence)
}

// MARK: - From the home screen

@MainActor
@Test func theHomeRowCountsThem() {
    #expect(RecipeTrackerModule.homeDetail(recipes: []) == "No recipes yet")
    let cookbook = makeCookbook()
    let one = SharedRecipe(name: "Toast", cookbook: cookbook)
    #expect(RecipeTrackerModule.homeDetail(recipes: [one]) == "1 recipe")
    let two = SharedRecipe(name: "Broth", cookbook: cookbook)
    #expect(RecipeTrackerModule.homeDetail(recipes: [one, two]) == "2 recipes")
    cookbook.managedObjectContext?.delete(two)
    #expect(RecipeTrackerModule.homeDetail(recipes: [one, two]) == "1 recipe", "One on its way out isn't read")
}

@MainActor
@Test func thePeekShowsTheLastThreeCookedOrTheNewest() {
    let now = date(2026, 12, 13, 18)
    let cookbook = makeCookbook()
    let recipes = (0..<5).map { index in
        let recipe = SharedRecipe(name: "Dish \(index)", cookbook: cookbook, asOf: date(2026, 12, 1 + index))
        recipe.addWay(note: "Pan:\n* oil")
        return recipe
    }
    let newest = RecipesGlance.recent(recipes, asOf: now, calendar: calendar)
    #expect(newest.title == "Newest")
    #expect(newest.items.map(\.name) == ["Dish 4", "Dish 3", "Dish 2"])
    #expect(newest.items.allSatisfy { $0.when.isEmpty && $0.detail == "Pan" })

    recipes[0].recordCook(asOf: date(2026, 12, 12))
    recipes[2].recordCook(asOf: date(2026, 12, 4))
    recipes[2].recordCook(asOf: date(2026, 12, 9))
    let cooked = RecipesGlance.recent(recipes, asOf: now, calendar: calendar)
    #expect(cooked.title == "Cooked lately")
    #expect(cooked.items.map { "\($0.name), \($0.when)" } == ["Dish 0, Yesterday", "Dish 2, Wednesday"])

    #expect(RecipesGlance.recent([], asOf: now).items.isEmpty)
}
