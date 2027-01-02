import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import SwiftData
import SwiftUI

struct ExercisesListView: View {
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var searchText = ""
    @State private var showingNewExercise = false

    var body: some View {
        NavigationStack {
            ModuleList {
                ForEach(ExerciseCatalog(exercises, matching: searchText).groups) { group in
                    Section(group.muscleGroup.displayName) {
                        ForEach(group.entries) { entry in
                            NavigationLink {
                                switch entry {
                                case .saved(let exercise): ExerciseProgressView(exercise: exercise)
                                case .library(let exercise): UnusedExerciseView(name: exercise.name)
                                }
                            } label: {
                                HStack {
                                    Text(entry.name)
                                    Spacer()
                                    Text(entry.equipment)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .phonePage()
            .searchable(text: $searchText, prompt: "Search exercises")
            .navigationTitle("Exercises")
            .moduleScreen()
            .toolbar {
                BarItem {
                    Button {
                        showingNewExercise = true
                    } label: {
                        Label("New Exercise", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingNewExercise) {
                NewExerciseView()
            }
        }
    }
}

/// A built-in exercise nobody has logged. Looking at it saves nothing.
private struct UnusedExerciseView: View {
    let name: String

    var body: some View {
        ModuleList {
            Section("History") {
                Text("No completed sets yet")
                    .foregroundStyle(.secondary)
            }
        }
        .phonePage()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
