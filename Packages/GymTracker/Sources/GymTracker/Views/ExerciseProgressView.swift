import Charts
import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import SwiftData
import SwiftUI

struct ExerciseProgressView: View {
    let exercise: Exercise

    /// Wide enough for a two-digit day, and wider with larger text: at a fixed
    /// 50 points "Dec 13" broke after the month.
    @ScaledMetric(relativeTo: .body) private var dateWidth: CGFloat = 62

    var body: some View {
        let history = ExerciseHistory(exercise)
        List {
            if let bestSet = history.bestSet {
                Section {
                    HStack {
                        Text("Best set")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(SetFormat.text(bestSet))
                            .fontWeight(.semibold)
                            .monospacedDigit()
                    }

                    if history.showsWeightChart {
                        Chart(history.days.reversed()) { day in
                            LineMark(
                                x: .value("Date", day.date),
                                y: .value("Weight", day.topWeight)
                            )
                            .foregroundStyle(GymTrackerModule.accent.color)
                            .symbol(Circle())
                        }
                        .frame(height: 140)
                        .padding(.vertical, 8)
                    }
                }
            }

            Section("History") {
                if history.days.isEmpty {
                    Text("No completed sets yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(history.days) { day in
                        HStack(alignment: .top) {
                            Text(day.date, format: .dateTime.month().day())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(width: dateWidth, alignment: .leading)
                            Text(history.text(for: day))
                                .font(.subheadline)
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
