import Foundation
import SwiftData

/// A built-in exercise that may not have been saved yet.
struct LibraryExercise: Hashable, Sendable {
    let name: String
    let equipment: String

    func isNamed(_ other: String) -> Bool { name.localizedCaseInsensitiveCompare(other) == .orderedSame }
}

public enum ExerciseSeed {
    /// (name, muscle group, equipment)
    public static let library: [(String, MuscleGroup, String)] = [
        // Chest
        ("Barbell Bench Press", .chest, "Barbell"),
        ("Incline Barbell Bench Press", .chest, "Barbell"),
        ("Decline Barbell Bench Press", .chest, "Barbell"),
        ("Dumbbell Bench Press", .chest, "Dumbbell"),
        ("Incline Dumbbell Press", .chest, "Dumbbell"),
        ("Dumbbell Fly", .chest, "Dumbbell"),
        ("Cable Crossover", .chest, "Cable"),
        ("Chest Dip", .chest, "Bodyweight"),
        ("Push-Up", .chest, "Bodyweight"),
        ("Machine Chest Press", .chest, "Machine"),
        ("Pec Deck", .chest, "Machine"),

        // Back
        ("Deadlift", .back, "Barbell"),
        ("Barbell Row", .back, "Barbell"),
        ("Pull-Up", .back, "Bodyweight"),
        ("Chin-Up", .back, "Bodyweight"),
        ("Lat Pulldown", .back, "Cable"),
        ("Seated Cable Row", .back, "Cable"),
        ("One-Arm Dumbbell Row", .back, "Dumbbell"),
        ("T-Bar Row", .back, "Barbell"),
        ("Face Pull", .back, "Cable"),
        ("Straight-Arm Pulldown", .back, "Cable"),
        ("Rack Pull", .back, "Barbell"),

        // Shoulders
        ("Overhead Press", .shoulders, "Barbell"),
        ("Seated Dumbbell Shoulder Press", .shoulders, "Dumbbell"),
        ("Arnold Press", .shoulders, "Dumbbell"),
        ("Lateral Raise", .shoulders, "Dumbbell"),
        ("Front Raise", .shoulders, "Dumbbell"),
        ("Rear Delt Fly", .shoulders, "Dumbbell"),
        ("Cable Lateral Raise", .shoulders, "Cable"),
        ("Upright Row", .shoulders, "Barbell"),
        ("Shrug", .shoulders, "Dumbbell"),
        ("Machine Shoulder Press", .shoulders, "Machine"),

        // Biceps
        ("Barbell Curl", .biceps, "Barbell"),
        ("Dumbbell Curl", .biceps, "Dumbbell"),
        ("Hammer Curl", .biceps, "Dumbbell"),
        ("Preacher Curl", .biceps, "Barbell"),
        ("Cable Curl", .biceps, "Cable"),
        ("Concentration Curl", .biceps, "Dumbbell"),
        ("Incline Dumbbell Curl", .biceps, "Dumbbell"),

        // Triceps
        ("Close-Grip Bench Press", .triceps, "Barbell"),
        ("Triceps Pushdown", .triceps, "Cable"),
        ("Overhead Triceps Extension", .triceps, "Dumbbell"),
        ("Skull Crusher", .triceps, "Barbell"),
        ("Triceps Dip", .triceps, "Bodyweight"),
        ("Cable Overhead Extension", .triceps, "Cable"),
        ("Diamond Push-Up", .triceps, "Bodyweight"),

        // Legs
        ("Barbell Back Squat", .legs, "Barbell"),
        ("Barbell Front Squat", .legs, "Barbell"),
        ("Leg Press", .legs, "Machine"),
        ("Romanian Deadlift", .legs, "Barbell"),
        ("Bulgarian Split Squat", .legs, "Dumbbell"),
        ("Walking Lunge", .legs, "Dumbbell"),
        ("Leg Extension", .legs, "Machine"),
        ("Leg Curl", .legs, "Machine"),
        ("Standing Calf Raise", .legs, "Machine"),
        ("Seated Calf Raise", .legs, "Machine"),
        ("Goblet Squat", .legs, "Dumbbell"),
        ("Hack Squat", .legs, "Machine"),

        // Glutes
        ("Hip Thrust", .glutes, "Barbell"),
        ("Glute Bridge", .glutes, "Barbell"),
        ("Cable Kickback", .glutes, "Cable"),
        ("Sumo Deadlift", .glutes, "Barbell"),
        ("Glute Machine", .glutes, "Machine"),

        // Core
        ("Plank", .core, "Bodyweight"),
        ("Hanging Leg Raise", .core, "Bodyweight"),
        ("Cable Crunch", .core, "Cable"),
        ("Russian Twist", .core, "Bodyweight"),
        ("Ab Wheel Rollout", .core, "Bodyweight"),
        ("Sit-Up", .core, "Bodyweight"),
        ("Weighted Crunch", .core, "Dumbbell"),

        // Full Body
        ("Clean and Jerk", .fullBody, "Barbell"),
        ("Snatch", .fullBody, "Barbell"),
        ("Kettlebell Swing", .fullBody, "Kettlebell"),
        ("Burpee", .fullBody, "Bodyweight"),
        ("Farmer's Carry", .fullBody, "Dumbbell"),
        ("Thruster", .fullBody, "Barbell")
    ]

    /// Built-in cardio: name and equipment.
    ///
    /// Not part of `library`, which only ever goes into an empty store, so
    /// nobody already using the app would have got these. Nor topped up into
    /// a store that lacks them: every device would add its own copies and
    /// iCloud would keep them all. They're listed from here instead, and one
    /// is saved when it's first picked (`exercise(for:in:)`).
    static let cardio: [LibraryExercise] = [
        LibraryExercise(name: "Treadmill Run", equipment: "Treadmill"),
        LibraryExercise(name: "Treadmill Incline Walk", equipment: "Treadmill"),
        LibraryExercise(name: "Outdoor Run", equipment: "Outdoors"),
        LibraryExercise(name: "Outdoor Walk", equipment: "Outdoors"),
        LibraryExercise(name: "Hike", equipment: "Outdoors"),
        LibraryExercise(name: "Outdoor Cycling", equipment: "Bike"),
        LibraryExercise(name: "Stationary Bike", equipment: "Machine"),
        LibraryExercise(name: "Elliptical", equipment: "Machine"),
        LibraryExercise(name: "Rowing Machine", equipment: "Machine"),
        LibraryExercise(name: "Stair Climber", equipment: "Machine"),
        LibraryExercise(name: "Swimming", equipment: "Pool"),
        LibraryExercise(name: "Jump Rope", equipment: "Jump Rope")
    ]

    /// The saved exercise for a built-in cardio one, made the first time.
    @MainActor
    static func exercise(for entry: LibraryExercise, in context: ModelContext) -> Exercise {
        let saved = (try? context.fetch(FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        if let match = saved.first(where: { $0.isCardio && entry.isNamed($0.name) }) { return match }
        let exercise = Exercise(name: entry.name, muscleGroup: .cardio, equipment: entry.equipment)
        context.insert(exercise)
        // Its ID changes on its first save, and the lists it goes into go by it.
        try? context.save()
        return exercise
    }

    /// Inserts the seed exercises into the given context if no exercises exist yet.
    /// Safe to call on every launch — it's a no-op once seeding has happened.
    @MainActor
    public static func seedIfNeeded(context: ModelContext) {
        let descriptor = FetchDescriptor<Exercise>()
        let existingCount = (try? context.fetchCount(descriptor)) ?? 0
        guard existingCount == 0 else { return }

        for (name, muscleGroup, equipment) in library {
            let exercise = Exercise(name: name, muscleGroup: muscleGroup, equipment: equipment, isCustom: false)
            context.insert(exercise)
        }
    }
}
