import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import SwiftData
import SwiftUI

/// The form for an exercise that isn't in the library: from the Exercises
/// tab, and from the picker in a workout or routine, which adds what it made.
struct NewExerciseView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var name: String
    @State private var muscleGroup: MuscleGroup = .fullBody
    @State private var equipment = ""

    private let onCreate: (Exercise) -> Void

    init(name: String = "", onCreate: @escaping (Exercise) -> Void = { _ in }) {
        _name = State(initialValue: name)
        self.onCreate = onCreate
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        SheetStack {
            ModuleForm {
                Section {
                    TextField("Name", text: $name)
                    Picker("Type", selection: $muscleGroup) {
                        ForEach(MuscleGroup.allCases, id: \.self) { group in
                            Text(group.displayName).tag(group)
                        }
                    }
                    TextField("Equipment", text: $equipment)
                } footer: {
                    Text(muscleGroup == .cardio ? "Logged by distance and time." : "Logged by weight and reps.")
                }
            }
            .phonePage()
            .navigationTitle("New Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let exercise = Exercise(name: trimmedName, muscleGroup: muscleGroup, equipment: equipment, isCustom: true)
                        modelContext.insert(exercise)
                        // Its ID changes on its first save, and the workout or
                        // routine it's about to go into goes by it.
                        try? modelContext.save()
                        onCreate(exercise)
                        dismiss()
                    }
                    .disabled(trimmedName.isEmpty)
                }
            }
        }
    }
}
