/// What one row of the set table says about the workout before: the "Last
/// time" column, and the grey figures in its empty fields.
struct LastTime: Equatable, Sendable {
    /// That set last time, matched by position; nil where there was none or it
    /// was left blank.
    let figures: SetFigures?
    /// What ticking the set records for a field nobody has typed in.
    let placeholder: SetFigures

    /// One per set of an exercise in this workout, in order, given the sets of
    /// the last workout that had it (`sets(of:before:)`).
    ///
    /// A set past last time's count, or one left blank then, takes its
    /// placeholder from the set above it here: what that set has, and for what
    /// it hasn't its own placeholder, which at the end of the list is last
    /// time's last set. These are only ever suggestions. Adding a set used to
    /// copy the one above into the record itself, so a set nobody did was
    /// saved with a weight.
    static func rows(
        for sets: [(figures: SetFigures, isTicked: Bool)],
        lastTime: [SetFigures]
    ) -> [LastTime] {
        var above = lastTime.last { !$0.isBlank } ?? .blank
        return sets.enumerated().map { index, set in
            let matched = index < lastTime.count && !lastTime[index].isBlank ? lastTime[index] : nil
            let placeholder = matched ?? above
            // Ticked, its zero weight is an answer (no weight) rather than a
            // field still to fill in.
            let isAnswered = set.isTicked && !set.figures.isBlank
            above = isAnswered ? set.figures : set.figures.filled(from: placeholder)
            return LastTime(figures: matched, placeholder: placeholder)
        }
    }

    /// An exercise's sets in the most recent finished workout before `session`
    /// that logged it, in order, blank ones included to keep their places.
    /// Empty when there's none. A workout where every one of its sets was left
    /// blank isn't one that logged it, or skipping an exercise once would lose
    /// the figures from the time before.
    @MainActor
    static func sets(of exercise: Exercise, before session: WorkoutSession) -> [SetFigures] {
        let sets = exercise.sets ?? []
        var latest: WorkoutSession?
        for set in sets {
            // Which workout first, so that a view calling this doesn't come to
            // depend on the figures being typed into this one.
            guard let other = set.session, other.persistentModelID != session.persistentModelID,
                  other.finishedAt != nil, other.startedAt < session.startedAt,
                  latest.map({ other.startedAt > $0.startedAt }) ?? true,
                  !set.figures.isBlank
            else { continue }
            latest = other
        }
        guard let latest else { return [] }
        return sets
            .filter { $0.session?.persistentModelID == latest.persistentModelID }
            .sorted { $0.order < $1.order }
            .map(\.figures)
    }
}
