import Core
import Foundation
import Observation

/// Suggest Meals while it's open: the engine's week at once, and the model's
/// choices over it when they arrive. Nothing here is saved anywhere.
@MainActor
@Observable
final class MealSuggestionSession {
    private(set) var draft = MealSuggestionDraft()
    /// Nil until it has been worked out.
    private(set) var engine: MealSuggestionEngine?
    /// The model is choosing. What's shown may still change, so it can't be
    /// added yet.
    private(set) var isChoosing = false
    private(set) var usedModel = false

    /// How often each dish has been proposed, for Suggest Again.
    @ObservationIgnored private var seen: [MealCandidate.ID: Int] = [:]
    @ObservationIgnored private var work: [Task<Void, Never>] = []
    /// What's still open, once that has changed since it was asked.
    @ObservationIgnored private var open: [MealSlotRef]?
    /// Which request an answer is for.
    @ObservationIgnored private var request = 0
    /// After this the engine's week stands.
    private let patience: Duration

    init(patience: Duration = .seconds(30)) {
        self.patience = patience
    }

    var hasStarted: Bool { engine != nil }

    /// - Parameters:
    ///   - advisor: nil when it can't or mayn't be asked.
    ///   - people: who a reason may not name.
    func suggest(from engine: MealSuggestionEngine, people: [String] = [], wish: String = "", advisor: (any MealAdvising)?) {
        cancel()
        let old = draft
        self.engine = engine
        open = nil
        let chosen = old.chosen
        let slots = engine.suggest(seen: seen, chosen: chosen)
        show(MealSuggestionDraft(slots), over: old)

        /// What to ask about a week: not the slots picked by hand, nor the
        /// nights usually out, nor the breakfasts. Those are a household's own
        /// few, with little to choose, and with them the model had half as
        /// many slots again to answer for in the same room.
        func asks(_ slot: MealOpenSlot) -> Bool { slot.awayNote == nil && slot.ref.slot != .breakfast }
        func brief(_ slots: [MealOpenSlot]) -> MealSuggestionBrief {
            let taken = Array(chosen.values.map(\.dish)) + slots.filter { !asks($0) }.compactMap { $0.pick?.dish }
            return MealSuggestionBrief(slots: slots.filter { asks($0) && chosen[$0.ref] == nil }, wish: wish, people: people, taken: taken)
        }
        guard let advisor, !brief(slots).isEmpty else { return note() }

        isChoosing = true
        let current = request
        let seen = seen
        // Two tasks and not a group, which would wait for a model that
        // doesn't stop when it's told to.
        work = [
            Task { [weak self] in
                let wanted = await engine.wanted(wish, by: advisor)
                let slots = wanted.isEmpty ? slots : engine.suggest(seen: seen, chosen: chosen, wanted: wanted)
                let brief = brief(slots)
                let picks = (try? await advisor.choose(from: brief)) ?? []
                self?.finish(current, slots: slots, picks: brief.check(picks), heardWish: !wanted.isEmpty, over: old)
            },
            Task { [weak self, patience] in
                guard (try? await Task.sleep(for: patience)) != nil else { return }
                self?.finish(current, slots: slots, picks: [:], over: old)
            },
        ]
    }

    private func finish(_ answered: Int, slots: [MealOpenSlot], picks: [MealSlotRef: MealCheckedPick], heardWish: Bool = false, over old: MealSuggestionDraft) {
        guard answered == request, isChoosing else { return }
        cancel()
        usedModel = !picks.isEmpty || heardWish
        if usedModel { show(MealSuggestionDraft(slots, picks: picks), over: old) }
        note()
    }

    func cancel() {
        request += 1
        work.forEach { $0.cancel() }
        work = []
        isChoosing = false
        usedModel = false
    }

    /// Somebody else may have filled some of the slots since.
    func keep(only open: [MealSlotRef]) {
        self.open = open
        draft.keep(only: open)
    }

    func setKept(_ isKept: Bool, _ ref: MealSlotRef) { draft.setKept(isKept, ref) }
    func swap(_ ref: MealSlotRef) { draft.swap(ref) }
    func toggle(_ step: PrepStep.ID, _ ref: MealSlotRef) { draft.toggle(step, ref) }
    func choose(_ candidate: MealCandidate, for ref: MealSlotRef) { draft.choose(candidate, for: ref) }

    private func show(_ new: MealSuggestionDraft, over old: MealSuggestionDraft) {
        var new = new
        new.keepDecisions(from: old)
        if let open { new.keep(only: open) }
        draft = new
    }

    private func note() {
        for candidate in draft.rows.compactMap(\.candidate) { seen[candidate.id, default: 0] += 1 }
    }
}

extension MealSuggestionEngine {
    /// The dishes the model says suit a wish; none when nothing was asked for
    /// or it can't say.
    func wanted(_ wish: String, by advisor: any MealAdvising) async -> Set<MealCandidate.ID> {
        guard MealText.trimmed(wish) != nil else { return [] }
        let choices = choices
        let numbers = (try? await advisor.meals(suiting: wish, from: MealSuggestionBrief.list(choices))) ?? []
        return Set(numbers.filter { choices.indices.contains($0 - 1) }.map { choices[$0 - 1].id })
    }
}
