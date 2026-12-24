import Foundation

/// One box of a set, its weight, reps, distance or time: what it shows, and what it puts in the model as
/// it's typed in.
///
/// A value type so its rules can be tested, since each is a figure that was
/// lost. Text only reached the model when focus left the box, so tapping
/// Finish straight from it dropped what had just been typed; `type` gives a
/// figure to store on every keystroke instead. That alone would have turned a
/// 135 deleted back to nothing into 1, its last keystroke that read as a
/// number, so a box also holds on to what it had when it was focused.
struct FigureField<Value: AdditiveArithmetic> {
    /// What the box shows. Empty means nobody has entered a figure, which is
    /// where the placeholder shows; a zero that was typed stays "0".
    private(set) var text = ""
    /// What the box had on focus, while it's being typed in.
    private var held: (text: String, value: Value)?

    private let parse: (String) -> Value?
    private let format: (Value) -> String

    init(parse: @escaping (String) -> Value?, format: @escaping (Value) -> String) {
        self.parse = parse
        self.format = format
    }

    var isEditing: Bool { held != nil }

    /// What leaving a just-cleared box would put back, for its placeholder to
    /// show meanwhile; nil when it isn't being edited or had nothing.
    var heldText: String? {
        guard let held, !held.text.isEmpty else { return nil }
        return held.text
    }

    /// Shows the model's figure, unless the box is being typed in.
    mutating func show(_ value: Value) {
        // Already showing it, perhaps as a "0" somebody typed, which is not
        // the same as an empty box: see `SetEntry.ticked`.
        guard held == nil, parse(text) != value else { return }
        text = value == .zero ? "" : format(value)
    }

    /// Focus arrived: clears the box, so typing replaces rather than appends.
    mutating func begin(_ value: Value) {
        guard held == nil else { return }
        held = (text, value)
        text = ""
    }

    /// The text changed under the person's fingers. Returns the figure to
    /// store: the one typed, or the one the box had on focus while what's in
    /// it isn't a figure.
    mutating func type(_ newText: String, replacing value: Value) -> Value {
        // AppKit hands a field's text over once more as it ends editing.
        guard held != nil || newText != text else { return value }
        let held = self.held ?? (text, value)
        self.held = held
        text = newText
        return parse(newText) ?? held.value
    }

    /// Focus left: tidies what was typed, or puts back what the box had.
    /// Nothing to store — `type` already said. `value` is the model's figure
    /// now: `show` ignores one that arrives while the box is being typed in,
    /// so without it the box would go back to the figure from before.
    mutating func end(_ value: Value) {
        guard let held else { return }
        self.held = nil
        text = parse(text).map(format) ?? held.text
        show(value)
    }

    /// Writes an empty box's zero out, as though it had been typed.
    mutating func writeOutZero() {
        if text.isEmpty { text = format(.zero) }
    }
}

extension FigureField<Double> {
    static func weight(locale: Locale = .current) -> Self {
        FigureField(
            parse: { SetFormat.parseWeight($0, locale: locale) },
            format: { SetFormat.editable($0, locale: locale) }
        )
    }
}

extension FigureField<Int> {
    static func reps(locale: Locale = .current) -> Self {
        FigureField(parse: { SetFormat.parseReps($0) }, format: { SetFormat.editable($0, locale: locale) })
    }

    /// Seconds, typed and shown as minutes.
    static func time(locale: Locale = .current) -> Self {
        FigureField(
            parse: { SetFormat.parseTime($0, locale: locale) },
            format: { SetFormat.editableTime($0, locale: locale) }
        )
    }
}

/// A set's boxes together: weight and reps, or distance and time for cardio.
/// The two an exercise doesn't have stay empty, over figures that stay zero.
struct SetEntry {
    var weight: FigureField<Double>
    var reps: FigureField<Int>
    var distance: FigureField<Double>
    var time: FigureField<Int>

    init(locale: Locale = .current) {
        weight = .weight(locale: locale)
        reps = .reps(locale: locale)
        distance = .weight(locale: locale)
        time = .time(locale: locale)
    }

    mutating func show(_ figures: SetFigures) {
        weight.show(figures.weight)
        reps.show(figures.reps)
        distance.show(figures.distance)
        time.show(figures.seconds)
    }

    mutating func end(_ figures: SetFigures) {
        weight.end(figures.weight)
        reps.end(figures.reps)
        distance.end(figures.distance)
        time.end(figures.seconds)
    }

    /// The figures to record on ticking a set that has `stored`: the grey
    /// placeholder for each empty box, so repeating last time is one tap, and
    /// otherwise what was typed — a "0" included, or a set done without last
    /// time's belt would be recorded with its weight.
    func ticked(stored: SetFigures, placeholder: SetFigures) -> SetFigures {
        SetFigures(
            weight: weight.text.isEmpty ? placeholder.weight : stored.weight,
            reps: reps.text.isEmpty ? placeholder.reps : stored.reps,
            distance: distance.text.isEmpty ? placeholder.distance : stored.distance,
            seconds: time.text.isEmpty ? placeholder.seconds : stored.seconds
        )
    }

    /// The set was unticked with its figures left in it. A missing one was its
    /// answer (dips done without last time's belt), and is written out as "0":
    /// as an empty box, ticking the set again, or tapping its tick twice by
    /// mistake, would record last time's weight for it.
    mutating func unticked(placeholder: SetFigures) {
        if placeholder.weight != 0 { weight.writeOutZero() }
        if placeholder.reps != 0 { reps.writeOutZero() }
        if placeholder.distance != 0 { distance.writeOutZero() }
        if placeholder.seconds != 0 { time.writeOutZero() }
    }
}

/// What ticking each set filled in from its placeholder, so that unticking it
/// takes that back.
///
/// Left in, they were figures like any typed ones, and Finish counts every set
/// that has some: tapping the wrong set's tick, and again to undo it, recorded
/// last time's weight as lifted.
struct FilledTicks<ID: Hashable> {
    private var filled: [ID: (before: SetFigures, after: SetFigures)] = [:]

    mutating func tick(_ id: ID, from before: SetFigures, to after: SetFigures) {
        filled[id] = before == after ? nil : (before, after)
    }

    /// The figures to leave in a set being unticked: those it had before its
    /// tick, unless they've been changed since, which makes them the person's
    /// own.
    mutating func untick(_ id: ID, stored: SetFigures) -> SetFigures {
        guard let filled = filled.removeValue(forKey: id), filled.after == stored else { return stored }
        return filled.before
    }
}
