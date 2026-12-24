/// What one set was, weight and reps or, for cardio, distance and time, apart from the record it's saved in:
/// what last time's sets, the grey placeholders and the history are all
/// worked out on.
///
/// Zero is how a figure nobody entered is stored (`WorkoutSet` has no other
/// way to say it), so a weight of zero reads as "no weight" — a bodyweight
/// set — and zero for all of them as a set that wasn't logged.
struct SetFigures: Equatable, Sendable {
    var weight: Double = 0
    var reps: Int = 0
    var distance: Double = 0
    var seconds: Int = 0

    static let blank = SetFigures()

    var isBlank: Bool { self == .blank }

    var isCardio: Bool { distance != 0 || seconds != 0 }

    /// These figures, with each one that's missing taken from `other`.
    func filled(from other: SetFigures) -> SetFigures {
        SetFigures(
            weight: weight == 0 ? other.weight : weight,
            reps: reps == 0 ? other.reps : reps,
            distance: distance == 0 ? other.distance : distance,
            seconds: seconds == 0 ? other.seconds : seconds
        )
    }

    /// The heaviest set, and of those at that weight the one with most reps;
    /// nil when nothing was logged. By weight alone, 135 × 5 could stand as
    /// the best over 135 × 8, and a bodyweight exercise, where every weight
    /// is zero, named whichever set came first.
    ///
    /// Of cardio, the farthest, and of those the fastest; with no distances,
    /// the longest.
    static func best(of sets: [SetFigures]) -> SetFigures? {
        let logged = sets.filter { !$0.isBlank }
        let cardio = logged.filter(\.isCardio)
        guard cardio.isEmpty else { return cardio.max { $0.isShortOf($1) } }
        return logged.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
    }

    private func isShortOf(_ other: SetFigures) -> Bool {
        guard distance == other.distance else { return distance < other.distance }
        // Over the same distance less time is better, unless it's zero, which
        // is a time nobody entered.
        guard distance != 0, seconds != 0, other.seconds != 0 else { return seconds < other.seconds }
        return seconds > other.seconds
    }
}

extension WorkoutSet {
    var figures: SetFigures {
        get { SetFigures(weight: weight, reps: reps, distance: distance, seconds: seconds) }
        set {
            weight = newValue.weight
            reps = newValue.reps
            distance = newValue.distance
            seconds = newValue.seconds
        }
    }
}
