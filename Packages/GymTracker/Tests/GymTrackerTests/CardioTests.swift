import Foundation
import SwiftData
import Testing
@testable import GymTracker

private let us = Locale(identifier: "en_US")
private let german = Locale(identifier: "de_DE")
private let british = Locale(identifier: "en_GB")

@MainActor
private func makeContext() throws -> ModelContext {
    let schema = Schema(GymTrackerModule.models)
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: schema, configurations: [configuration])
    return ModelContext(container)
}

private func cardio(_ distance: Double, _ seconds: Int) -> SetFigures {
    SetFigures(distance: distance, seconds: seconds)
}

// MARK: - Written and read

@Test func cardioIsWrittenWithWhateverItHas() {
    #expect(SetFormat.text(cardio(3.1, 1530), locale: us) == "3.1 mi in 25:30")
    #expect(SetFormat.text(cardio(6.2, 3930), locale: us) == "6.2 mi in 1:05:30")
    #expect(SetFormat.text(cardio(3.1, 0), locale: us) == "3.1 mi")
    #expect(SetFormat.text(cardio(0, 1500), locale: us) == "25 min")
    #expect(SetFormat.text(cardio(0, 1505), locale: us) == "25:05 min")
    #expect(SetFormat.text(cardio(5.5, 1500), locale: german) == "5,5 km in 25:00")
    #expect(SetFormat.lastTime(cardio(3.1, 1530), locale: us) == "3.1 · 25:30")
}

@Test func britishRunsAreInMilesThoughTheirWeightsAreInKilograms() {
    #expect(DistanceUnit.current(british) == .miles)
    #expect(DistanceUnit.current(us) == .miles)
    #expect(DistanceUnit.current(german) == .kilometers)
}

@Test func aTimeIsMinutesUnlessItHasAColon() {
    #expect(SetFormat.parseTime("25", locale: us) == 1500)
    #expect(SetFormat.parseTime("25.5", locale: us) == 1530)
    #expect(SetFormat.parseTime("25,5", locale: german) == 1530)
    #expect(SetFormat.parseTime("25:30", locale: us) == 1530)
    #expect(SetFormat.parseTime("65:30", locale: us) == 3930)
    #expect(SetFormat.parseTime("1:05:30", locale: us) == 3930)
    #expect(SetFormat.parseTime("25:", locale: us) == 1500, "Half typed")
}

@Test func whatIsntATimeIsNotRead() {
    for text in ["", ":", ":30", "25:60", "1:2:3:4", "25::30", "abc", "-5"] {
        #expect(SetFormat.parseTime(text, locale: us) == nil, "\(text)")
    }
}

@Test func anAbsurdTimeDoesntOverflow() {
    // Read on every keystroke, where a trap would close the workout.
    #expect(SetFormat.parseTime("99999999999999999", locale: us) == nil)
    #expect(SetFormat.parseTime("99999999999999999:00", locale: us) == nil)
}

@Test func aTimeReadsBackAsItsShown() {
    for locale in [us, german, Locale(identifier: "ar_EG")] {
        for seconds in [60, 1500, 1505, 1530, 3600, 3930] {
            let shown = SetFormat.editableTime(seconds, locale: locale)
            #expect(SetFormat.parseTime(shown, locale: locale) == seconds, "\(shown)")
        }
    }
}

// MARK: - The set table

@Test func tickingRepeatsLastTimesRunButKeepsWhatWasTyped() {
    let last = cardio(3.1, 1530)
    var entry = SetEntry(locale: us)
    entry.show(.blank)
    #expect(entry.ticked(stored: .blank, placeholder: last) == last)

    entry.time.begin(0)
    let seconds = entry.time.type("24:10", replacing: 0)
    #expect(entry.ticked(stored: cardio(0, seconds), placeholder: last) == cardio(3.1, 1450))
}

@Test func theBestRunIsTheFarthestThenTheFastest() {
    #expect(SetFigures.best(of: [cardio(3, 1500), cardio(3, 1440), cardio(2, 600)]) == cardio(3, 1440))
    #expect(SetFigures.best(of: [cardio(3, 0), cardio(3, 1440)]) == cardio(3, 1440), "No time isn't the fastest time")
    #expect(SetFigures.best(of: [cardio(0, 600), cardio(0, 1800)]) == cardio(0, 1800))
}

@MainActor
@Test func finishingCountsATypedRun() throws {
    let context = try makeContext()
    let run = ExerciseSeed.exercise(for: ExerciseSeed.cardio[0], in: context)
    let session = WorkoutSession.startEmpty(in: context)
    session.addSet(of: run, in: context)
    session.addSet(of: run, in: context)
    session.exerciseGroups[0].sets[0].seconds = 1500
    session.finish()
    #expect(session.exerciseGroups[0].sets.map(\.isCompleted) == [true, false])
}

@MainActor
@Test func aDaysRunsAreChartedTogether() throws {
    let context = try makeContext()
    let run = ExerciseSeed.exercise(for: ExerciseSeed.cardio[0], in: context)
    let session = WorkoutSession.startEmpty(in: context)
    for figures in [cardio(2, 1200), cardio(1.5, 900)] {
        session.addSet(of: run, in: context)
        session.exerciseGroups[0].sets.last?.figures = figures
    }
    session.finish()

    let history = ExerciseHistory(run)
    #expect(history.charted == .distance)
    #expect(history.days.map { $0.value(of: .distance) } == [3.5])
    #expect(history.days.map { $0.value(of: .time) } == [35])
}

// MARK: - The library

@MainActor
@Test func builtInCardioIsListedWithoutBeingSaved() throws {
    let context = try makeContext()
    ExerciseSeed.seedIfNeeded(context: context)
    try context.save()
    let saved = try context.fetch(FetchDescriptor<Exercise>())

    let group = try #require(ExerciseCatalog(saved).groups.first { $0.muscleGroup == .cardio })
    #expect(group.entries.count == ExerciseSeed.cardio.count)
    #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == ExerciseSeed.library.count)
}

@MainActor
@Test func pickingBuiltInCardioTwiceSavesItOnceAndListsItOnce() throws {
    let context = try makeContext()
    let entry = ExerciseSeed.cardio[0]
    let first = ExerciseSeed.exercise(for: entry, in: context)
    let second = ExerciseSeed.exercise(for: entry, in: context)
    #expect(first.persistentModelID == second.persistentModelID)
    #expect(first.isCardio)
    #expect(!first.isCustom)

    let entries = ExerciseCatalog([first]).groups.flatMap(\.entries)
    #expect(entries.count { $0.name == entry.name } == 1)
    #expect(entries.count == ExerciseSeed.cardio.count)
}

@MainActor
@Test func searchNarrowsSavedAndBuiltInAlike() throws {
    let context = try makeContext()
    let custom = Exercise(name: "Hill Run", muscleGroup: .cardio, equipment: "", isCustom: true)
    let bench = Exercise(name: "Bench", muscleGroup: .chest, equipment: "Barbell")
    [custom, bench].forEach(context.insert)

    let groups = ExerciseCatalog([custom, bench], matching: " run ").groups
    #expect(groups.map(\.muscleGroup) == [.cardio])
    #expect(groups[0].entries.map(\.name) == ["Hill Run", "Outdoor Run", "Treadmill Run"])
}
