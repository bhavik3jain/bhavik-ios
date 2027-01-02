import Charts
import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import SwiftData
import SwiftUI

struct ExerciseProgressView: View {
    let exercise: Exercise
    @Environment(\.moduleLayout) private var layout

    /// Wide enough for a two-digit day, and wider with larger text: at a fixed
    /// 50 points "Dec 13" broke after the month.
    @ScaledMetric(relativeTo: .body) private var dateWidth: CGFloat = 62

    var body: some View {
        let history = ExerciseHistory(exercise)
        ModuleList {
            if let bestSet = history.bestSet {
                if layout == .tabs {
                    Section {
                        NavyFact(title: SetFormat.text(bestSet), detail: "Best set")
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                if layout == .sidebar || history.charted != nil {
                    Section {
                        if layout == .sidebar {
                            HStack {
                                Text("Best set")
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(SetFormat.text(bestSet))
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                            }
                        }

                        if let measure = history.charted {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(chartTitle(measure))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Chart(history.days.reversed()) { day in
                                    LineMark(
                                        x: .value("Date", day.date),
                                        y: .value(chartTitle(measure), day.value(of: measure))
                                    )
                                    .foregroundStyle(layout == .tabs ? Look.blue : GymTrackerModule.accent.color)
                                    .symbol(Circle())
                                }
                                .frame(height: 140)
                            }
                            .padding(.vertical, 8)
                        }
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
        .phonePage()
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func chartTitle(_ measure: ExerciseHistory.Measure) -> String {
        switch measure {
        case .weight: "Weight (\(WeightUnit.current().symbol))"
        case .distance: "Distance (\(DistanceUnit.current().symbol))"
        case .time: "Time (min)"
        }
    }
}

/// The phone's navy card for one thing worth saying big.
struct NavyFact: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .lookFont(28, .semibold, tracking: -0.7, relativeTo: .title)
                .monospacedDigit()
                .foregroundStyle(Look.Tone.navy.ink)
            Text(detail)
                .lookFont(15, relativeTo: .subheadline)
                .foregroundStyle(Look.Tone.navy.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .navyCard()
        .accessibilityElement(children: .combine)
    }
}
