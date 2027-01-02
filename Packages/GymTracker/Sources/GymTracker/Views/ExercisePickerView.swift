import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import SwiftData
import SwiftUI

struct ExercisePickerView: View {
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var searchText = ""
    @State private var showingNewExercise = false
    @State private var created: Exercise?

    let onPick: (Exercise) -> Void

    private var search: String { searchText.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        SheetStack {
            ModuleList {
                Button {
                    showingNewExercise = true
                } label: {
                    Label(search.isEmpty ? "Create Your Own" : "Create “\(search)”", systemImage: "plus")
                }

                ForEach(ExerciseCatalog(exercises, matching: searchText).groups) { group in
                    Section(group.muscleGroup.displayName) {
                        ForEach(group.entries) { entry in
                            Button {
                                switch entry {
                                case .saved(let exercise): onPick(exercise)
                                case .library(let exercise): onPick(ExerciseSeed.exercise(for: exercise, in: modelContext))
                                }
                                dismiss()
                            } label: {
                                HStack {
                                    Text(entry.name)
                                        .foregroundStyle(.primary)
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
            .navigationTitle("Add Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            // Picked once the form has gone, so this sheet isn't asked to
            // close from under the one on top of it.
            .sheet(isPresented: $showingNewExercise, onDismiss: pickCreated) {
                NewExerciseView(name: search) { created = $0 }
            }
        }
    }

    private func pickCreated() {
        guard let created else { return }
        onPick(created)
        dismiss()
    }
}
