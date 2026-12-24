import Foundation

/// An exercise's ticked sets from finished workouts, by day, for its own
/// screen.
struct ExerciseHistory {
    enum Measure: Equatable {
        case weight
        case distance
        /// In minutes.
        case time
    }

    struct Day: Identifiable, Equatable {
        let date: Date
        let sets: [SetFigures]

        var id: Date { date }
        var topWeight: Double { sets.map(\.weight).max() ?? 0 }

        /// What the chart plots: a day's heaviest set, but all of its cardio
        /// together, since a run logged in two parts is still one run.
        func value(of measure: Measure) -> Double {
            switch measure {
            case .weight: topWeight
            case .distance: sets.reduce(0) { $0 + $1.distance }
            case .time: Double(sets.reduce(0) { $0 + $1.seconds }) / 60
            }
        }
    }

    /// Newest first.
    let days: [Day]

    @MainActor
    init(_ exercise: Exercise, calendar: Calendar = .current) {
        let logged = (exercise.sets ?? []).compactMap { set -> (date: Date, order: Int, figures: SetFigures)? in
            guard set.isCompleted, let session = set.session, session.finishedAt != nil else { return nil }
            return (session.startedAt, set.order, set.figures)
        }
        days = Dictionary(grouping: logged) { calendar.startOfDay(for: $0.date) }
            .map { day, sets in
                // By place in the workout as well as by date: the store returns
                // a workout's sets in no set order, and a day's came out
                // shuffled.
                Day(date: day, sets: sets.sorted { ($0.date, $0.order) < ($1.date, $1.order) }.map(\.figures))
            }
            .sorted { $0.date > $1.date }
    }

    /// A day's sets on one line, "135 lb × 8, 140 lb × 6", wrapping between
    /// sets and never inside one.
    func text(for day: Day, unit: WeightUnit? = nil, locale: Locale = .current) -> String {
        day.sets
            .map { SetFormat.text($0, unit: unit, locale: locale).replacingOccurrences(of: " ", with: "\u{00A0}") }
            .joined(separator: ", ")
    }

    private var sets: [SetFigures] { days.flatMap(\.sets) }

    var bestSet: SetFigures? { SetFigures.best(of: sets) }

    /// Never for a bodyweight exercise, whose weights are all zero: a flat
    /// line along the bottom of an empty chart.
    var showsWeightChart: Bool { charted == .weight }

    /// What there is to draw a line of, or nil for no chart.
    var charted: Measure? {
        guard sets.count > 1 else { return nil }
        if sets.contains(where: { $0.distance > 0 }) { return .distance }
        if sets.contains(where: { $0.seconds > 0 }) { return .time }
        return sets.contains { $0.weight > 0 } ? .weight : nil
    }
}
