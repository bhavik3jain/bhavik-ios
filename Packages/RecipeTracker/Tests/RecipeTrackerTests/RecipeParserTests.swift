import Foundation
import Testing
@testable import RecipeTracker

// The parser against the invented notes in `RecipeSamples` (the same ones
// `-RecipeSeed` puts on a simulator) and the near misses that shaped it.

private func parse(_ sample: RecipeSamples.Sample, way: Int = 0, corrections: RecipeCorrections = RecipeCorrections()) -> RecipeNote {
    RecipeNote.parse(sample.ways[way], corrections: corrections)
}

private func marked(_ line: RecipeLine, _ matches: (RecipeMark.Kind) -> Bool) -> [String] {
    line.marks.filter { matches($0.kind) }.map { String(line.text[$0.range]) }
}

private func amounts(_ text: String) -> [String] {
    RecipeMarkScanner.marks(in: text).filter { $0.kind == .amount }.map { String(text[$0.range]) }
}

private func nights(_ text: String) -> [String] {
    RecipeMarkScanner.marks(in: text).filter { $0.kind == .nightBefore }.map { String(text[$0.range]) }
}

/// "3-4 mins 180-240", for every timer in a line.
private func times(_ text: String) -> [String] {
    RecipeMarkScanner.marks(in: text).compactMap { mark in
        mark.time.map { "\(text[mark.range]) \($0.minSeconds)-\($0.maxSeconds)" }
    }
}

private let everyNote: [String] = RecipeSamples.all.flatMap(\.ways)

// MARK: - Nothing is ever lost

@Test(arguments: everyNote)
func everyCharacterOfANoteComesBack(note: String) {
    let parsed = RecipeNote.parse(note)
    #expect(characters(parsed.typedLines.joined()) == characters(note))
    // Line for line, exactly as typed.
    let typed = note.split(whereSeparator: \.isNewline).map(String.init).filter { $0.contains { !$0.isWhitespace } }
    #expect(parsed.typedLines == typed)
}

@Test(arguments: everyNote)
func aLinesSegmentsJoinBackIntoTheLine(note: String) {
    for line in RecipeNote.parse(note).lines {
        #expect(line.segments.map(\.text).joined() == line.text)
        #expect(line.raw.contains(line.text))
        if let marker = line.marker { #expect(line.raw.contains(marker)) }
    }
}

// MARK: - Shapes

@Test func headingsWithPlacesBecomeStationsAndTheBowlJoinsThePan() {
    let note = parse(RecipeSamples.lemonPotatoes, way: 1)
    #expect(note.groups.map(\.title) == ["Pan", "Bowl", "Final"])
    #expect(note.groups.map(\.shownLines.count) == [4, 4, 3])
    #expect(note.groups.map(\.place) == [.pan, .bowl, .pan], "Final carries on the pan")
    #expect(note.groups.map(\.inheritsPlace) == [false, false, true])
    #expect(note.groups[1].goesInto == 0)
    #expect(note.groups[1].joinsAt == 2)
    #expect(note.groups[2].lines[0].transfer == RecipeTransfer(from: .bowl, to: .pan))
    #expect(marked(note.groups[1].lines[1]) { $0 == .amount } == ["Little"])
    #expect(note.groups[0].lines[3].marks.first?.time == RecipeTime(minSeconds: 360, maxSeconds: 420))
}

@Test func plainLinesBetweenListsStandOnTheirOwn() {
    let note = parse(RecipeSamples.lemonPotatoes)
    #expect(note.groups.map(\.title) == [nil, "in a bowl", "in pan", nil])
    #expect(note.groups[0].lines.map(\.text) == ["butter in pan"], "The first thing to do, not a title over the bowl")
    #expect(note.groups[3].lines.map(\.text) == [
        "tip everything from bowl into pan", "a splash more stock if dry", "cook for 8 minutes",
    ])
    #expect(note.groups[1].goesInto == 2)
    #expect(note.groups[1].joinsAt == 3)
    #expect(note.groups[3].place == .pan)
    #expect(note.groups[0].place == nil, "Nothing headed it, so nothing says where")
}

@Test func firstLinesWithNoHeadingAreTheirOwnGroup() {
    let note = parse(RecipeSamples.barleyBroth)
    #expect(note.groups.map(\.title) == [nil, "On stove", "In instant pot"])
    #expect(note.groups.map(\.shownLines.count) == [3, 3, 4])
    #expect(note.groups.map(\.place) == [nil, .stove, .instantPot])
    #expect(note.groups.allSatisfy { $0.goesInto == nil }, "Nothing says what goes into what")
}

@Test func numbersShowAsTypedRepeatsAndGapsIncluded() {
    let note = parse(RecipeSamples.tomatoGnocchi)
    #expect(note.groups.count == 1)
    #expect(note.lines.map(\.number) == ["1", "2", "3", "4", "5", "5", "7", "8"])
    #expect(note.lines.map(\.marker) == ["1.)", "2.)", "3.)", "4.)", "5.)", "5.)", "7.)", "8.)"])
    #expect(note.lines.flatMap { marked($0) { if case .time = $0 { true } else { false } } } == ["3 minutes", "2 minutes"])
    #expect(marked(note.lines[4]) { $0 == .amount } == ["half cup"])
}

@Test func aBulletWithDeeperBulletsUnderItIsAHeading() {
    let note = parse(RecipeSamples.stuffedPeppers)
    #expect(note.groups.map(\.title) == [nil, "In pan", "In pot", nil])
    #expect(note.groups.map(\.shownLines.count) == [3, 3, 5, 1])
    #expect(note.groups.map(\.place) == [nil, .pan, .pot, nil])
    #expect(note.groups[1].lines.allSatisfy { $0.level == 0 }, "Their depth only said they were in the pan")
    #expect(note.groups[3].lines[0].text == "Spoon mince into peppers")
    #expect(note.groups.allSatisfy { $0.goesInto == nil }, "It names no pan and no pot")
}

@Test func ingredientsAndMethodAreInsideThePartAboveThem() {
    let note = parse(RecipeSamples.fishTacos)
    #expect(note.groups.map(\.title) == ["For fish", "For slaw", "Assembly: For tacos", "For plates"])
    #expect(note.groups.map { $0.blocks.map { $0.subheading?.title } } == [
        ["Ingredients", "Method"], ["Ingredients", "Method"], ["Ingredients"], ["Ingredients"],
    ])
    #expect(note.groups[0].blocks.map(\.lines.count) == [7, 4], "The gap in the method doesn't start a part")
    #expect(note.groups[2].labels.map(\.title) == ["Assembly"], "A label, not an empty card")
    #expect(note.groups[2].heading?.title == "For tacos")
    #expect(note.groups.map { $0.lines.compactMap { line in marked(line) { $0 == .amount }.first }.count } == [7, 4, 1, 1])
}

@Test func plainParagraphsSplitAtABlankLine() {
    let note = parse(RecipeSamples.oliveTapenade)
    #expect(note.groups.map(\.title) == ["Green Olive Tapenade", nil])
    #expect(note.groups[0].heading?.raw == "**Green Olive Tapenade**", "The asterisks are only hidden")
    #expect(note.groups[0].blocks.map { $0.subheading?.title } == ["Ingredients"])
    #expect(note.groups.map(\.shownLines.count) == [5, 4])
    #expect(note.nightBeforeWords == ["Keep overnite in fridge and take out one hour before serving"])
    #expect(note.lines.flatMap { marked($0) { $0 == .amount } } == ["60 pieces", "one big spoon", "little", "half to 3/4 cup"])
    #expect(note.lines.allSatisfy { $0.marks.allSatisfy { $0.time == nil } }, "One hour before is when, not how long")
}

@Test func shortLinesOverAListAreHeadingsWithoutAColon() {
    let note = parse(RecipeSamples.empanadas)
    #expect(note.groups.map(\.title) == ["Filling", "Empanadas"])
    #expect(note.groups.map(\.shownLines.count) == [3, 3])
}

@Test func anAddressStandsApartFromTheRecipeUnderIt() {
    let note = parse(RecipeSamples.peanutNoodles)
    #expect(note.groups[0].isOnlyLinks)
    #expect(note.links.map(\.host) == ["example.com"])
    #expect(note.links.map(\.isVideo) == [false])
    #expect(note.groups.dropFirst().map(\.title) == ["Peanut & lime sauce", "For the noodles"])
    #expect(!note.isOnlyLinks)

    let only = parse(RecipeSamples.garlicBread)
    #expect(only.isOnlyLinks)
    #expect(only.links.first?.isVideo == true)
    #expect(only.links.first?.host == "youtube.com")
    #expect(only.links.first?.title == nil)
}

@Test func nothingWrittenIsNoGroups() {
    for empty in ["", "\n", "  \n\t\n   "] {
        let note = RecipeNote.parse(empty)
        #expect(note.isEmpty)
        #expect(note.lines.isEmpty)
        #expect(!note.isOnlyLinks)
    }
}

// MARK: - Headings, and what isn't one

@Test(arguments: [
    ("Pan:\n* oil", "Pan"), ("in a bowl:\n* salt", "in a bowl"), ("**Sauce**\nsalt", "Sauce"),
    ("**Sauce:**\nsalt", "Sauce"), ("**Sauce**:\nsalt", "Sauce"), ("Beans\n1.) Soak", "Beans"),
    ("For the salad\nIngredients\nLettuce", "For the salad"), ("* In pan:\n   * oil", "In pan"),
    ("1.) For the sauce:\n\t- salt", "For the sauce"), ("Sweet & sour glaze\n• sugar", "Sweet & sour glaze"),
])
func aHeadingIsShownAsTypedWithoutItsColon(note: String, title: String) {
    let parsed = RecipeNote.parse(note)
    #expect(parsed.groups.map(\.title) == [title])
    #expect(characters(parsed.typedLines.joined()) == characters(note))
}

@Test(arguments: [
    // A bullet ending in a colon with nothing deeper under it.
    "* In pan:\n* oil",
    // Nothing straight under it.
    "Beans\n\n1.) Soak",
    // Something to do, or to put in.
    "2 cups rice\n* rinse it", "Boil for 5 mins\n* stir", "Let it rest.\n* then slice",
    "A sentence that goes on for much longer than any heading would\n* salt",
])
func theseAreNotHeadings(note: String) {
    #expect(RecipeNote.parse(note).groups.allSatisfy { $0.heading == nil })
}

@Test func aPlaceByItselfIsAHeadingEvenStraightAfterAList() {
    let note = RecipeNote.parse("Bowl\n* chilli\nPan\n* oil\nFinally\n* stir")
    #expect(note.groups.map(\.title) == ["Bowl", "Pan", "Finally"])
    let prose = RecipeNote.parse("Bowl\n* chilli\nturn on the pan\n* oil")
    #expect(prose.groups.map(\.title) == ["Bowl", nil])
}

@Test func aHeadingWithNothingUnderItIsKeptAtTheEnd() {
    let note = RecipeNote.parse("Pan:\n* oil\n\nTo serve:")
    #expect(note.groups.map(\.title) == ["Pan", "To serve"])
    #expect(note.groups[1].lines.isEmpty)
}

@Test func ingredientsWithNoPartAboveThemMakeOne() {
    let note = RecipeNote.parse("Ingredients\n* rice\n* water\n\nmethod:\n* boil")
    #expect(note.groups.count == 1)
    #expect(note.groups[0].title == nil)
    #expect(note.groups[0].blocks.map { $0.subheading?.title } == ["Ingredients", "method"])
}

@Test func aLabelTypedWithAColonStillLabels() {
    let note = RecipeNote.parse("Assembly:\nFor tacos\nIngredients:\nPitta\n\nFor bowls\nIngredients:\nRice")
    #expect(note.groups.map(\.title) == ["Assembly: For tacos", "For bowls"])
}

@Test func deeperBulletsUnderAnOrdinaryLineStayIndented() {
    let note = RecipeNote.parse("- Make the rub\n  - salt\n  - cumin\n    - toasted\n- Rub it in\n\ta second line")
    #expect(note.groups.count == 1)
    #expect(note.lines.map(\.level) == [0, 1, 1, 2, 0, 1])
}

@Test func aGapInAListStaysOneList() {
    let note = RecipeNote.parse("* rice\n* water\n\n* salt")
    #expect(note.groups.count == 1)
    #expect(note.lines.map(\.hasBlankAbove) == [false, false, true])
}

// MARK: - Markers

@Test(arguments: [
    ("* oil", "*", "oil"), ("- oil", "-", "oil"), ("• oil", "•", "oil"), ("•\toil", "•", "oil"), ("*oil", "*", "oil"),
    ("1.) oil", "1.)", "oil"), ("1. oil", "1.", "oil"), ("1) oil", "1)", "oil"), ("12.)oil", "12.)", "oil"),
    ("- [ ] oil", "- [ ]", "oil"), ("   * oil", "*", "oil"),
])
func markersAreReadAsTyped(line: String, marker: String, text: String) {
    let parsed = RecipeNote.parse(line).lines[0]
    #expect(parsed.marker == marker)
    #expect(parsed.text == text)
    #expect(parsed.raw == line)
}

@Test(arguments: ["2.5 cups water", "-5 degrees outside", "*maybe* a chilli", "6-7 cloves", "2024) not a step", "oil"])
func theseHaveNoMarker(line: String) {
    let parsed = RecipeNote.parse(line).lines[0]
    #expect(parsed.marker == nil)
    #expect(parsed.text == line)
}

// MARK: - Amounts

@Test(arguments: [
    ("1 cup rice", ["1 cup"]), ("2.5 cups water", ["2.5 cups"]), ("rice (1/4 cup)", ["1/4 cup"]),
    ("Spring greens 1/3rd cup", ["1/3rd cup"]), ("Ketchup 3/4th cup", ["3/4th cup"]), ("Garlic 5-6 cloves", ["5-6 cloves"]),
    ("Limes 2-3 nos.", ["2-3 nos."]), ("add 1 TSP of bicarb", ["1 TSP"]), ("Halloumi 500 gm", ["500 gm"]),
    ("2 rock size chocolate", ["2 rock size"]), ("stock-2 cubes", ["2 cubes"]), ("1 can tomatoes", ["1 can"]),
    ("Parsley 1/2 cup packed", ["1/2 cup packed"]), ("Dill few sprigs", ["few sprigs"]), ("Salt to taste", ["to taste"]),
    ("Pepper a pinch", ["a pinch"]), ("Water as required", ["as required"]), ("one spoon chilli", ["one spoon"]),
    ("little bit cumin", ["little bit"]), ("Little nutmeg", ["Little"]), ("3 potatoes", ["3"]), ("12 garlic cloves", ["12"]),
    ("2-3 green olives", ["2-3"]), ("Eggs 2", ["2"]), ("Olives 2 (chopped)", ["2"]), ("½ cup milk", ["½ cup"]),
    ("1 1/2 tsp salt", ["1 1/2 tsp"]), ("500g flour, 2tbsp oil", ["500g", "2tbsp"]), ("half to 3/4 cup", ["half to 3/4 cup"]),
])
func amountsAreFound(text: String, expected: [String]) {
    #expect(amounts(text) == expected)
}

@Test(arguments: [
    "Oven at 350 for crisp edges", "Heat to 180 C", "Step 2 sauce", "Let it cool down", "chopped red onions",
    "add extra if needed", "(medium size cuts)", "use one without oil", "Serves 4 people", "2% milk", "after 2 days",
    "cup of tea on the side", "candied peel", "7up", "3 whistles",
])
func theseAreLeftPlain(text: String) {
    #expect(RecipeMarkScanner.marks(in: text).isEmpty)
}

// MARK: - Times and nights

@Test(arguments: [
    ("for 3-4 mins", ["3-4 mins 180-240"]), ("12 minutes", ["12 minutes 720-720"]), ("chill 2-3 hours", ["2-3 hours 7200-10800"]),
    ("12 pressure cook", ["12 720-720"]), ("10-12 pressure cook", ["10-12 600-720"]), ("5 mins pressure cook", ["5 mins 300-300"]),
    ("1 hour 30 mins in the oven", ["1 hour 30 mins 5400-5400"]), ("half an hour", ["half an hour 1800-1800"]),
    ("3 to 4 mins", ["3 to 4 mins 180-240"]), ("30 secs then 2 min.", ["30 secs 30-30", "2 min 120-120"]),
    ("1.5 hrs", ["1.5 hrs 5400-5400"]), ("a 10-minute rest", ["10-minute 600-600"]), ("soak for 2 hours", ["2 hours 7200-7200"]),
    ("5 more minutes", ["5 more minutes 300-300"]), ("4-3 mins", ["4-3 mins 180-240"]),
])
func timesAreFoundAndWorkedOut(text: String, expected: [String]) {
    #expect(times(text) == expected)
    #expect(amounts(text).isEmpty)
}

@Test(arguments: [
    "take out one hour before they arrive", "2 hours ahead", "99999999999999999999 hours", "0 mins", "leave 3 days", "1/0 mins",
    "12 minted peas",
])
func theseAreNotTimers(text: String) {
    #expect(times(text).isEmpty)
}

@Test(arguments: [
    ("soak overnight", ["overnight"]), ("soak over night", ["over night"]), ("keep overnite", ["overnite"]),
    ("soak 7-8 hours or overnight", ["7-8 hours or overnight"]), ("overnight or 8 hours", ["overnight or 8 hours"]),
    ("soak for 8 hours", ["8 hours"]), ("soaked 6 hrs", ["6 hrs"]), ("start the night before", ["the night before"]),
])
func theNightBeforeIsFound(text: String, expected: [String]) {
    #expect(nights(text) == expected)
    #expect(times(text).isEmpty)
}

@Test func aLongChillIsATimerAndAShortSoakIsToo() {
    #expect(nights("refrigerate 8 hours").isEmpty)
    #expect(times("refrigerate 8 hours").count == 1)
    #expect(nights("soak 4-5 hours").isEmpty)
    #expect(times("soak 4-5 hours").count == 1)
}

@Test(arguments: [
    (RecipeTime(minSeconds: 180, maxSeconds: 240), "3 to 4 minute"), (RecipeTime(minSeconds: 720, maxSeconds: 720), "12 minute"),
    (RecipeTime(minSeconds: 7_200, maxSeconds: 10_800), "2 to 3 hour"), (RecipeTime(minSeconds: 5_400, maxSeconds: 5_400), "1 hour 30 minute"),
    (RecipeTime(minSeconds: 90, maxSeconds: 120), "90 to 120 second"), (RecipeTime(minSeconds: 30, maxSeconds: 30), "30 second"),
])
func aTimeIsSpokenInFull(time: RecipeTime, spoken: String) {
    #expect(time.spokenDuration == spoken)
}

// MARK: - Places

@Test(arguments: [
    ("In instant pot", RecipePlace.instantPot), ("Pressure cooker", .instantPot), ("Saute mode", .instantPot),
    ("sautee mode", .instantPot), ("Sauté mode", .instantPot), ("Saute\u{301} mode", .instantPot), ("Pan", .pan), ("In the wok", .pan),
    ("in a bowl", .bowl), ("Pot", .pot), ("On stove", .stove), ("Oven", .oven), ("To bake", .oven), ("Microwave", .microwave),
    ("Food processor", .chopper), ("Blender", .chopper), ("To grind", .chopper),
])
func placesAreReadFromHeadings(title: String, place: RecipePlace) {
    #expect(RecipePlaceFinder.place(inHeading: title) == place)
}

@Test(arguments: [
    "Potatoes", "Pancakes", "Saucepan lids", "Baking soda", "Baking powder", "1 can baked beans", "Spotted dick", "Japan", "Bowling",
    "Company salad", "Expand", "Final",
])
func theseAreNotPlaces(text: String) {
    #expect(RecipePlaceFinder.place(inHeading: text) == nil)
}

@Test(arguments: [
    ("scrape bowl into pan", RecipePlace.bowl, RecipePlace.pan), ("tip everything from bowl into pan", .bowl, .pan),
    ("pour the bowl into the hot pan", .bowl, .pan), ("bowl into pan", .bowl, .pan), ("add to pan from bowl", .bowl, .pan),
    ("mix in bowl and add it to the pot", .bowl, .pot), ("Once soft, add bowl mixture to pan", .bowl, .pan),
    ("put the pan in the oven", .pan, .oven), ("tip the pan into the instant pot", .pan, .instantPot),
])
func aLineNamingBothPlacesSaysWhatGoesWhere(text: String, from: RecipePlace, to: RecipePlace) {
    #expect(RecipeTransferFinder.transfer(in: text) == RecipeTransfer(from: from, to: to))
}

@Test(arguments: [
    "add to pan", "mix well in bowl", "wash the bowl, add water to pan", "heat the pan on the stove", "don't add the bowl to the pan yet",
    "add pan fried onions to the pot", "keep the pan in a warm oven", "use a bowl and a pan", "pot or pan", "potatoes into pancakes",
])
func theseSayNothingAboutWhatGoesWhere(text: String) {
    #expect(RecipeTransferFinder.transfer(in: text) == nil)
}

@Test func aTransferFromABowlNobodyMentionedIsDropped() {
    let note = RecipeNote.parse("Pan:\n* oil\n* add bowl to pan")
    #expect(note.groups.allSatisfy { $0.goesInto == nil })
    #expect(note.lines.allSatisfy { $0.transfer == nil }, "No bowl in the note to draw an arrow from")
}

// MARK: - Links

@Test(arguments: [
    ("https://youtu.be/abc", "youtu.be", nil as String?, true), ("Video: https://www.youtube.com/watch?v=a&b=1", "youtube.com", "Video", true),
    ("* www.example.com/x", "example.com", nil, false), ("The one from Sam - http://example.org", "example.org", "The one from Sam", false),
])
func addressesAreLinks(line: String, host: String, title: String?, isVideo: Bool) {
    let link = RecipeNote.parse(line).lines[0].link
    #expect(link?.host == host)
    #expect(link?.title == title)
    #expect(link?.isVideo == isVideo)
}

@Test(arguments: ["https://", "http://localhost", "see https://example.com for more", "example.com"])
func theseAreNotLinks(line: String) {
    #expect(RecipeNote.parse(line).lines[0].link == nil)
}

// MARK: - Text from anywhere

@Test func aWindowsNoteReadsTheSame() {
    let typed = RecipeSamples.lemonPotatoes.ways[1]
    let windows = RecipeNote.parse(typed.replacingOccurrences(of: "\n", with: "\r\n"))
    #expect(windows == RecipeNote.parse(typed))
}

@Test func tabsAndOddSpacesCountAsIndent() {
    let note = RecipeNote.parse("* In pan:\n\t* oil\n\t\t* olive\n\u{A0}\u{A0}\u{A0}\u{A0}* salt\n* serve")
    #expect(note.groups.map(\.title) == ["In pan", nil])
    #expect(note.groups[0].lines.map(\.level) == [0, 1, 0])
}

@Test func emojiAndOtherScriptsComeThroughUntouched() {
    let text = "🍳 Pan:\n* 2 🥚 eggs 👩‍🍳\n* नमक 1 tsp\n* 炒める 3 mins"
    let note = RecipeNote.parse(text)
    #expect(note.groups.map(\.title) == ["🍳 Pan"])
    #expect(note.groups[0].place == .pan)
    #expect(note.lines.map(\.text) == ["2 🥚 eggs 👩‍🍳", "नमक 1 tsp", "炒める 3 mins"])
    #expect(amounts("नमक 1 tsp") == ["1 tsp"])
    #expect(times("炒める 3 mins") == ["3 mins 180-180"])
    #expect(characters(note.typedLines.joined()) == characters(text))
}

@Test func aFiveThousandLineNoteIsQuick() {
    let note = (0..<5_000).map { $0 % 50 == 0 ? "\nPan:" : "* add \($0) cups stock from bowl to pan for 3-4 mins" }.joined(separator: "\n")
    let clock = ContinuousClock()
    var parsed: RecipeNote?
    let taken = clock.measure { parsed = RecipeNote.parse(note) }
    #expect(parsed?.lines.count == 4_900)
    #expect(taken < .seconds(3), "Took \(taken), on a debug build")
}

// MARK: - Corrections

@Test func corrections() {
    var corrections = RecipeCorrections()
    #expect(corrections.encoded.isEmpty)
    corrections.setPlace(.place(.pot), forHeading: RecipeHeading.key("On  Stove"))
    corrections.setPlace(.none, forHeading: "in instant pot")
    corrections.setGoesInto(.heading("in instant pot"), forHeading: "on stove")
    let restored = RecipeCorrections.decode(corrections.encoded)
    #expect(restored == corrections)

    let note = parse(RecipeSamples.barleyBroth, corrections: restored)
    #expect(note.groups.map(\.place) == [nil, .pot, nil])
    #expect(note.groups[1].goesInto == 2)
    #expect(note.groups[1].joinsAt == 2)

    corrections.setPlace(.automatic, forHeading: "on stove")
    corrections.setPlace(.automatic, forHeading: "in instant pot")
    corrections.setGoesInto(.automatic, forHeading: "on stove")
    #expect(corrections.encoded.isEmpty, "Undone is the same as never made")
}

@Test func theFirstLinesCanBelongUnderAHeading() {
    var corrections = RecipeCorrections()
    corrections.firstLines = "in instant pot"
    let note = parse(RecipeSamples.barleyBroth, corrections: corrections)
    #expect(note.groups.map(\.title) == ["On stove", "In instant pot"])
    #expect(note.groups.map(\.id) == [0, 1])
    #expect(note.groups[1].lines.map(\.text) == ["1 cup barley", "3.5 cups stock", "9 mins pressure cook", "Salt", "White pepper", "Bay leaf", "Vinegar"])
    #expect(note.typedLines == parse(RecipeSamples.barleyBroth).typedLines)
}

@Test func aBowlCanBeToldItGoesNowhere() {
    var corrections = RecipeCorrections()
    corrections.setGoesInto(.nothing, forHeading: "bowl")
    let note = parse(RecipeSamples.lemonPotatoes, way: 1, corrections: corrections)
    #expect(note.groups.allSatisfy { $0.goesInto == nil })
    #expect(note.groups[2].place == nil, "Final isn't the pan unless something goes into it")
}

@Test(arguments: [
    "{", "[]", "null", "42", #"{"places": 3, "goesInto": null, "firstLines": ["x"]}"#, #"{"somethingNew": {"a": 1}}"#,
    #"{"places": {"pan": 7, "bowl": "cauldron"}}"#,
])
func correctionsNobodyCanReadAreIgnored(encoded: String) {
    let note = parse(RecipeSamples.lemonPotatoes, way: 1, corrections: RecipeCorrections.decode(encoded))
    #expect(note == parse(RecipeSamples.lemonPotatoes, way: 1))
}

@Test func aCorrectionKeepsWhatItCanRead() {
    let corrections = RecipeCorrections.decode(#"{"places": {"pan": 7, "bowl": "pot"}, "firstLines": 3, "extra": true}"#)
    #expect(corrections.place(forHeading: "bowl") == .place(.pot))
    #expect(corrections.place(forHeading: "pan") == .automatic)
    #expect(corrections.firstLines == nil)
}

@Test func correctionsWhoseHeadingIsGoneAreHarmless() {
    var corrections = RecipeCorrections()
    corrections.setPlace(.place(.oven), forHeading: "grill")
    corrections.setGoesInto(.heading("grill"), forHeading: "bowl")
    corrections.firstLines = "grill"
    #expect(parse(RecipeSamples.lemonPotatoes, way: 1, corrections: corrections) == parse(RecipeSamples.lemonPotatoes, way: 1))
}

// MARK: - Pasting

@Test func aPastedNamesLeavesTheNoteAndOnlyThatLineDoes() throws {
    let pasted = try #require(RecipePaste.name(in: "\nBarley Broth\n" + RecipeSamples.barleyBroth.ways[0]))
    #expect(pasted.name == "Barley Broth")
    #expect(pasted.note == "\n" + RecipeSamples.barleyBroth.ways[0])

    let windows = try #require(RecipePaste.name(in: "Toast\r\n* bread\r\n* butter"))
    #expect(windows.name == "Toast")
    #expect(windows.note == "* bread\r\n* butter")

    let only = try #require(RecipePaste.name(in: "Banana Bread"))
    #expect(only.name == "Banana Bread")
    #expect(only.note.isEmpty)

    let bold = try #require(RecipePaste.name(in: "**Tapenade**\nolives"))
    #expect(bold.name == "Tapenade")

    let address = try #require(RecipePaste.name(in: "Garlic Bread: https://youtu.be/abc\nbutter"))
    #expect(address.name == "Garlic Bread")
    #expect(address.note == "https://youtu.be/abc\nbutter")
}

@Test(arguments: ["* bread", "1.) bread", "https://youtu.be/abc", "Pan:\n* oil", "**Pan:**\n* oil", "", "\n\n"])
func theseFirstLinesAreNotNames(note: String) {
    #expect(RecipePaste.name(in: note) == nil)
}

@Test func numbersStartingAgainAreTwoWays() throws {
    let sample = RecipeSamples.blackBeanTacos
    let pasted = sample.ways.joined(separator: "\n\n")
    #expect(try #require(RecipePaste.ways(in: pasted)) == sample.ways)

    #expect(RecipePaste.ways(in: sample.ways[0]) == nil)
    #expect(RecipePaste.ways(in: sample.ways.joined(separator: "\n")) == nil, "No blank line between them")
    #expect(RecipePaste.ways(in: RecipeSamples.empanadas.ways[0]) == nil, "Two parts, with their headings")
    #expect(RecipePaste.ways(in: "* a\n* b\n\n* a\n* c") == nil)
    #expect(RecipePaste.ways(in: "") == nil)
}

// MARK: - The line at a glance

@Test func theListReadsTheLastWay() {
    func outline(_ sample: RecipeSamples.Sample) -> RecipeOutline {
        RecipeOutline(notes: sample.ways.map { RecipeNote.parse($0) })
    }
    let potatoes = outline(RecipeSamples.lemonPotatoes)
    #expect(potatoes.detail == "Pan, Bowl, Final")
    #expect(potatoes.icon == .place(.pan))
    #expect(potatoes.wayCount == 2)
    #expect(!potatoes.startsNightBefore)

    #expect(outline(RecipeSamples.barleyBroth).icon == .place(.instantPot))
    #expect(outline(RecipeSamples.stuffedPeppers).icon == .place(.pot))
    #expect(outline(RecipeSamples.tomatoGnocchi).icon == .place(.instantPot), "From the lines: nothing is headed")
    #expect(outline(RecipeSamples.tomatoGnocchi).detail.hasPrefix("Butter, Chopped shallots, Saute for 3 minutes"))
    #expect(outline(RecipeSamples.empanadas).icon == .place(.oven))
    #expect(outline(RecipeSamples.oliveTapenade).icon == .place(.chopper))
    #expect(outline(RecipeSamples.tahiniDressing).icon == .list)
    #expect(outline(RecipeSamples.fishTacos).detail == "For fish, For slaw, Assembly: For tacos, For plates")
    #expect(outline(RecipeSamples.blackBeanTacos).startsNightBefore)

    let noodles = outline(RecipeSamples.peanutNoodles)
    #expect(noodles.hasLink)
    #expect(noodles.detail == "Peanut & lime sauce, For the noodles")

    let video = outline(RecipeSamples.garlicBread)
    #expect(video.isUnwritten)
    #expect(video.icon == .video)
    #expect(video.detail == "Only a link, youtube.com")

    let title = outline(RecipeSamples.bananaBread)
    #expect(title.isUnwritten)
    #expect(title.icon == .title)
    #expect(title.detail == "Only the title")
    #expect(RecipeOutline(notes: []).isUnwritten)
}

@Test func linesInEveryWayAreSharedWordForWord() {
    let ways = RecipeSamples.blackBeanTacos.ways.map { RecipeNote.parse($0) }
    #expect(RecipeWaysCompared.sharedLines(ways) == [
        "soak black beans over night (2/3 cup)", "2 red onions peel and chop (small pieces)",
    ])
    #expect(RecipeWaysCompared.sharedLines([ways[0]]).isEmpty)
    #expect(RecipeWaysCompared.sharedLines([]).isEmpty)
    #expect(RecipeWaysCompared.label(wayCount: 2) == "both ways")
    #expect(RecipeWaysCompared.label(wayCount: 3) == "every way")
}

// MARK: - Layout

@Test func aBowlBranchesBesideThePanAndJoinsAtFinal() {
    let plan = RecipeStationPlan(parse(RecipeSamples.lemonPotatoes, way: 1))
    #expect(plan.style == .stations)
    #expect(plan.stations.map(\.lane) == [.main, .branch, .main])
    #expect(plan.stations.map(\.mainAbove) == [false, true, true])
    #expect(plan.stations.map(\.mainBelow) == [true, true, false])
    #expect(plan.stations.map(\.branchBelow) == [false, true, false])
    #expect(plan.stations.map(\.branchJoins) == [false, false, true])
    #expect(plan.stations.map(\.usesBranchLane) == [false, true, false])
    #expect(plan.stations.map(\.goesInto) == [nil, "Pan", nil])
    #expect(!plan.endsWithJoin)
    #expect(plan.wideRows.map { $0.map(\.id) } == [[0, 1], [2]])
}

@Test func aBowlWrittenFirstRunsDownPastThePan() {
    let plan = RecipeStationPlan(parse(RecipeSamples.lemonPotatoes))
    #expect(plan.stations.map(\.lane) == [.main, .branch, .main, .main])
    #expect(plan.stations.map(\.mainAbove) == [false, false, false, true], "Nothing is joined to the butter")
    #expect(plan.stations.map(\.usesBranchLane) == [false, true, true, false])
    #expect(plan.stations.map(\.branchJoins) == [false, false, false, true])
    #expect(plan.wideRows.map { $0.map(\.id) } == [[0], [2, 1], [3]], "The pan on the left, where its line runs down")
}

@Test func withNothingSaidThereAreNoLines() {
    for sample in [RecipeSamples.barleyBroth, RecipeSamples.stuffedPeppers] {
        let plan = RecipeStationPlan(parse(sample))
        #expect(plan.style == .stations)
        #expect(plan.stations.allSatisfy { !$0.mainAbove && !$0.mainBelow && !$0.usesBranchLane && !$0.branchJoins })
        #expect(plan.wideRows.allSatisfy { $0.count == 1 })
    }
}

@Test func aBowlWithNothingAfterItJoinsAtTheFoot() {
    var corrections = RecipeCorrections()
    corrections.setGoesInto(.heading("pan"), forHeading: "bowl")
    let plan = RecipeStationPlan(RecipeNote.parse("Pan:\n* oil\n\nBowl:\n* salt", corrections: corrections))
    #expect(plan.endsWithJoin)
    #expect(plan.stations.map(\.lane) == [.main, .branch])
    #expect(plan.stations.map(\.mainBelow) == [true, true])
    #expect(plan.stations[1].branchBelow)
}

@Test func aBowlGoingIntoThePanUnderItStandsAboveIt() {
    let plan = RecipeStationPlan(RecipeNote.parse("Bowl:\n* salt\n\nPan:\n* oil\n* add bowl to pan"))
    #expect(plan.stations.map(\.lane) == [.branch, .main])
    #expect(plan.stations[1].branchJoins)
    #expect(plan.wideRows.map(\.count) == [1, 1])
}

@Test func whatGoesIntoThePanGoesOnIntoTheOven() {
    let plan = RecipeStationPlan(RecipeNote.parse("Bowl:\n* salt\n\nPan:\n* oil\n* add bowl to pan\n\nOven:\n* put pan in oven"))
    #expect(plan.stations.map(\.lane) == [.branch, .main, .main])
    #expect(plan.stations.map(\.mainBelow) == [false, true, false])
}

@Test func partsWithIngredientsFoldAndOneOnItsOwnDoesNot() {
    #expect(RecipeStationPlan(parse(RecipeSamples.fishTacos)).style == .parts)
    #expect(RecipeStationPlan(parse(RecipeSamples.peanutNoodles)).style == .parts)
    #expect(RecipeStationPlan(parse(RecipeSamples.oliveTapenade)).style == .plain)
    #expect(RecipeStationPlan(parse(RecipeSamples.tahiniDressing)).style == .plain)
}
