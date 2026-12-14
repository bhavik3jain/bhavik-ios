import Foundation
import Testing
@testable import RecipeTracker

private let start = Date(timeIntervalSince1970: 1_780_000_000)

@Test func aNewRecipeTakesItsNameOffTheTopOfItsNote() {
    var draft = RecipeDraft(.newRecipe)
    #expect(!draft.hasChanges)
    #expect(!draft.canSave)

    draft.note = "Toast\n* bread\n* butter"
    #expect(draft.title == "Toast")
    #expect(draft.written == "* bread\n* butter")
    #expect(draft.note == "Toast\n* bread\n* butter", "Nothing moves while it's being typed")
    #expect(draft.canSave && draft.hasChanges)

    draft.name = "Morning Toast"
    #expect(draft.title == "Morning Toast")
    #expect(draft.written == draft.note, "With a name typed, the note is all note")
}

@Test func changingTheNameMovesItOutOfTheNote() {
    var draft = RecipeDraft(.newRecipe)
    draft.note = "Toast\n* bread"
    draft.takeName()
    #expect(draft.name == "Toast")
    #expect(draft.note == "* bread")
    #expect(draft.written == "* bread")
    draft.takeName()
    #expect(draft.note == "* bread", "Only once")

    var bullets = RecipeDraft(.newRecipe)
    bullets.note = "* bread"
    bullets.takeName()
    #expect(bullets.name.isEmpty)
    #expect(bullets.title.isEmpty)
    #expect(bullets.note == "* bread")
}

@Test func anEditNeverTakesAnything() {
    var draft = RecipeDraft(.edit, name: "Toast", note: "Sourdough\n* bread")
    #expect(draft.title == "Toast")
    #expect(draft.written == "Sourdough\n* bread")
    draft.name = ""
    #expect(draft.written == "Sourdough\n* bread")
    #expect(!draft.canSave, "A recipe that had a name keeps one")

    let another = RecipeDraft(.anotherWay, name: "Toast", note: "\n ")
    #expect(!another.canSave, "Another way of making it has to say something")
}

@Test func pastingFillsAnEmptyNoteOrGoesUnderOne() {
    var draft = RecipeDraft(.newRecipe)
    draft.paste("Toast\r\n* bread\r\n* butter")
    #expect(draft.name == "Toast")
    #expect(draft.note == "* bread\r\n* butter", "Line ends and all")

    draft.paste("* jam")
    #expect(draft.note == "* bread\r\n* butter\n* jam")
    draft.paste("")
    #expect(draft.note == "* bread\r\n* butter\n* jam")
}

@Test func aLineToTypeOnIsNotAChange() {
    var draft = RecipeDraft(.edit, name: "Toast", note: "https://example.com/toast")
    draft.startNewLine()
    #expect(draft.note == "https://example.com/toast\n")
    #expect(!draft.hasChanges)
    draft.startNewLine()
    #expect(draft.note == "https://example.com/toast\n")
    draft.note += "* bread"
    #expect(draft.hasChanges)
}

@Test func tappedLinesAreCountedInTheNoteAsItStands() {
    var draft = RecipeDraft(.newRecipe)
    draft.note = "\nToast\n* bread\n* butter"
    // Two above it in the note, one of them the name.
    let butter = RecipeNote.parse(draft.written).lines.first { $0.text == "butter" }
    #expect(butter?.id == 2)
    #expect(draft.lineInNote(2) == 3)
    draft.takeName()
    #expect(draft.lineInNote(2) == 2)

    var link = RecipeDraft(.newRecipe)
    link.note = "Toast: https://example.com/toast\n* bread"
    #expect(link.title == "Toast")
    #expect(link.lineInNote(1) == 1, "Its line stays, with the address on it")
}

// MARK: - Saving

@MainActor
@Test func aNewRecipeIsSavedWordForWord() throws {
    let cookbook = makeCookbook()
    var draft = RecipeDraft(.newRecipe)
    draft.note = "Toast\n*  bread \n\n\t1.) butter\n"
    let saved = draft.apply(to: nil, way: nil, cookbook: { cookbook }, asOf: start)
    #expect(saved.recipe.name == "Toast")
    #expect(saved.recipe.orderedWays.map(\.note) == ["*  bread \n\n\t1.) butter\n"])
    #expect(saved.recipe.createdAt == saved.way.createdAt, "So one thing is said about it, not two")
}

@MainActor
@Test func onlyATitleIsStillARecipe() {
    let cookbook = makeCookbook()
    var draft = RecipeDraft(.newRecipe)
    draft.note = "Toast"
    let saved = draft.apply(to: nil, way: nil, cookbook: { cookbook })
    #expect(saved.recipe.name == "Toast")
    #expect(saved.recipe.outline.isUnwritten)
}

#if DEBUG
@MainActor
@Test func twoWaysAreOfferedAndOnlyTakenWhenAskedFor() throws {
    let cookbook = makeCookbook()
    let ways = RecipeSamples.blackBeanTacos.ways
    var draft = RecipeDraft(.newRecipe)
    draft.note = "Black Bean Tacos\n" + ways.joined(separator: "\n\n")
    #expect(draft.offeredWays == ways)
    #expect(draft.notes.count == 1)
    #expect(draft.apply(to: nil, way: nil, cookbook: { cookbook }).recipe.orderedWays.count == 1)

    draft.isTwoWays = true
    #expect(draft.notes == ways)
    let saved = draft.apply(to: nil, way: nil, cookbook: { cookbook })
    #expect(saved.recipe.orderedWays.map(\.note) == ways)
    #expect(saved.recipe.orderedWays.map(saved.recipe.title(of:)) == ["First way", "Second way"])

    // Taken back by an edit that leaves nothing to split.
    draft.note = "Toast\n* bread"
    #expect(draft.notes == ["* bread"])
}
#endif

@MainActor
@Test func anEditChangesOnlyItsOwnWay() throws {
    let cookbook = makeCookbook()
    let recipe = SharedRecipe(name: "Toast", cookbook: cookbook, asOf: start)
    let first = recipe.addWay(note: "* bread", asOf: start)
    let second = recipe.addWay(note: "* rye", asOf: start)
    try recipe.managedObjectContext?.save()

    var draft = RecipeDraft(.edit, name: "Toast", note: second.note)
    draft.note = "* rye\n* butter"
    let later = start.addingTimeInterval(600)
    draft.apply(to: recipe, way: second, cookbook: { cookbook }, asOf: later)
    #expect(first.note == "* bread")
    #expect(second.note == "* rye\n* butter")
    #expect(second.updatedAt == later)
    #expect(recipe.updatedAt == later)
    #expect(recipe.orderedWays.count == 2)

    let another = RecipeDraft(.anotherWay, name: "Toast", note: "* brioche")
    let saved = another.apply(to: recipe, way: nil, cookbook: { cookbook }, asOf: later)
    #expect(saved.recipe == recipe)
    #expect(recipe.orderedWays.map(\.note) == ["* bread", "* rye\n* butter", "* brioche"])
}

// MARK: - No heading on these

#if DEBUG
@Test func theFirstLinesAreAskedAboutWhereTheyAre() throws {
    let note = RecipeSamples.barleyBroth.ways[0]
    let choice = try #require(FirstLinesChoice(note: note, corrections: RecipeCorrections()))
    #expect(choice.question == "No heading on these three. Put them:")
    #expect(choice.alone == "On their own")
    #expect(choice.options.map(\.title) == ["On stove", "In instant pot"])
    #expect(choice.selected == nil)
    #expect(choice.groupID == 0)

    var corrections = RecipeCorrections()
    corrections.firstLines = "in instant pot"
    let moved = try #require(FirstLinesChoice(note: note, corrections: corrections))
    #expect(moved.selected == "in instant pot", "Still asked, or there'd be no way back")
    #expect(moved.groupID == 1)

    corrections.firstLines = "grill"
    #expect(try #require(FirstLinesChoice(note: note, corrections: corrections)).selected == nil)

    #expect(FirstLinesChoice(note: RecipeSamples.tomatoGnocchi.ways[0], corrections: RecipeCorrections()) == nil, "No headings to put them under")
    #expect(FirstLinesChoice(note: RecipeSamples.lemonPotatoes.ways[1], corrections: RecipeCorrections()) == nil, "Every line has one")
    #expect(FirstLinesChoice(note: RecipeSamples.peanutNoodles.ways[0], corrections: RecipeCorrections()) == nil, "Only an address above them")
    let one = try #require(FirstLinesChoice(note: RecipeSamples.lemonPotatoes.ways[0], corrections: RecipeCorrections()))
    #expect(one.question == "No heading on this one. Put it:")
    #expect(one.alone == "On its own")
}
#endif

@Test func theQuestionCountsInWordsAsFarAsTen() {
    #expect(FirstLinesChoice.question(lines: 2) == "No heading on these two. Put them:")
    #expect(FirstLinesChoice.question(lines: 10) == "No heading on these ten. Put them:")
    #expect(FirstLinesChoice.question(lines: 11) == "No heading on these 11. Put them:")
}
