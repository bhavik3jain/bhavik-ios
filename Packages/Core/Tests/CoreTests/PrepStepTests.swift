import Foundation
import Testing
@testable import Core

private func calendar(_ zone: String = "America/New_York") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ calendar: Calendar = calendar()) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
}

private let us = Locale(identifier: "en_US")

@Test func stepsReadBackAsTheyWereWritten() {
    let steps = PrepStep.presets + [PrepStep(.other, "Take the \"butter\" out", .clock(daysBefore: 2, minute: 615))]
    let text = PrepStepCoding.encode(steps)
    #expect(PrepStepCoding.decode(text) == steps)
    #expect(PrepStepCoding.encode(PrepStepCoding.decode(text)) == text, "The same steps are the same text")
    #expect(PrepStepCoding.encode([]) == "")
}

@Test func whatCantBeReadIsNoSteps() {
    for text in ["", "{oops", "{}", "\"soak\"", "[1, null]", "[{\"k\":\"soak\"}]", "[{\"k\":\"soak\",\"d\":400,\"m\":0}]", "[{\"k\":\"soak\",\"d\":1,\"m\":5000}]", "[{\"k\":\"soak\",\"b\":-5}]"] {
        #expect(PrepStepCoding.decode(text).isEmpty, "\(text)")
    }
    let mixed = PrepStepCoding.decode("[7, {\"k\":\"smoke\",\"w\":\"the ribs\",\"b\":60,\"new\":true}]")
    #expect(mixed.map(\.title) == ["the ribs"], "A kind from a later version keeps its words")
    #expect(mixed.map(\.id) == PrepStepCoding.decode("[7, {\"k\":\"smoke\",\"w\":\"the ribs\",\"b\":60}]").map(\.id), "And the same name on every read")
}

@Test func aStepInWords() {
    #expect(PrepStep(.soak, " the beans ", PrepStep.nightBefore).title == "Soak the beans")
    #expect(PrepStep(.thaw, "", PrepStep.nightBefore).title == "Thaw")
    #expect(PrepStep(.other, "", PrepStep.nightBefore).isBlank)
    func text(_ timing: PrepStep.Timing) -> String { timing.text(calendar: calendar(), locale: us) }
    #expect(text(PrepStep.nightBefore) == "The night before at 8:00 PM")
    #expect(text(.clock(daysBefore: 1, minute: 600)) == "The day before at 10:00 AM")
    #expect(text(.clock(daysBefore: 0, minute: 480)) == "The same day at 8:00 AM")
    #expect(text(.clock(daysBefore: 3, minute: 480)) == "3 days before at 8:00 AM")
    #expect(text(.before(minutes: 180)) == "3 hours before")
    #expect(text(.before(minutes: 90)) == "1 hour 30 minutes before")
    #expect(ClockTime.text(1110, calendar: calendar(), locale: Locale(identifier: "de_DE")) == "18:30")
}

@Test func whenAStepIsDue() {
    let day = date(12, 22)
    func due(_ timing: PrepStep.Timing, _ minute: Int? = 1110) -> Date? { timing.date(mealDay: day, mealMinute: minute, calendar: calendar()) }
    #expect(due(PrepStep.nightBefore) == date(12, 21, 20))
    #expect(due(.clock(daysBefore: 0, minute: 480)) == date(12, 22, 8))
    #expect(due(.before(minutes: 180)) == date(12, 22, 15, 30))
    #expect(due(.before(minutes: 24 * 60)) == date(12, 21, 18, 30))
    #expect(due(.before(minutes: 60), nil) == nil, "No time to count back from")
    #expect(due(PrepStep.nightBefore, nil) == date(12, 21, 20))
}

/// 8 March 2026: two in the morning becomes three.
@Test func theNightTheClocksChange() {
    let sunday = date(3, 8)
    let soak = PrepStep.Timing.before(minutes: 12 * 60).date(mealDay: sunday, mealMinute: 480, calendar: calendar())
    #expect(soak == date(3, 7, 19), "Twelve hours' soaking")
    #expect(PrepStep.nightBefore.date(mealDay: sunday, mealMinute: 480, calendar: calendar()) == date(3, 7, 20))
    #expect(ClockTime.date(150, on: sunday, calendar: calendar()) == date(3, 8, 3), "There's no half past two")
    // And back again, on 1 November.
    #expect(PrepStep.Timing.before(minutes: 12 * 60).date(mealDay: date(11, 1), mealMinute: 480, calendar: calendar()) == date(10, 31, 21))
    // A day with no midnight.
    let beirut = calendar("Asia/Beirut")
    #expect(ClockTime.date(480, on: date(3, 29, 12, 0, beirut), calendar: beirut) == date(3, 29, 8, 0, beirut))
}

@Test func stepsAreAddedOnceAndAsCopies() {
    let soak = PrepStep(.soak, "beans", PrepStep.nightBefore)
    let all = [soak].adding([PrepStep(.soak, "Beans", PrepStep.nightBefore), PrepStep(.thaw, "", PrepStep.nightBefore)])
    #expect(all.map(\.title) == ["Soak beans", "Thaw"])
    #expect(all[0].id == soak.id)
    #expect(soak.copied().id != soak.id && soak.copied().isSame(as: soak))
    #expect([soak].isSame(as: [soak.copied()]) && ![soak].isSame(as: []))
    #expect([soak, PrepStep(.other, " ", PrepStep.nightBefore)].written == [soak])
}

@Test func aNotesOwnWordsAreOffered() {
    let steps = PrepStep.suggested(fromNightBefore: ["soak beans overnight", " ", "Night before", "Marinate"])
    #expect(steps.map(\.title) == ["Soak beans overnight", "Night before", "Marinate"])
    #expect(steps.map(\.kind) == [.soak, .other, .marinate])
    #expect(steps.allSatisfy { $0.timing == PrepStep.nightBefore })
}

@Test func aRecipesReminderCoversOnlyWhatItSays() {
    let cover = PrepCover(recipeKey: "k", recipeName: "Bean Tacos", year: 2026, month: 12, day: 22, words: "Soak beans overnight")
    #expect(cover.covers(PrepStep(.soak, "", PrepStep.nightBefore)))
    #expect(cover.covers(PrepStep(.other, "soak beans overnight", PrepStep.nightBefore)))
    #expect(!cover.covers(PrepStep(.thaw, "chicken", PrepStep.nightBefore)))
    #expect(!cover.covers(PrepStep(.soak, "", .before(minutes: 180))), "Another time")
    #expect(!cover.covers(PrepStep(.soak, "", .clock(daysBefore: 1, minute: 600))))
    #expect(cover.isAbout(names: ["bean tacos"]) && cover.isAbout(names: [], key: "k"))
    #expect(!cover.isAbout(names: ["Tacos"]) && !cover.isAbout(names: [], key: ""))
}

@MainActor
@Test func coverageIsKeptAndSaysWhenItChanges() throws {
    let name = "PrepCoverage-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let cover = PrepCover(recipeKey: "", recipeName: "Tacos", year: 2026, month: 12, day: 22, words: "soak")
    #expect(PrepCoverage.covers(defaults: defaults).isEmpty)
    PrepCoverage.set([cover], defaults: defaults)
    #expect(PrepCoverage.covers(defaults: defaults) == [cover])
    PrepCoverage.set([], defaults: defaults)
    #expect(PrepCoverage.covers(defaults: defaults).isEmpty)
}

@Test func aLinkFindsItsRecipe() {
    let recipes = [
        RecipeCatalogueItem(id: "1", name: "Dal", linkKey: "", prep: []),
        RecipeCatalogueItem(id: "2", name: "Bean Tacos", linkKey: "k", prep: []),
    ]
    #expect(recipes.linked(key: "k", name: "An old name")?.id == "2")
    #expect(recipes.linked(key: "gone", name: "Dal")?.id == "1", "Its name, when no recipe has the key")
    #expect(recipes.linked(key: "gone", name: "Gone") == nil)
    #expect(recipes.linked(key: "", name: "dal")?.id == "1")
    #expect(recipes.linked(key: "", name: "") == nil)
}
