/// What one set was, weight and reps, apart from the record it's saved in:
/// what last time's sets, the grey placeholders and the history are all
/// worked out on.
///
/// Zero is how a figure nobody entered is stored (`WorkoutSet` has no other
/// way to say it), so a weight of zero reads as "no weight" — a bodyweight
/// set — and zero for both as a set that wasn't logged.
struct SetFigures: Equatable, Sendable {
    var weight: Double = 0
    var reps: Int = 0

    static let blank = SetFigures()

    var isBlank: Bool { weight == 0 && reps == 0 }

    /// These figures, with each one that's missing taken from `other`.
    func filled(from other: SetFigures) -> SetFigures {
        SetFigures(weight: weight == 0 ? other.weight : weight, reps: reps == 0 ? other.reps : reps)
    }

    /// The heaviest set, and of those at that weight the one with most reps;
    /// nil when nothing was logged. By weight alone, 135 × 5 could stand as
    /// the best over 135 × 8, and a bodyweight exercise, where every weight
    /// is zero, named whichever set came first.
    static func best(of sets: [SetFigures]) -> SetFigures? {
        sets.filter { !$0.isBlank }.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
    }
}

extension WorkoutSet {
    var figures: SetFigures { SetFigures(weight: weight, reps: reps) }
}
