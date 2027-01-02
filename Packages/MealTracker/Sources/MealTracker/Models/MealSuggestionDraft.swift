import Core
import Foundation

/// A meal to put in a slot.
struct MealAcceptance: Equatable, Sendable {
    let ref: MealSlotRef
    let title: String
    var prep: [PrepStep] = []
}

/// The suggested week as it's looked over. Nothing reaches the store until
/// Add to Week.
struct MealSuggestionDraft: Equatable, Sendable {
    struct Row: Identifiable, Equatable, Sendable {
        let slot: MealOpenSlot
        var candidate: MealCandidate?
        /// What the model wrote about it, when that held up.
        var words: String?
        var isKept: Bool
        /// Picked here by hand, so Suggest Again leaves it alone.
        var isChosen = false
        /// The steps of its meal that aren't wanted this time.
        var dropped: Set<PrepStep.ID> = []

        var id: String { slot.id }
        var ref: MealSlotRef { slot.ref }
        /// Why, in full. The fact is always there: left to restate it, the
        /// model wrote "It was eaten 3 of the last 4 Fridays, fostering
        /// seasonal appeal".
        var reason: String {
            [words, candidate?.reason].compactMap { $0 }.joined(separator: ". ")
        }
    }

    /// How many to offer under Something Else.
    static let choiceCount = 8

    private(set) var rows: [Row]

    init(_ slots: [MealOpenSlot] = []) {
        rows = slots.map {
            Row(slot: $0, candidate: $0.pick, isKept: $0.pick != nil && $0.awayNote == nil)
        }
    }

    /// With what the model chose, where it holds up: `picks` by slot.
    init(_ slots: [MealOpenSlot], picks: [MealSlotRef: MealCheckedPick]) {
        self.init(slots)
        guard !picks.isEmpty else { return }
        for index in rows.indices {
            guard let pick = picks[rows[index].ref] else { continue }
            rows[index].candidate = pick.candidate
            rows[index].words = pick.reason
        }
        // A slot the model left alone keeps the engine's pick unless the model
        // has used it elsewhere.
        for index in rows.indices where picks[rows[index].ref] == nil {
            guard let candidate = rows[index].candidate, isTaken(candidate, except: rows[index].ref) else { continue }
            let next = rows[index].slot.candidates.first { !isTaken($0, except: rows[index].ref) }
            rows[index].candidate = next
            if next == nil { rows[index].isKept = false }
        }
    }

    /// Carries over what was decided by hand: the meals picked and the slots
    /// turned down.
    mutating func keepDecisions(from old: MealSuggestionDraft) {
        for index in rows.indices {
            guard let before = old.rows.first(where: { $0.ref == rows[index].ref }) else { continue }
            if before.isChosen {
                rows[index].candidate = before.candidate
                rows[index].words = before.words
                rows[index].isChosen = true
            }
            rows[index].dropped = before.dropped
            if before.candidate != nil, rows[index].candidate != nil { rows[index].isKept = before.isKept }
        }
    }

    /// Drops the slots somebody has filled meanwhile.
    mutating func keep(only open: [MealSlotRef]) {
        let open = Set(open)
        if rows.contains(where: { !open.contains($0.ref) }) { rows.removeAll { !open.contains($0.ref) } }
    }

    var chosen: [MealSlotRef: MealCandidate] {
        Dictionary(rows.filter(\.isChosen).compactMap { row in row.candidate.map { (row.ref, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    var accepted: [MealAcceptance] {
        rows.filter(\.isKept).compactMap { row in row.candidate.map { MealAcceptance(ref: row.ref, title: $0.title, prep: $0.prep.filter { !row.dropped.contains($0.id) }) } }
    }

    mutating func setKept(_ isKept: Bool, _ ref: MealSlotRef) {
        guard let index = index(ref), rows[index].candidate != nil else { return }
        rows[index].isKept = isKept
    }

    /// Keeps one of the meal's prep steps or leaves it out.
    mutating func toggle(_ step: PrepStep.ID, _ ref: MealSlotRef) {
        guard let index = index(ref) else { return }
        rows[index].dropped.formSymmetricDifference([step])
    }

    /// The next best, and round to the first again after the last.
    mutating func swap(_ ref: MealSlotRef) {
        guard let index = index(ref) else { return }
        let all = rows[index].slot.candidates
        let start = all.firstIndex { $0.id == rows[index].candidate?.id }.map { $0 + 1 } ?? 0
        let next = (all[min(start, all.count)...] + all[..<min(start, all.count)]).first {
            $0.id != rows[index].candidate?.id && !isTaken($0, except: ref)
        }
        if let next { choose(next, for: ref) }
    }

    /// Something else for the slot, none of it in another one already.
    func choices(for ref: MealSlotRef) -> [MealCandidate] {
        guard let index = index(ref) else { return [] }
        return Array(rows[index].slot.candidates.filter {
            $0.id != rows[index].candidate?.id && !isTaken($0, except: ref)
        }.prefix(Self.choiceCount))
    }

    /// Picking a meal for a slot is wanting it.
    mutating func choose(_ candidate: MealCandidate, for ref: MealSlotRef) {
        guard let index = index(ref) else { return }
        rows[index].candidate = candidate
        rows[index].words = nil
        rows[index].isChosen = true
        rows[index].isKept = true
    }

    private func index(_ ref: MealSlotRef) -> Int? { rows.firstIndex { $0.ref == ref } }

    private func isTaken(_ candidate: MealCandidate, except ref: MealSlotRef) -> Bool {
        rows.contains { $0.ref != ref && $0.candidate?.dish.repeats(candidate.dish) == true }
    }
}
