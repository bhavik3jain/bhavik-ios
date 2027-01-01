import Foundation

/// One lunch or dinner being edited. Nothing reaches the store until Done,
/// someone added to the household on the way included.
struct MealSlotDraft: Equatable {
    struct Line: Identifiable, Equatable {
        let id: UUID
        /// The meal it's an edit of, nil for a new one.
        let mealID: String?
        /// For everyone no other line names, and not for people picked here.
        let isForTheRest: Bool
        var eaters: [MealEater] = []
        var state = MealState.planned
        var title = ""
        var notes = ""
        /// Add the meal to Ideas too.
        var addsIdea = false

        var trimmedTitle: String? { MealText.trimmed(title) }
        /// Nothing said about the meal at all.
        var isBlank: Bool { state == .planned && trimmedTitle == nil }

        /// What gets stored: a meal that isn't planned has no title.
        var savedTitle: String { state == .planned ? trimmedTitle ?? "" : "" }

        /// Not Eating at Home and Not Decided: a second tap goes back to a
        /// meal, with what was typed still there.
        mutating func toggle(_ state: MealState) {
            self.state = self.state == state ? .planned : state
        }

        /// Typing a meal plans it, whatever was picked before.
        mutating func type(_ text: String) {
            guard text != title else { return }
            title = text
            if trimmedTitle != nil { state = .planned }
        }
    }

    let ref: MealSlotRef
    /// The lines for people picked by name, then the ones for the rest.
    var lines: [Line]
    /// Added here and not saved yet.
    private(set) var newPeople: [MealEater] = []

    init(_ plan: MealSlotPlan) {
        ref = plan.ref
        lines = plan.meals.map { meal in
            Line(
                id: UUID(),
                mealID: meal.id,
                isForTheRest: meal.eaters.isEmpty,
                eaters: meal.eaters,
                // An undecided one is a row that's ticked, not a blank field.
                state: meal.state,
                title: meal.title,
                notes: meal.notes
            )
        }
        if !lines.contains(where: \.isForTheRest) {
            lines.append(Line(id: UUID(), mealID: nil, isForTheRest: true))
        }
    }

    var exceptions: [Line] { lines.filter { !$0.isForTheRest } }
    var rest: [Line] { lines.filter(\.isForTheRest) }

    mutating func addException() {
        lines.insert(Line(id: UUID(), mealID: nil, isForTheRest: false), at: exceptions.count)
    }

    mutating func remove(_ id: Line.ID) {
        lines.removeAll { $0.id == id }
        // There's always somewhere to write what everyone's having.
        if rest.isEmpty { lines.append(Line(id: UUID(), mealID: nil, isForTheRest: true)) }
    }

    /// Puts someone on a line or takes them off it. Nobody has two meals at
    /// once, so going on one takes them off the others.
    mutating func toggle(_ eater: MealEater, on id: Line.ID) {
        for index in lines.indices where !lines[index].isForTheRest {
            let isOn = lines[index].eaters.contains { $0.key == eater.key }
            lines[index].eaters.removeAll { $0.key == eater.key }
            if lines[index].id == id, !isOn { lines[index].eaters.append(eater) }
        }
    }

    /// Adds someone to the household, once this is saved, and puts them on the
    /// line. A name that's there already is that person.
    mutating func addPerson(_ name: String, to id: Line.ID, among people: [MealEater]) {
        guard let name = MealText.trimmed(name), let line = lines.first(where: { $0.id == id }) else { return }
        let existing = (people + newPeople).first { MealText.folded($0.name) == MealText.folded(name) }
        let eater = existing ?? MealEater(key: UUID().uuidString, name: name)
        if existing == nil { newPeople.append(eater) }
        if !line.eaters.contains(where: { $0.key == eater.key }) { toggle(eater, on: id) }
    }

    /// Why it can't be saved yet, nil when it can.
    var problem: String? { exceptions.lazy.compactMap(\.problem).first }
}

extension MealSlotDraft.Line {
    /// What's still missing from somebody's exception. A meal with no one
    /// picked would be saved as everyone's, and people with no meal would be
    /// left having what the others are. An untouched new line is just left out.
    var problem: String? {
        guard !isForTheRest else { return nil }
        if eaters.isEmpty { return isBlank && mealID == nil ? nil : "Pick who's having something different." }
        return isBlank ? "Say what \(MealText.list(eaters.map(\.name))) \(eaters.count == 1 ? "is" : "are") having." : nil
    }
}
