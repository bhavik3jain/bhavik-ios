import Foundation

/// The model's choice for one slot, by number. Nothing in it is trusted;
/// `MealSuggestionBrief.check` decides.
public struct MealPick: Equatable, Sendable {
    /// 1-based, `MealSuggestionBrief.Slot.number`.
    public var slot: Int
    /// `MealSuggestionBrief.Option.number`.
    public var meal: Int
    public var why: String

    public init(slot: Int, meal: Int, why: String) {
        self.slot = slot
        self.meal = meal
        self.why = why
    }
}

/// A choice that held up. `reason` is nil when the model's words didn't, and
/// the engine's are shown.
struct MealCheckedPick: Equatable, Sendable {
    let candidate: MealCandidate
    let reason: String?
}

/// All the model is told: the open slots, and for each a few numbered meals
/// with the engine's facts about them.
///
/// A dish is listed once in the whole brief, whichever slot it's under, and
/// every meal has a number of its own, so picking any one from each slot can't
/// repeat a meal. No names of people and nothing about who eats what.
public struct MealSuggestionBrief: Equatable, Sendable {
    struct Option: Equatable, Sendable {
        let number: Int
        let candidate: MealCandidate
    }

    struct Slot: Equatable, Sendable {
        let number: Int
        let ref: MealSlotRef
        /// The engine's own pick first.
        let options: [Option]
    }

    let slots: [Slot]
    let wish: String
    /// What a reason may not bring up: the people, and every other meal.
    private let people: [String]
    private let dishes: [MealDish]

    /// - Parameters:
    ///   - slots: only those to ask about.
    ///   - taken: dishes that are spoken for.
    init(slots: [MealOpenSlot], wish: String = "", people: [String] = [], taken: [MealDish] = [], optionCount: Int = 5) {
        let asked = slots.filter { $0.pick != nil }
        var used = taken + asked.compactMap { $0.pick?.dish }
        var options = asked.map { [$0.pick].compactMap { $0 } }
        // A round each, so the first slot doesn't get all the best of them.
        for _ in 1..<max(2, optionCount) {
            for (index, slot) in asked.enumerated() {
                guard let next = slot.candidates.first(where: { candidate in !used.contains { $0.repeats(candidate.dish) } }) else { continue }
                used.append(next.dish)
                options[index].append(next)
            }
        }
        var number = 0
        self.slots = asked.indices.map { index in
            Slot(number: index + 1, ref: asked[index].ref, options: options[index].map {
                number += 1
                return Option(number: number, candidate: $0)
            })
        }
        self.wish = Self.clip(wish)
        self.people = people
        dishes = slots.flatMap(\.candidates).map(\.dish) + taken
    }

    /// Nothing to ask: no slot, or nothing to choose between and nothing asked for.
    var isEmpty: Bool { slots.isEmpty }

    /// A pasted paragraph shouldn't crowd out the meals.
    static func clip(_ wish: String) -> String {
        let flat = wish.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return flat.count > 120 ? String(flat.prefix(119)) + "…" : flat
    }

    /// What's asked before the week is worked out: which of all the meals suit
    /// a wish. Asked slot by slot for "lighter and quick", the model took the
    /// first meal of every slot, lasagne included.
    static func list(_ meals: [(id: MealCandidate.ID, title: String, category: String)]) -> [String] {
        meals.prefix(80).map { $0.category.isEmpty ? $0.title : "\($0.title) [\($0.category)]" }
    }

    // MARK: - What the model reads

    /// Room for the answer: a fortnight of slots, none over 30 words.
    static let reservedOutputTokens = 1_200
    static let estimatedOverheadTokens = 500

    /// What's left for the brief in a model with `contextSize` tokens. A size
    /// too small to be real counts as 4,096: Trips saw a simulator answer 0.
    static func promptBudget(contextSize: Int, overhead: Int = estimatedOverheadTokens) -> Int {
        max(64, (contextSize >= 2_048 ? contextSize : 4_096) - reservedOutputTokens - overhead)
    }

    /// Two and a half bytes a token, as Trips measured.
    static func estimatedTokens(_ text: String) -> Int { (text.utf8.count * 2 + 4) / 5 }

    /// Cut down until it fits: first to fewer meals a slot, then to fewer
    /// slots, whose meals stay the engine's.
    func prompt(maxTokens: Int) -> String {
        for count in stride(from: max(2, slots.map(\.options.count).max() ?? 2), through: 2, by: -1) {
            let text = render(options: count, slots: slots.count)
            if Self.estimatedTokens(text) <= maxTokens { return text }
        }
        var count = slots.count
        while count > 1, Self.estimatedTokens(render(options: 2, slots: count)) > maxTokens { count -= 1 }
        return render(options: 2, slots: count)
    }

    private func render(options: Int, slots count: Int) -> String {
        var lines: [String] = wish.isEmpty ? [] : ["They asked for: \(wish)", ""]
        for slot in slots.prefix(count) {
            lines.append("Slot \(slot.number), \(Self.weekday(slot.ref.day)) \(slot.ref.slot.rawValue):")
            for option in slot.options.prefix(options) {
                let category = option.candidate.category.isEmpty ? "" : " [\(option.candidate.category)]"
                lines.append("\(option.number). \(option.candidate.title)\(category): \(option.candidate.facts.joined(separator: "; "))")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func weekday(_ day: MealDay) -> String {
        String(MealSuggestionEngine.weekdays[day.weekday - 1].dropLast())
    }

    // MARK: - What it answers

    /// The picks that hold up. A number that isn't one of the slot's own, or a
    /// second answer for a slot, is dropped and the engine's pick stands; a
    /// reason that says something the facts don't is dropped on its own.
    func check(_ picks: [MealPick]) -> [MealSlotRef: MealCheckedPick] {
        var checked: [MealSlotRef: MealCheckedPick] = [:]
        for pick in picks {
            guard let slot = slots.first(where: { $0.number == pick.slot }), checked[slot.ref] == nil,
                  let candidate = slot.options.first(where: { $0.number == pick.meal })?.candidate,
                  !checked.values.contains(where: { $0.candidate.dish.repeats(candidate.dish) })
            else { continue }
            // Said of two meals, it says nothing about either: the real model
            // called nine of a week's fourteen "Quick and satisfying".
            let isOwn = picks.count { MealText.folded($0.why) == MealText.folded(pick.why) } == 1
            checked[slot.ref] = MealCheckedPick(candidate: candidate, reason: isOwn ? reason(pick.why, for: candidate) : nil)
        }
        return checked
    }

    /// The reason as it's shown, nil when it can't be.
    private func reason(_ why: String, for candidate: MealCandidate) -> String? {
        guard let why = MealText.trimmed(why) else { return nil }
        // The first sentence: asked for a few words, it goes on to explain them.
        let first = why.range(of: ". ").map { String(why[..<$0.lowerBound]) } ?? why
        let text = first.hasSuffix(".") ? String(first.dropLast()) : first
        guard MealReasonCheck(candidate: candidate, people: people, dishes: dishes).allows(text) else { return nil }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
