import Foundation
import SwiftData

/// What the Exercises tab and the exercise picker list: the saved exercises
/// and the built-in cardio nobody has picked yet, by group.
struct ExerciseCatalog {
    enum Entry: Identifiable {
        case saved(Exercise)
        case library(LibraryExercise)

        var id: AnyHashable {
            switch self {
            case .saved(let exercise): AnyHashable(exercise.persistentModelID)
            case .library(let entry): AnyHashable(entry)
            }
        }

        var name: String {
            switch self {
            case .saved(let exercise): exercise.name
            case .library(let entry): entry.name
            }
        }

        var equipment: String {
            switch self {
            case .saved(let exercise): exercise.equipment
            case .library(let entry): entry.equipment
            }
        }
    }

    struct Group: Identifiable {
        let muscleGroup: MuscleGroup
        let entries: [Entry]

        var id: MuscleGroup { muscleGroup }
    }

    let groups: [Group]

    /// `search` narrows by name; empty lists everything.
    @MainActor
    init(_ exercises: [Exercise], matching search: String = "") {
        let cardio = exercises.filter(\.isCardio)
        let unsaved = ExerciseSeed.cardio.filter { entry in !cardio.contains { entry.isNamed($0.name) } }
        let search = search.trimmingCharacters(in: .whitespaces)

        var entries = Dictionary(grouping: exercises.map(Entry.saved)) { entry -> MuscleGroup in
            guard case .saved(let exercise) = entry else { return .cardio }
            return exercise.muscleGroup
        }
        entries[.cardio, default: []] += unsaved.map(Entry.library)

        groups = entries
            .mapValues { group in
                group
                    .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
                    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }
            .filter { !$0.value.isEmpty }
            .map { Group(muscleGroup: $0.key, entries: $0.value) }
            .sorted { $0.muscleGroup.displayName < $1.muscleGroup.displayName }
    }
}
