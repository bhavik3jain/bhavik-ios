import Combine
import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import SwiftData
import SwiftUI

struct ActiveWorkoutView: View {
    let session: WorkoutSession
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var elapsed: TimeInterval = 0

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        SheetStack {
            WorkoutSetTable(session: session)
                .navigationTitle(session.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) {
                            modelContext.delete(session)
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .principal) {
                        Text(elapsed.formattedDuration)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Finish") {
                            session.finish()
                            try? modelContext.save()
                            dismiss()
                        }
                        .fontWeight(.semibold)
                        .tint(GymTrackerModule.accent.color)
                    }
                }
                .onReceive(timer) { _ in
                    elapsed = Date.now.timeIntervalSince(session.startedAt)
                }
        }
    }
}

private extension TimeInterval {
    var formattedDuration: String {
        let totalSeconds = Int(self)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}
