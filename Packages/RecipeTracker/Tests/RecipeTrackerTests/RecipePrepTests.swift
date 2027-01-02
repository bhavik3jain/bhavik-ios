import Core
import CoreData
import Foundation
import Testing
@testable import RecipeTracker

private let soak = PrepStep(.soak, "beans", PrepStep.nightBefore)
private let start = Date(timeIntervalSince1970: 1_780_000_000)

@MainActor
@Test func aRecipesStepsAreSavedWithIt() throws {
    let cookbook = makeCookbook()
    var draft = RecipeDraft(.newRecipe, name: "Tacos", note: "soak beans overnight")
    #expect(!draft.hasChanges)
    draft.prep = [soak, PrepStep(.other, " ", PrepStep.nightBefore)]
    #expect(draft.hasChanges)
    let (recipe, way) = draft.apply(to: nil, way: nil, cookbook: { cookbook }, asOf: start)
    #expect(recipe.prep == [soak], "And not one nobody wrote")
    #expect(way.note == "soak beans overnight", "The note is never touched")

    var edit = RecipeDraft(.edit, name: "Tacos", note: way.note, prep: recipe.prep)
    edit.apply(to: recipe, way: way, cookbook: { cookbook }, asOf: start + 60)
    #expect(recipe.updatedAt == start, "Nothing changed")
    edit.prep = []
    edit.apply(to: recipe, way: way, cookbook: { cookbook }, asOf: start + 60)
    #expect(recipe.prep.isEmpty && recipe.prepEncoded.isEmpty && recipe.updatedAt == start + 60)

    recipe.prepEncoded = "{oops"
    #expect(recipe.prep.isEmpty)
    var another = RecipeDraft(.anotherWay, name: "Tacos", note: "* tortillas")
    another.prep = [soak]
    another.apply(to: recipe, way: nil, cookbook: { cookbook })
    #expect(recipe.prepEncoded == "{oops", "A way has no steps of its own")
}

@Test func theNotesEveningBeforeIsOfferedAndNeverAdded() {
    let note = RecipeNote.parse("* soak beans overnight\n* fry onions")
    var draft = RecipeDraft(.newRecipe, note: "* soak beans overnight\n* fry onions")
    #expect(draft.prep.isEmpty && !note.nightBeforeWords.isEmpty)
    let suggested = draft.suggestedPrep(from: note.nightBeforeWords)
    #expect(suggested.map(\.kind) == [.soak] && suggested.map(\.timing) == [PrepStep.nightBefore])
    draft.prep = suggested
    #expect(draft.suggestedPrep(from: note.nightBeforeWords).isEmpty, "Once it's there")
    draft.prep = [PrepStep(.soak, "", PrepStep.nightBefore)]
    #expect(draft.suggestedPrep(from: note.nightBeforeWords).isEmpty, "Or there in other words")
    draft.prep = [PrepStep(.thaw, "", PrepStep.nightBefore)]
    #expect(draft.suggestedPrep(from: note.nightBeforeWords).count == 1)
}

@MainActor
@Test func theCatalogueListsRecipesAndKeysOnlyWhatIsLinked() throws {
    let cookbook = makeCookbook()
    let context = try #require(cookbook.managedObjectContext)
    let tacos = SharedRecipe(name: "Tacos", cookbook: cookbook, asOf: start)
    tacos.prep = [soak]
    // As one written before recipes had keys reads.
    let dal = SharedRecipe(name: "Dal", cookbook: cookbook, asOf: start)
    dal.linkKey = ""
    try context.save()
    let catalogue = RecipeStoreCatalogue(context: context, container: nil)
    let recipes = catalogue.recipes()
    #expect(recipes.map(\.name) == ["Dal", "Tacos"] && recipes[1].prep == [soak])
    #expect(recipes[1].linkKey == tacos.linkKey && !tacos.linkKey.isEmpty)
    #expect(!context.hasChanges && dal.linkKey.isEmpty, "Looking writes nothing")
    let key = catalogue.linkKey(for: recipes[0].id)
    #expect(!key.isEmpty && dal.linkKey == key && catalogue.linkKey(for: recipes[0].id) == key)
    #expect(!context.hasChanges && dal.updatedAt == start)
    #expect(catalogue.linkKey(for: "gone").isEmpty)

    func described(_ properties: Set<String>) -> String? {
        RecipeTrackerModule.describeSharedChange(dal, SharedObjectChange(kind: .updated, updatedProperties: properties))?.action
    }
    #expect(described(["linkKey"]) == nil && described(["prepEncoded", "updatedAt"]) == "changed Dal")
}

@Test func aReminderTellsMealsWhatItCovers() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let day = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22))!
    let reminder = NightBeforeReminder(recipeURI: "r", recipeName: "Tacos", cookingOn: day, words: "soak beans overnight", recipeKey: "k", calendar: calendar)
    #expect(reminder.cover == PrepCover(recipeKey: "k", recipeName: "Tacos", year: 2026, month: 12, day: 22, words: "soak beans overnight"))
    #expect(reminder.cover.covers(soak))
    // One set by a version before there were keys.
    let old = Data(#"{"recipeURI":"r","recipeName":"Tacos","year":2026,"month":12,"day":22,"words":"soak"}"#.utf8)
    #expect(try JSONDecoder().decode(NightBeforeReminder.self, from: old).cover.recipeKey.isEmpty)
}

/// One set before the update that told Meals about reminders. It's read back
/// at launch, or its evening was heard twice until Recipes was opened.
@MainActor
@Test func aReminderAlreadySetIsStillCoveredAfterARelaunch() throws {
    let suite = "RecipePrepTests.covers"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let calendar = Calendar.current
    let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 9)))
    let stored = #"[{"recipeURI":"r","recipeName":"Tacos","year":2026,"month":12,"day":22,"words":"soak beans"}]"#
    defaults.set(Data(stored.utf8), forKey: NightBeforeStore.defaultsKey)

    let store = NightBeforeStore(defaults: defaults, asOf: now)
    #expect(store.covers(asOf: now).map(\.recipeName) == ["Tacos"])
    #expect(store.covers(asOf: now).first?.covers(soak) == true)
    // Its evening gone, Meals has the day to itself again.
    #expect(store.covers(asOf: now.addingTimeInterval(2 * 86_400)).isEmpty)
}
