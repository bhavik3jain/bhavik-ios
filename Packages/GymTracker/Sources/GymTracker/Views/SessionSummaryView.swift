import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import SwiftData
import SwiftUI

struct SessionSummaryView: View {
    let session: WorkoutSession

    @Environment(\.moduleLayout) private var layout
    @Environment(\.modelContext) private var modelContext
    @State private var isEditing = false

    var body: some View {
        ModuleList {
            if layout == .tabs {
                Section {
                    NavyFact(title: session.startedAt.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()), detail: WorkoutStats.summaryLine(for: session))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    HStack {
                        Text(session.startedAt, format: .dateTime.month().day().year())
                        Spacer()
                        if let finishedAt = session.finishedAt {
                            Text(finishedAt.timeIntervalSince(session.startedAt).formattedDuration)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline)
                }
            }

            ForEach(session.exerciseGroups) { group in
                Section(group.exercise.name) {
                    ForEach(Array(group.sets.enumerated()), id: \.element.persistentModelID) { index, set in
                        HStack {
                            Text("\(index + 1)")
                                .foregroundStyle(.secondary)
                                .frame(width: 20, alignment: .leading)
                            Text(SetFormat.text(set.figures))
                                .monospacedDigit()
                                .foregroundStyle(set.figures.isBlank ? .secondary : .primary)
                            Spacer()
                            if set.isCompleted {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.moduleAccent)
                                    .accessibilityLabel("Done")
                            }
                        }
                    }
                }
            }
        }
        .phonePage()
        .navigationTitle(session.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            BarItem {
                Button("Edit") { isEditing = true }
                    .help("Change this workout's sets")
            }
        }
        // On dismissal rather than in Done: a sheet on the phone can also be
        // swiped away, and what was typed counts either way.
        .sheet(isPresented: $isEditing, onDismiss: countTypedSets) {
            EditWorkoutView(session: session)
        }
    }

    private func countTypedSets() {
        session.tickTypedSets()
        try? modelContext.save()
    }
}

/// A finished workout's sets in the same table they were logged in, so a
/// weight forgotten on the day can be added. Nothing here to cancel: changes
/// are saved as they're made, and a Cancel like the running workout's would
/// delete it.
private struct EditWorkoutView: View {
    let session: WorkoutSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetStack {
            WorkoutSetTable(session: session)
                .navigationTitle(session.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .fontWeight(.semibold)
                            .moduleTint()
                    }
                }
        }
    }
}

private extension TimeInterval {
    var formattedDuration: String {
        let totalMinutes = Int(self) / 60
        return "\(totalMinutes) min"
    }
}
