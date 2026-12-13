import Foundation
import SwiftData

/// An exercise in a workout with its sets there, in order.
struct ExerciseGroup: Identifiable {
    let exercise: Exercise
    var sets: [WorkoutSet]

    var id: PersistentIdentifier { exercise.persistentModelID }
}

/// Building and changing a workout's sets, for one under way and for a
/// finished one being corrected.
///
/// Each change that adds a record saves at once. A new record's
/// `persistentModelID` changes when it's first saved, and the set table's rows
/// and the sheet they're in both go by it: left to SwiftData's own autosave a
/// moment later, they'd be replaced under the person typing in them.
@MainActor
extension WorkoutSession {
    /// The workout's exercises in the order they were added, each with its
    /// sets in order.
    var exerciseGroups: [ExerciseGroup] {
        var groups: [ExerciseGroup] = []
        var positions: [PersistentIdentifier: Int] = [:]
        for set in (sets ?? []).sorted(by: { $0.order < $1.order }) {
            guard let exercise = set.exercise else { continue }
            if let position = positions[exercise.persistentModelID] {
                groups[position].sets.append(set)
            } else {
                positions[exercise.persistentModelID] = groups.count
                groups.append(ExerciseGroup(exercise: exercise, sets: [set]))
            }
        }
        return groups
    }

    static func startEmpty(in context: ModelContext) -> WorkoutSession {
        let session = WorkoutSession(name: "Workout")
        context.insert(session)
        try? context.save()
        return session
    }

    /// A new workout with the routine's sets, all of them blank: last time's
    /// figures are only shown, never stored, until a set is typed in or ticked.
    static func start(from routine: Routine, in context: ModelContext) -> WorkoutSession {
        let session = WorkoutSession(name: routine.name, routine: routine)
        context.insert(session)
        for entry in routine.orderedExercises {
            guard let exercise = entry.exercise else { continue }
            for _ in 0..<entry.targetSetCount {
                session.appendSet(of: exercise, in: context)
            }
        }
        try? context.save()
        return session
    }

    /// Adds a blank set of `exercise`, which adds the exercise too if it isn't
    /// in the workout yet.
    func addSet(of exercise: Exercise, in context: ModelContext) {
        appendSet(of: exercise, in: context)
        try? context.save()
    }

    private func appendSet(of exercise: Exercise, in context: ModelContext) {
        let last = (sets ?? []).map(\.order).max()
        let set = WorkoutSet(weight: 0, reps: 0, order: last.map { $0 + 1 } ?? 0)
        context.insert(set)
        set.exercise = exercise
        set.session = self
    }

    /// Deletes one set. Taken out of the workout and the exercise first: a
    /// deleted record stays in its parents' lists until the next save, and the
    /// table would draw a row for it meanwhile.
    func deleteSet(_ set: WorkoutSet, in context: ModelContext) {
        set.session = nil
        set.exercise = nil
        context.delete(set)
        try? context.save()
    }

    /// Ticks every set that has a weight or reps. Only ticked sets count in
    /// Progress, an exercise's history and its best set, and nothing said so:
    /// figures typed and not ticked were saved and never seen again. Blank
    /// ones stay as they are, to fill in later.
    func tickTypedSets() {
        for set in sets ?? [] where !set.isCompleted && !set.figures.isBlank {
            set.isCompleted = true
        }
    }

    func finish(asOf now: Date = .now) {
        tickTypedSets()
        finishedAt = now
    }
}
