import Foundation
import Observation
import SwiftData
import Synchronization
import Testing
@testable import GymTracker

@MainActor
private func makeContext() throws -> ModelContext {
    let schema = Schema(GymTrackerModule.models)
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: schema, configurations: [configuration])
    return ModelContext(container)
}

private let now = Date(timeIntervalSince1970: 1_790_000_000)
private let us = Locale(identifier: "en_US")

private func daysAgo(_ days: Int) -> Date { now.addingTimeInterval(-Double(days) * 86_400) }

@MainActor
private func makeExercise(_ name: String, in context: ModelContext) -> Exercise {
    let exercise = Exercise(name: name, muscleGroup: .chest, equipment: "Barbell")
    context.insert(exercise)
    return exercise
}

/// A finished workout unless `finished` is false, its sets ticked unless blank.
@MainActor
@discardableResult
private func log(
    _ exercise: Exercise,
    _ pairs: [(Double, Int)],
    daysAgo days: Int,
    finished: Bool = true,
    ticked: Bool = true,
    in context: ModelContext
) -> WorkoutSession {
    let session = WorkoutSession(name: "Push", startedAt: daysAgo(days))
    if finished { session.finishedAt = daysAgo(days).addingTimeInterval(3_000) }
    context.insert(session)
    // Backwards, so nothing passes by leaning on the order they were added in.
    for (order, pair) in pairs.enumerated().reversed() {
        let set = WorkoutSet(weight: pair.0, reps: pair.1, order: order, isCompleted: ticked && pair != (0, 0))
        context.insert(set)
        set.exercise = exercise
        set.session = session
    }
    return session
}

private func figures(_ pairs: (Double, Int)...) -> [SetFigures] {
    pairs.map { SetFigures(weight: $0.0, reps: $0.1) }
}

// MARK: - Last time

@MainActor
@Test func lastTimeIsTheMostRecentFinishedWorkoutBeforeThisOne() throws {
    let context = try makeContext()
    let bench = makeExercise("Bench", in: context)
    let squat = makeExercise("Squat", in: context)
    log(bench, [(125, 8), (130, 8)], daysAgo: 12, in: context)
    let middle = log(bench, [(130, 8), (135, 6), (0, 0)], daysAgo: 7, in: context)
    log(squat, [(225, 5)], daysAgo: 3, in: context)
    log(bench, [(300, 1)], daysAgo: 1, finished: false, in: context)
    let today = log(bench, [(0, 0)], daysAgo: 0, finished: false, in: context)
    try context.save()

    #expect(LastTime.sets(of: bench, before: today) == figures((130, 8), (135, 6), (0, 0)), "In order, blanks keeping their places")
    #expect(LastTime.sets(of: bench, before: middle) == figures((125, 8), (130, 8)), "An old workout's last time is before it, not before now")
    #expect(LastTime.sets(of: makeExercise("New", in: context), before: today).isEmpty)
}

@MainActor
@Test func aWorkoutThatSkippedTheExerciseIsNotLastTime() throws {
    let context = try makeContext()
    let bench = makeExercise("Bench", in: context)
    log(bench, [(125, 8)], daysAgo: 12, in: context)
    log(bench, [(0, 0), (0, 0)], daysAgo: 7, in: context)
    let today = log(bench, [(0, 0)], daysAgo: 0, finished: false, in: context)
    try context.save()

    #expect(LastTime.sets(of: bench, before: today) == figures((125, 8)))
}

@MainActor
@Test func twoWorkoutsOnOneDayAreTwoTimes() throws {
    let context = try makeContext()
    let bench = makeExercise("Bench", in: context)
    let morning = log(bench, [(125, 8), (130, 6)], daysAgo: 2, in: context)
    let evening = log(bench, [(95, 12)], daysAgo: 2, in: context)
    evening.startedAt = morning.startedAt.addingTimeInterval(6 * 3_600)
    let next = log(bench, [(0, 0)], daysAgo: 0, finished: false, in: context)
    try context.save()

    #expect(LastTime.sets(of: bench, before: next) == figures((95, 12)))
    #expect(LastTime.sets(of: bench, before: evening) == figures((125, 8), (130, 6)))
    #expect(LastTime.sets(of: bench, before: morning).isEmpty)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    #expect(ExerciseHistory(bench, calendar: calendar).days.map(\.sets) == [figures((125, 8), (130, 6), (95, 12))])
}

/// A section looks last time's sets up in its body, through every workout the
/// exercise was ever in. Reading one of this workout's own figures there would
/// do it again on every keystroke.
@MainActor
@Test func typingASetDoesntLookLastTimeUpAgain() throws {
    let context = try makeContext()
    let bench = makeExercise("Bench", in: context)
    log(bench, [(135, 8)], daysAgo: 3, in: context)
    let today = log(bench, [(0, 0), (0, 0)], daysAgo: 0, finished: false, in: context)
    try context.save()

    let lookups = Atomic(0)
    withObservationTracking {
        _ = LastTime.sets(of: bench, before: today)
    } onChange: {
        lookups.add(1, ordering: .relaxed)
    }
    let set = try #require(today.exerciseGroups.first?.sets.first)
    set.weight = 140
    set.reps = 6
    set.isCompleted = true
    #expect(lookups.load(ordering: .relaxed) == 0)
    today.addSet(of: bench, in: context)
    #expect(lookups.load(ordering: .relaxed) == 1, "Or nothing here is being watched at all")
}

// MARK: - Starting, adding, deleting

@MainActor
@Test func startingARoutineRecordsNothingFromLastTime() throws {
    let context = try makeContext()
    let bench = makeExercise("Bench", in: context)
    let squat = makeExercise("Squat", in: context)
    let routine = Routine(name: "Full Body")
    context.insert(routine)
    for (order, exercise) in [bench, squat].enumerated() {
        let entry = RoutineExercise(order: order, exercise: exercise)
        entry.routine = routine
        context.insert(entry)
    }
    log(bench, [(135, 8), (135, 8), (135, 7)], daysAgo: 3, in: context)

    let session = WorkoutSession.start(from: routine, in: context)

    let groups = session.exerciseGroups
    #expect(groups.map(\.exercise.name) == ["Bench", "Squat"])
    #expect(groups.map(\.sets.count) == [3, 3])
    #expect(session.sets?.allSatisfy { $0.figures.isBlank && !$0.isCompleted } == true)
    session.finish(asOf: now)
    #expect(session.finishedAt == now)
    #expect(session.sets?.count == 6)
    #expect(WorkoutStats.completedSetCount(for: session) == 0, "Opened and finished without lifting anything")
}

@MainActor
@Test func anAddedSetIsBlankAndGoesLastInItsExercise() throws {
    let context = try makeContext()
    let bench = makeExercise("Bench", in: context)
    let squat = makeExercise("Squat", in: context)
    let session = WorkoutSession.startEmpty(in: context)
    session.addSet(of: bench, in: context)
    session.sets?.first?.weight = 135
    session.addSet(of: squat, in: context)
    session.addSet(of: bench, in: context)

    let groups = session.exerciseGroups
    #expect(groups.map(\.exercise.name) == ["Bench", "Squat"])
    #expect(groups[0].sets.map(\.figures) == figures((135, 0), (0, 0)), "The set above's weight used to be copied into the record")
}

/// The set table's rows and the sheet around them go by this id.
@MainActor
@Test func aSetKeepsItsIDFromTheMomentItsShown() throws {
    let context = try makeContext()
    let bench = makeExercise("Bench", in: context)
    let session = WorkoutSession.startEmpty(in: context)
    let sessionID = session.persistentModelID
    session.addSet(of: bench, in: context)
    let set = try #require(session.sets?.first)
    let id = set.persistentModelID
    set.weight = 135
    try context.save()
    #expect(set.persistentModelID == id)
    #expect(session.persistentModelID == sessionID)

    let unsaved = WorkoutSet(weight: 0, reps: 0, order: 1)
    context.insert(unsaved)
    let temporary = unsaved.persistentModelID
    try context.save()
    #expect(unsaved.persistentModelID != temporary, "Why adding one saves at once")
}

@MainActor
@Test func aDeletedSetIsGoneFromTheWorkoutAndTheExercise() throws {
    let context = try makeContext()
    let bench = makeExercise("Bench", in: context)
    let session = log(bench, [(135, 8), (140, 6), (145, 4)], daysAgo: 0, finished: false, in: context)
    try context.save()

    session.deleteSet(session.exerciseGroups[0].sets[1], in: context)

    #expect(session.exerciseGroups[0].sets.map(\.figures) == figures((135, 8), (145, 4)))
    #expect(bench.sets?.count == 2)
    #expect(try context.fetchCount(FetchDescriptor<WorkoutSet>()) == 2)

    session.addSet(of: bench, in: context)
    #expect(session.exerciseGroups[0].sets.last?.figures.isBlank == true, "Added after the rest, not into the gap")
}

// MARK: - Finishing

@MainActor
@Test func finishCountsWhatWasTypedAndLeavesBlankSets() throws {
    let context = try makeContext()
    let bench = makeExercise("Bench", in: context)
    let session = log(bench, [(135, 8), (140, 0), (0, 12), (0, 0)], daysAgo: 0, finished: false, ticked: false, in: context)

    session.finish(asOf: now)

    let sets = session.exerciseGroups[0].sets
    #expect(sets.map(\.isCompleted) == [true, true, true, false])
    #expect(sets.map(\.figures) == figures((135, 8), (140, 0), (0, 12), (0, 0)), "Last time's figures are never filled in by finishing")
    #expect(ExerciseHistory(bench).days.first?.sets.count == 3)
}

// MARK: - Exercise history

@MainActor
@Test func historyIsByDayInTheOrderTheSetsWereDone() throws {
    let context = try makeContext()
    let bench = makeExercise("Bench", in: context)
    log(bench, [(125, 8), (135, 5), (130, 8)], daysAgo: 7, in: context)
    log(bench, [(135, 8), (0, 0)], daysAgo: 2, in: context)
    log(bench, [(225, 8)], daysAgo: 0, finished: false, in: context)
    try context.save()

    let history = ExerciseHistory(bench)
    #expect(history.days.map(\.sets) == [figures((135, 8)), figures((125, 8), (135, 5), (130, 8))])
    #expect(history.days.map(\.topWeight) == [135, 135])
    #expect(history.bestSet == SetFigures(weight: 135, reps: 8), "A tie on weight goes to the most reps")
    #expect(history.showsWeightChart)
    let text = history.text(for: history.days[1], unit: .pounds, locale: us)
    #expect(text.replacingOccurrences(of: "\u{00A0}", with: " ") == "125 lb × 8, 135 lb × 5, 130 lb × 8")
}

@MainActor
@Test func aBodyweightExerciseHasABestSetAndNoWeightChart() throws {
    let context = try makeContext()
    let dip = makeExercise("Dip", in: context)
    log(dip, [(0, 9), (0, 12)], daysAgo: 7, in: context)
    log(dip, [(0, 10)], daysAgo: 2, in: context)
    try context.save()

    let history = ExerciseHistory(dip)
    #expect(history.bestSet == SetFigures(reps: 12))
    #expect(!history.showsWeightChart)
}

// MARK: - The debug seeder

@MainActor
@Test func theSeederFillsAnEmptyStoreOnceOnly() throws {
    let context = try makeContext()
    ExerciseSeed.seedIfNeeded(context: context)
    GymDebugSeed.run(context: context, asOf: now)

    let sessions = try context.fetch(FetchDescriptor<WorkoutSession>(sortBy: [SortDescriptor(\.startedAt)]))
    #expect(sessions.map(\.name) == ["Push Day", "Cardio", "Push Day", "Cardio", "Push Day"])
    #expect(sessions.allSatisfy { $0.finishedAt != nil && $0.startedAt > daysAgo(14) })
    #expect(sessions.map { $0.exerciseGroups.map(\.sets.count) } == [[3, 3, 3], [1], [3, 3, 3], [2], [3, 3, 3]])
    #expect(sessions.map { session in (session.sets ?? []).count { $0.figures.isBlank } } == [0, 0, 2, 0, 0])
    let routine = try #require(try context.fetch(FetchDescriptor<Routine>()).first)
    #expect(routine.orderedExercises.count == 3)

    GymDebugSeed.run(context: context, asOf: now)
    #expect(try context.fetchCount(FetchDescriptor<WorkoutSession>()) == 5)
    #expect(try context.fetchCount(FetchDescriptor<Routine>()) == 1)
}
