import Foundation
import Testing
@testable import RecipeTracker

// What the Gather checklist takes out of a note, against the invented recipes
// in `RecipeSamples` and the near misses that shaped its rules.

/// "Pan: Butter | Sliced potatoes", part by part, as the page shows them.
private func list(_ note: String, _ corrections: RecipeCorrections = RecipeCorrections()) -> [String] {
    GatherList(RecipeNote.parse(note, corrections: corrections), corrections: corrections).groups.map { group in
        let items = group.items.map(\.text).joined(separator: " | ")
        return group.title.map { "\($0): \(items)" } ?? items
    }
}

/// What one line gives.
private func things(_ line: String) -> [String] {
    GatherReader.pieces(in: line, marks: RecipeMarkScanner.marks(in: line)).map { String(line[$0.range]) }
}

private struct Expected: CustomTestStringConvertible {
    let sample: RecipeSamples.Sample
    var way = 0
    let lists: [String]
    var testDescription: String { "\(sample.name), way \(way + 1)" }
}

private let expected: [Expected] = [
    Expected(sample: RecipeSamples.lemonPotatoes, lists: [
        "butter",
        "in a bowl: two spoons honey | little bit mustard | 1-2 spoons lemon juice | a little stock",
        "in pan: sliced potatoes | paprika (just a pinch)",
        "a splash more stock",
    ]),
    Expected(sample: RecipeSamples.lemonPotatoes, way: 1, lists: [
        "Pan: Butter | Sliced potatoes",
        "Bowl: Lemon zest | Little honey | Chopped parsley | Toasted almonds",
        "Final: Splash of stock",
    ]),
    Expected(sample: RecipeSamples.barleyBroth, lists: [
        "1 cup barley | 3.5 cups stock",
        "On stove: butter | leeks + celery | Thyme",
        "In instant pot: Salt | White pepper | Bay leaf | Vinegar",
    ]),
    Expected(sample: RecipeSamples.tomatoGnocchi, lists: [
        "Butter | Chopped shallots | tomatoes | half cup cream and the gnocchi | basil",
    ]),
    Expected(sample: RecipeSamples.blackBeanTacos, lists: [
        "black beans over night (2/3 cup) | 2 red onions | 1 can sweetcorn | oil | cumin | smoked paprika | chipotle paste-3 cubes | tortillas",
    ]),
    Expected(sample: RecipeSamples.blackBeanTacos, way: 1, lists: [
        "black beans over night (2/3 cup) | 2 red onions | 4 garlic cloves | 1 lemon size piece of chocolate | 1/2 spoon cinnamon | lime | coriander",
    ]),
    Expected(sample: RecipeSamples.stuffedPeppers, lists: [
        "peppers | 2.5 onions",
        "In pan: Oil | mince | corn",
        "In pot: Oil | Cumin | Tomatoes + smoked salt | 1 bay leaf",
    ]),
    Expected(sample: RecipeSamples.fishTacos, lists: [
        "For fish: White fish 400 gm | Rice flour 1/4 cup | Smoked paprika 1 tsp | Limes 1-2 nos. | Salt to taste | White pepper a pinch | Oil to fry in",
        "For slaw: Red cabbage 1/2 cup packed | Carrot 1/3rd cup | Fresh dill few sprigs | Yoghurt 3/4th cup",
        "Assembly: For tacos: Corn tortillas as required | Hot sauce",
        "For plates: Rice 2 cups | Lime wedges",
    ]),
    Expected(sample: RecipeSamples.oliveTapenade, lists: [
        "Green Olive Tapenade: Green olives some 60 pieces | Capers one big spoon | Anchovies - use very little | Olive oil around half to 3/4 cup | thyme",
    ]),
    Expected(sample: RecipeSamples.tahiniDressing, lists: [
        "Sesame seeds | 1 teaspoon of maple syrup | 1 teaspoon of sumac | 1/3 cup of tahini | 1/3 cup of cider vinegar | 2 tbsp of warm water",
    ]),
    Expected(sample: RecipeSamples.empanadas, lists: ["Filling: raisins | beef | olives"]),
    Expected(sample: RecipeSamples.peanutNoodles, lists: [
        "Peanut & lime sauce: Peanut butter 3/4th cup | Soy sauce 2 tbsp | Lime juice 1/4 tsp (strained)",
        "For the noodles: Egg noodles 250 gm | Spring onions 2-3 nos. | Water as required",
    ]),
    Expected(sample: RecipeSamples.garlicBread, lists: []),
    Expected(sample: RecipeSamples.bananaBread, lists: []),
]

// MARK: - The invented recipes

@Test(arguments: expected)
private func everySampleGivesWhatThereIsToTakeOut(recipe: Expected) {
    #expect(list(recipe.sample.ways[recipe.way]) == recipe.lists)
}

@Test func everySampleIsCovered() {
    #expect(expected.count == RecipeSamples.all.flatMap(\.ways).count)
}

@Test(arguments: RecipeSamples.all.flatMap(\.ways))
func everyWordGatheredWasTyped(note: String) {
    let gathered = GatherList(RecipeNote.parse(note))
    for item in gathered.items {
        #expect(item.line?.contains(item.text) == true)
        #expect(note.contains(item.text))
        #expect(item.segments.map(\.text).joined() == item.text)
    }
    #expect(Set(gathered.items.map(\.id)).count == gathered.items.count, "Two with one id would tick together")
}

@Test func partsKeepTheirIconsAndAmountsTheirBold() throws {
    let gathered = GatherList(RecipeNote.parse(RecipeSamples.lemonPotatoes.ways[1]))
    #expect(gathered.groups.map(\.place) == [.pan, .bowl, .pan], "Final carries on the pan")
    let honey = try #require(gathered.groups[1].items.first { $0.text == "Little honey" })
    #expect(honey.segments.filter { $0.mark != nil }.map(\.text) == ["Little"])
    #expect(honey.line == "Little honey")
    #expect(honey.part == "bowl")
}

// MARK: - What a line gives

@Test(arguments: [
    // Something to put in gives the thing.
    ("Add salt", ["salt"]), ("add lime juice", ["lime juice"]), ("Splash in stock", ["stock"]), ("put in leeks", ["leeks"]),
    ("Add leeks to pan", ["leeks"]), ("Add the rice and let it bubble", ["rice"]), ("add little honey in pan", ["little honey"]),
    ("Season with salt and pepper", ["salt and pepper"]), ("Top with cheese and bake at 180 degrees for 20 mins", ["cheese"]),
    ("garnish parsley", ["parsley"]), ("Fill the tacos with beans", ["beans"]), ("Put pasta in pot of water", ["pasta", "water"]),
    ("Add leeks to pan with 1 cup stock", ["leeks", "1 cup stock"]), ("Mix everything with yoghurt", ["yoghurt"]),
    // What's cut or cooked has to be out too.
    ("Chop 2 carrots", ["2 carrots"]), ("Halve the peppers", ["peppers"]), ("Brown the mince", ["mince"]), ("Pat the fish dry", ["fish"]),
    ("Peel, chop and fry 2 leeks", ["2 leeks"]), ("Cut potatoes into small cubes", ["potatoes"]), ("5 carrots peel and cut (thin slices)", ["5 carrots"]),
    ("soak black beans over night (2/3 cup)", ["black beans over night (2/3 cup)"]), ("soak rice for 30 mins then drain", ["rice"]),
    // More than one thing to do in a line.
    ("Once soft, add cream", ["cream"]), ("after frying add the rice", ["rice"]), ("When hot, butter", ["butter"]),
    ("Heat oil in a pan over medium heat, add seeds and let them pop. Add chopped onions and sauté until golden.", ["oil", "seeds", "chopped onions"]),
    ("Tip the rice into the pan and stir in the peas", ["rice", "peas"]), ("In the same pan add 2 onions", ["2 onions"]),
    // A name is taken whole, and as typed.
    ("butter in pan", ["butter"]), ("leeks + celery", ["leeks + celery"]), ("Salt, pepper and oil", ["Salt, pepper and oil"]),
    ("1 can sweetcorn", ["1 can sweetcorn"]), ("paprika (just a pinch)", ["paprika (just a pinch)"]), ("2 eggs, beaten", ["2 eggs, beaten"]),
    ("thyme - very little", ["thyme - very little"]), ("Zest of 1 orange", ["Zest of 1 orange"]), ("Bread cut into cubes", ["Bread cut into cubes"]),
    ("a splash more stock if dry", ["a splash more stock"]), ("🍋 2 lemons", ["🍋 2 lemons"].map { String($0.dropFirst(2)) }),
    // Doing words that are as often how a thing is, or the thing.
    ("Brown sugar 2 tbsp", ["Brown sugar 2 tbsp"]), ("warm water", ["warm water"]), ("warm the tortillas", ["tortillas"]),
    ("Dry yeast 7 gm", ["Dry yeast 7 gm"]), ("Add orange juice and zest", ["orange juice and zest"]), ("Baking soda", ["Baking soda"]),
    ("Butter the bread", ["Butter the bread"]), ("pan fried noodles 200 gm", ["pan fried noodles 200 gm"]), ("mix in chili paste", ["chili paste"]),
    // A list in brackets after a cooking word.
    ("saute mode (butter, leeks + celery, stock-3 cubes, thyme)", ["butter", "leeks + celery", "stock-3 cubes", "thyme"]),
    ("sauté (onions)", ["onions"]), ("Make a paste (ginger, garlic, chili)", ["ginger", "garlic", "chili"]), ("make a paste with garlic and oil", ["garlic and oil"]),
    ("cook (covered, 5 mins)", []), ("mash (small pieces)", []),
])
func aLineGivesWhatToTakeOut(line: String, expected: [String]) {
    #expect(things(line) == expected)
    for thing in things(line) { #expect(line.contains(thing)) }
}

@Test(arguments: [
    "Let it foam up", "Fold nicely", "mash", "Toss", "14 minutes", "7 mins pressure cook", "Pressure cook for 8 mins", "check how thick it is",
    "cancel sauté mode and 9 pressure cook", "put in instant pot - 7 mins", "mash - sautee mode", "Lid on, leave for 6-7 mins", "Put lid on and let simmer for 9 mins",
    "stir together", "mash everything", "turn them once", "add more if needed", "Stir so nothing sticks", "Steam for 4 mins in microwave. Keep them firm",
    "tip everything from bowl into pan", "scrape bowl content into pan", "roll and cut circles", "make parcels", "make dough and seal", "bake", "Rinse after peeling",
    "Keep overnite in fridge and take out one hour before serving", "Simmer 10 mins, stirring often", "don't add salt", "Potatoes should be soft", "Season to taste",
    "Cook on low flame", "cut in half", "5 minutes rest", "Take out of the oven", "Serve hot", "Serves 4", "...", "",
])
func aLineThatOnlySaysWhatToDoGivesNothing(line: String) {
    #expect(things(line).isEmpty)
}

// MARK: - What's on the list already

@Test func nothingIsListedTwiceInOnePart() {
    #expect(list("Pan:\n* Sliced potatoes\n* Add potatoes to pan\n* add salt\n* salt") == ["Pan: Sliced potatoes | salt"])
    #expect(list("* 1/3 spoon salt\n* 5 Tomatoes\n* dry white beans\n* add salt\n* tomato\n* white beans and tomatoes") == ["1/3 spoon salt | 5 Tomatoes | dry white beans"])
    #expect(list("* brown lentils (1/3 cup)\n* split lentils (1/3 cup)\n* then add the lentils") == ["brown lentils (1/3 cup) | split lentils (1/3 cup)"])
    #expect(list("* lime\n* more lime if it needs it") == ["lime"])
    #expect(list("* fry (onions, leeks)\n* sautee mode (leeks, butter)") == ["onions | leeks | butter"])
}

/// The last word decides what a thing is, and the one before it can make it
/// something else.
@Test func aThingIsntARepeatForSharingAWord() {
    #expect(list("* onion garlic paste\n* add garlic") == ["onion garlic paste | garlic"])
    #expect(list("* Peanut butter\n* add butter") == ["Peanut butter | butter"])
    #expect(list("* soy sauce\n* add the sauce") == ["soy sauce | sauce"])
    #expect(list("* smoked chili flakes\n* 3 fresh chilies") == ["smoked chili flakes | 3 fresh chilies"])
}

@Test func theSameThingInTwoPartsIsInBoth() {
    #expect(list("Pan:\n* add salt\n* chili powder\n\nBowl:\n* salt\n* chili powder") == ["Pan: salt | chili powder", "Bowl: salt | chili powder"])
}

@Test func whatWasCutUpEarlierIsntTakenOutAgain() {
    let note = "* Chop leeks\n* Chop 3.5 onions\n* In pan:\n   * Oil\n   * Tip leeks in and fry\n* In pot:\n   * Fry onions + mash\n   * 2 onions\n* Stir leeks into pot"
    #expect(list(note) == ["leeks | 3.5 onions", "In pan: Oil", "In pot: 2 onions"], "Two more, with an amount of their own, are two more")
}

@Test func whatTheRecipeMakesItselfIsntTakenOut() {
    #expect(list("For fishcakes\nIngredients:\nFish 400 gm\n\nGreen sauce\nIngredients:\nParsley\n\nFor buns\nIngredients:\nBuns\nFried fishcake\nGreen sauce 2 tbsp\nHot sauce") == [
        "For fishcakes: Fish 400 gm", "Green sauce: Parsley", "For buns: Buns | Hot sauce",
    ])
    #expect(list("For the filling:\n* corn\n\nTortilas:\n* flour\n\nFinal:\n* fill tortillas with filling") == ["For the filling: corn", "Tortilas: flour"])
    #expect(list("Batter:\n* flour\n\nPan:\n* butter") == ["Batter: flour", "Pan: butter"], "A letter's difference in a short word is another word")
    #expect(list("Pan:\n* salsa\n\nSalsa:\n* tomatoes") == ["Pan: salsa", "Salsa: tomatoes"], "Only what's further up")
    #expect(list("Pan:\n* leeks\n\nBowl:\n* fried leeks\n* fried onions") == ["Pan: leeks", "Bowl: fried onions"], "Nobody fried the onions here")
    #expect(list("Rice:\n* rice\n* soak") == ["Rice: rice"], "Its own heading says what it is, not that it's made")
}

/// "Chickpeas", then "Rinse", "peel": the heading is the only place that says what.
@Test func aHeadingIsWhatItsFirstLineIsAbout() {
    #expect(list("Chickpeas\n1.) Rinse\n2.) peel\n3.) mix in cumin\n\nWraps\n1.) fill with chickpeas") == ["Chickpeas: Chickpeas | cumin"])
    #expect(list("Pan:\n* wash\n* oil") == ["Pan: oil"])
    #expect(list("Dough\n1.) knead\n2.) rest") == [])
}

// MARK: - Ingredients and Method

@Test func underIngredientsIsEveryLineAndUnderMethodNone() {
    #expect(list("Soup\nIngredients:\nWash the leeks\nOil\nOlive oil\nMix\nMethod:\nAdd 2 carrots") == ["Soup: Wash the leeks | Oil | Olive oil | Mix"])
    #expect(list("Soup\nIngredients:\nMethod:\nAdd 2 carrots") == ["Soup: 2 carrots"], "With no ingredients written down, the method is all there is")
    #expect(list("Soup\nMethod:\nAdd 2 carrots\nsalt") == ["Soup: 2 carrots | salt"])
    // A method nobody labelled, after a gap, and ingredients that had one.
    #expect(list("Ingredients:\nleeks\noil\n\nFry leeks in oil\nAdd stock") == ["leeks | oil"])
    #expect(list("Ingredients:\nleeks\noil\n\n2 carrots\nFry them") == ["leeks | oil", "2 carrots"])
}

@Test func nothingToTakeOutIsAnEmptyList() {
    for note in ["", "https://example.com/a", "1.) bake\n2.) let it cool", "Pan:\n\nBowl:"] {
        #expect(GatherList(RecipeNote.parse(note)).isEmpty)
    }
}

@Test func aLongNoteIsReadQuickly() {
    let note = (0..<5_000).map { "* add \($0) spoons of thing\(String($0, radix: 26).filter(\.isLetter))x and leeks to pan" }.joined(separator: "\n")
    let parsed = RecipeNote.parse(note)
    let clock = ContinuousClock()
    let took = clock.measure { _ = GatherList(parsed) }
    #expect(took < .seconds(5), "Took \(took)")
}

// MARK: - What the person changed

private let dish = "Pan:\n* Oil\n* leeks\n\nPot:\n* Oil\n* fry (onions, salt)"

private func item(_ text: String, in note: String = dish, part: String = "pan") throws -> GatherList.Item {
    try #require(GatherList(RecipeNote.parse(note)).items.first { $0.text == text && $0.part == part })
}

@Test func aThingLeftOutStaysOutWhenOtherLinesChange() throws {
    var corrections = RecipeCorrections()
    corrections.leaveOut(try item("Oil"))
    corrections.leaveOut(try item("salt", part: "pot"))
    corrections.leaveOut(try item("salt", part: "pot"))
    let restored = RecipeCorrections.decode(corrections.encoded)
    #expect(restored == corrections)
    #expect(list(dish, restored) == ["Pan: leeks", "Pot: Oil | onions"], "The pot's oil is another line, and the onions another thing on it")

    #expect(list("Pan:\n* Butter\n* OIL\n* carrots\n\nPot:\n* Oil\n* stock", restored) == ["Pan: Butter | carrots", "Pot: Oil | stock"])
    #expect(list("Frying pan:\n* Oil\n* leeks", restored) == ["Frying pan: leeks"], "Its heading was reworded, and it's still the same line")
    #expect(list("Pan:\n* Sunflower oil", restored) == ["Pan: Sunflower oil"], "Another line now")

    let left = GatherList(RecipeNote.parse(dish), corrections: restored).leftOut
    #expect(left.map(\.text) == ["Oil", "salt"])
    var undone = restored
    left.forEach { undone.putBack($0) }
    #expect(undone.encoded.isEmpty, "Put back is the same as never left out")
}

@Test func somethingAddedComesLast() throws {
    var corrections = RecipeCorrections()
    corrections.add("  Ice ")
    corrections.add("ice")
    corrections.add("\n")
    corrections.add("2 bowls")
    #expect(corrections.added == ["Ice", "2 bowls"])
    let restored = RecipeCorrections.decode(corrections.encoded)
    #expect(list(dish, restored) == ["Pan: Oil | leeks", "Pot: Oil | onions | salt", "Ice | 2 bowls"])
    #expect(list("Pan:\n* carrots", restored) == ["Pan: carrots", "Ice | 2 bowls"], "About the recipe, not a line of it")

    let gathered = GatherList(RecipeNote.parse(dish), corrections: restored)
    let ice = try #require(gathered.items.first { $0.isAdded })
    #expect(gathered.groups.last?.isAdded == true)
    var changed = restored
    changed.leaveOut(ice)
    #expect(changed.added == ["2 bowls"])
    #expect(GatherList(RecipeNote.parse(dish), corrections: changed).leftOut.isEmpty, "Gone, not left out")
}

@Test func gatherCorrectionsKeepWhatTheyCanRead() {
    let corrections = RecipeCorrections.decode(
        #"{"places": {"bowl": "pot"}, "leftOut": [3, {"line": "oil"}, {"line": "oil", "item": "oil", "part": "pan", "why": 1}], "added": [null, "Ice", {}]}"#
    )
    #expect(corrections.place(forHeading: "bowl") == .place(.pot))
    #expect(corrections.added == ["Ice"])
    #expect(list(dish, corrections) == ["Pan: leeks", "Pot: Oil | onions | salt", "Ice"])
    #expect(list(dish, RecipeCorrections.decode(#"{"leftOut": "oil", "added": 3}"#)) == list(dish))
}

@MainActor
@Test func leavingSomethingOutNeverTouchesTheNote() throws {
    let way = SharedRecipe(name: "Soup", cookbook: makeCookbook()).addWay(note: dish)
    #expect(way.gathered.items.count == 5)
    var corrections = way.corrections
    corrections.leaveOut(way.gathered.items[0])
    way.update(note: way.note, corrections: corrections)
    #expect(way.note == dish)
    #expect(way.gathered.items.count == 4)
    #expect(way.parsed.groups == RecipeNote.parse(dish).groups, "The recipe still shows every line")
    way.update(note: dish + "\n* stock", corrections: way.corrections)
    #expect(way.gathered.items.map(\.text) == ["leeks", "Oil", "onions", "salt", "stock"])
}

// MARK: - Ticks

private let start = Date(timeIntervalSince1970: 1_780_000_000)

private func freshDefaults() -> UserDefaults {
    let name = "GatherTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@MainActor
@Test func ticksAreForOneWayAndOneCook() throws {
    let defaults = freshDefaults()
    let (oil, leeks) = (try item("Oil"), try item("leeks"))
    let ticks = GatherTicks(defaults: defaults, asOf: start)
    #expect(ticks.ticked(way: "a", asOf: start).isEmpty)
    ticks.toggle(oil, way: "a", asOf: start)
    ticks.toggle(leeks, way: "a", asOf: start)
    #expect(ticks.ticked(way: "a", asOf: start) == [oil.id, leeks.id])
    #expect(ticks.ticked(way: "b", asOf: start).isEmpty, "Another way is another lot")
    #expect(!ticks.ticked(way: "a", asOf: start).contains(try item("Oil", part: "pot").id), "Nor is the pot's oil the pan's")

    // Closed and opened, and with another line edited meanwhile.
    let reopened = GatherTicks(defaults: defaults, asOf: start.addingTimeInterval(3_600))
    #expect(reopened.ticked(way: "a", asOf: start.addingTimeInterval(3_600)) == [oil.id, leeks.id])
    #expect(try item("leeks", in: "Pan:\n* Butter\n* Oil\n* leeks").id == leeks.id)
    reopened.toggle(oil, way: "a", asOf: start.addingTimeInterval(3_600))
    #expect(reopened.ticked(way: "a", asOf: start.addingTimeInterval(3_600)) == [leeks.id])

    // Done, or Start Over.
    reopened.toggle(oil, way: "b", asOf: start)
    reopened.clear(way: "a")
    #expect(reopened.ticked(way: "a", asOf: start).isEmpty)
    #expect(GatherTicks(defaults: defaults, asOf: start).ticked(way: "b", asOf: start) == [oil.id])
    reopened.toggle(oil, way: "b", asOf: start)
    #expect(defaults.data(forKey: GatherTicks.defaultsKey) == nil, "Nothing ticked is nothing kept")
}

@MainActor
@Test func ticksAreGoneTheNextDay() throws {
    let defaults = freshDefaults()
    let ticks = GatherTicks(defaults: defaults, asOf: start)
    ticks.toggle(try item("Oil"), way: "a", asOf: start)
    let later = start.addingTimeInterval(20 * 3_600)
    ticks.toggle(try item("leeks"), way: "a", asOf: later)
    #expect(ticks.ticked(way: "a", asOf: start.addingTimeInterval(30 * 3_600)).count == 2, "A day from the last one ticked")
    #expect(ticks.ticked(way: "a", asOf: later.addingTimeInterval(25 * 3_600)).isEmpty, "With the app left open all night too")
    ticks.toggle(try item("Oil"), way: "a", asOf: later.addingTimeInterval(25 * 3_600))
    #expect(ticks.ticked(way: "a", asOf: later.addingTimeInterval(25 * 3_600)).count == 1, "Yesterday's don't come back with today's first")
    #expect(GatherTicks(defaults: defaults, asOf: later.addingTimeInterval(60 * 3_600)).ticked(way: "a", asOf: later).isEmpty)
}

// MARK: - Where cooking opens

@Test func cookingOpensOnGatherOnlyWhenItIsStarting() {
    let something = GatherList(RecipeNote.parse(dish))
    let nothing = GatherList(RecipeNote.parse("* bake"))
    #expect(CookOpening(list: something, isAtALine: false, hasTimer: false) == .gather)
    #expect(CookOpening(list: something, isAtALine: true, hasTimer: false) == .lines)
    #expect(CookOpening(list: something, isAtALine: false, hasTimer: true) == .lines)
    #expect(CookOpening(list: nothing, isAtALine: false, hasTimer: false) == .lines)
}

@Test func theCountIsOfWhatIsOnTheListNow() throws {
    let (oil, leeks) = (try item("Oil"), try item("leeks"))
    let ticked: Set<String> = [oil.id, leeks.id]
    #expect(GatherList(RecipeNote.parse(dish)).count(tickedIn: ticked) == 2)
    var corrections = RecipeCorrections()
    corrections.leaveOut(oil)
    let shorter = GatherList(RecipeNote.parse(dish), corrections: corrections)
    #expect(shorter.count(tickedIn: ticked) == 1, "Ticked, then taken off the list")
    #expect(shorter.items.count == 4)
    #expect(GatherList(RecipeNote.parse("Pan:\n* butter")).count(tickedIn: ticked) == 0, "Their lines have gone")
}

/// Everything taken off the list by hand: cooking opens at the first line, and
/// back from there is still where it can be put on again.
@Test func aListLeftEmptyByHandStillHasAPage() throws {
    let note = RecipeNote.parse("Pan:\n* Oil")
    var corrections = RecipeCorrections()
    corrections.leaveOut(try item("Oil", in: "Pan:\n* Oil"))
    let list = GatherList(note, corrections: corrections)
    #expect(list.isEmpty && list.hasPage)
    #expect(CookOpening(list: list, isAtALine: false, hasTimer: false) == .lines)
    #expect(!GatherList(RecipeNote.parse("* bake")).hasPage)
}

@Test func aCookIsUntouchedUntilALineIsTurned() {
    let plan = CookPlan(RecipeNote.parse(dish))
    var position = CookPosition()
    #expect(position.isUntouched)
    position.next(in: plan)
    #expect(!position.isUntouched)
    position.back(in: plan)
    #expect(position.isUntouched, "Back at the top, with nothing done elsewhere")
    position.go(toPart: 1, in: plan)
    position.go(toPart: 0, in: plan)
    #expect(position.isFirst(in: plan) && !position.isUntouched, "The pot has been started")
}

@MainActor
@Test func aCookThatIsOverLeavesNothingOnThisDevice() throws {
    let recipe = SharedRecipe(name: "Soup", cookbook: makeCookbook())
    let (way, other) = (recipe.addWay(note: dish), recipe.addWay(note: dish))
    try recipe.managedObjectContext?.obtainPermanentIDs(for: [way, other])
    let plan = CookPlan(way.parsed)
    for way in [way, other] {
        GatherTicks.shared.toggle(way.gathered.items[0], way: way.uri)
        CookProgress.shared.save(CookPosition(step: 2), way: way.uri, in: plan)
    }
    way.forgetCookOnThisDevice()
    #expect(GatherTicks.shared.ticked(way: way.uri).isEmpty)
    #expect(CookProgress.shared.position(way: way.uri, in: plan) == nil)
    #expect(GatherTicks.shared.ticked(way: other.uri).count == 1, "The other way is another cook")
    recipe.forgetOnThisDevice()
    #expect(GatherTicks.shared.ticked(way: other.uri).isEmpty)
    #expect(CookProgress.shared.position(way: other.uri, in: plan) == nil)
}
