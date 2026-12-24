#if DEBUG
import Foundation
import SwiftData

/// Adds a routine, three finished workouts and two runs so the module has a history on a
/// fresh simulator: last time's figures to repeat, an exercise without
/// weights, and sets left blank. Debug builds only, and only when launched
/// with `-GymSeed`.
public enum GymDebugSeed {
    public static var isRequested: Bool {
        UserDefaults.standard.bool(forKey: "GymSeed")
    }

    /// Oldest first: how many days ago, then each exercise's sets. The middle
    /// one was cut short, its last two sets never done.
    private static let workouts: [(daysAgo: Int, sets: [String: [SetFigures]])] = [
        (12, [
            "Barbell Bench Press": [
                SetFigures(weight: 125, reps: 8), SetFigures(weight: 130, reps: 8), SetFigures(weight: 135, reps: 6)
            ],
            "Overhead Press": [
                SetFigures(weight: 75, reps: 8), SetFigures(weight: 80, reps: 8), SetFigures(weight: 80, reps: 7)
            ],
            "Triceps Dip": [SetFigures(reps: 10), SetFigures(reps: 9), SetFigures(reps: 8)]
        ]),
        (7, [
            "Barbell Bench Press": [
                SetFigures(weight: 130, reps: 8), SetFigures(weight: 135, reps: 8), SetFigures(weight: 140, reps: 5)
            ],
            "Overhead Press": [
                SetFigures(weight: 80, reps: 8), SetFigures(weight: 82.5, reps: 7), SetFigures(weight: 85, reps: 5)
            ],
            "Triceps Dip": [SetFigures(reps: 11), .blank, .blank]
        ]),
        (2, [
            "Barbell Bench Press": [
                SetFigures(weight: 135, reps: 8), SetFigures(weight: 140, reps: 7), SetFigures(weight: 145, reps: 5)
            ],
            "Overhead Press": [
                SetFigures(weight: 80, reps: 8), SetFigures(weight: 85, reps: 6), SetFigures(weight: 87.5, reps: 5)
            ],
            "Triceps Dip": [SetFigures(reps: 12), SetFigures(reps: 10), SetFigures(reps: 9)]
        ])
    ]

    private static let runs: [(daysAgo: Int, sets: [SetFigures])] = [
        (9, [SetFigures(distance: 2.5, seconds: 24 * 60)]),
        (5, [SetFigures(distance: 3.1, seconds: 27 * 60 + 30), SetFigures(distance: 0.5, seconds: 8 * 60)])
    ]

    private static let exerciseNames = ["Barbell Bench Press", "Overhead Press", "Triceps Dip"]

    /// Run after `ExerciseSeed`, whose library its exercises come from.
    @MainActor
    public static func run(context: ModelContext, asOf now: Date = .now) {
        guard (try? context.fetchCount(FetchDescriptor<WorkoutSession>())) == 0 else { return }
        let library = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        let exercises = exerciseNames.compactMap { name in library.first { $0.name == name } }

        let routine = Routine(name: "Push Day")
        context.insert(routine)
        for (index, exercise) in exercises.enumerated() {
            let entry = RoutineExercise(order: index, exercise: exercise)
            entry.routine = routine
            context.insert(entry)
        }

        for (daysAgo, figures) in workouts {
            let day = Calendar.current.date(byAdding: .day, value: -daysAgo, to: now) ?? now
            let session = WorkoutSession(name: routine.name, startedAt: day, routine: routine)
            session.finishedAt = day.addingTimeInterval(52 * 60)
            context.insert(session)
            var order = 0
            for exercise in exercises {
                for set in figures[exercise.name] ?? [] {
                    let record = WorkoutSet(weight: set.weight, reps: set.reps, order: order, isCompleted: !set.isBlank)
                    record.exercise = exercise
                    record.session = session
                    context.insert(record)
                    order += 1
                }
            }
        }

        let treadmill = ExerciseSeed.exercise(for: ExerciseSeed.cardio[0], in: context)
        for run in runs {
            let day = Calendar.current.date(byAdding: .day, value: -run.daysAgo, to: now) ?? now
            let session = WorkoutSession(name: "Cardio", startedAt: day)
            session.finishedAt = day.addingTimeInterval(38 * 60)
            context.insert(session)
            for (order, figures) in run.sets.enumerated() {
                let record = WorkoutSet(weight: 0, reps: 0, order: order, isCompleted: true)
                record.figures = figures
                record.exercise = treadmill
                record.session = session
                context.insert(record)
            }
        }
        try? context.save()
    }
}
#endif
