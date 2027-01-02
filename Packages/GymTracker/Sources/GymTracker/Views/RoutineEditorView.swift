import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import SwiftData
import SwiftUI

struct RoutineEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var name = ""
    @State private var selectedExercises: [Exercise] = []
    @State private var showingExercisePicker = false

    var body: some View {
        SheetStack {
            ModuleForm {
                Section {
                    TextField("Routine Name", text: $name)
                }

                Section("Exercises") {
                    ForEach(selectedExercises) { exercise in
                        Text(exercise.name)
                    }
                    .onDelete { offsets in
                        selectedExercises.remove(atOffsets: offsets)
                    }
                    .onMove { source, destination in
                        selectedExercises.move(fromOffsets: source, toOffset: destination)
                    }

                    Button {
                        showingExercisePicker = true
                    } label: {
                        Label("Add Exercise", systemImage: "plus")
                    }
                }
            }
            .phonePage()
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    EditButton()
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveRoutine()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || selectedExercises.isEmpty)
                }
            }
            .navigationTitle("New Routine")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingExercisePicker) {
                ExercisePickerView { exercise in
                    if !selectedExercises.contains(exercise) {
                        selectedExercises.append(exercise)
                    }
                }
            }
        }
    }

    private func saveRoutine() {
        let routine = Routine(name: name)
        modelContext.insert(routine)
        for (index, exercise) in selectedExercises.enumerated() {
            let routineExercise = RoutineExercise(
                order: index,
                // One run, not three sets of running.
                targetSetCount: exercise.isCardio ? 1 : 3,
                exercise: exercise
            )
            routineExercise.routine = routine
            modelContext.insert(routineExercise)
        }
    }
}
