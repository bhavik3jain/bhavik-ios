#if DEBUG
import Foundation

/// A made-up advisor that answers the same way every time, for tests and
/// `-MealAdvisorStub YES`: the second meal of every slot that has one, so the
/// model's path can be told from the engine's, and "Stub: " and its name for why.
public struct StubMealAdvisor: MealAdvising {
    public var availability: MealAdvisorAvailability
    /// Thrown instead of answering, to test the fallback.
    public var failure: MealAdvisorError?
    /// Given back instead of its own picks.
    public var picks: [MealPick]?
    public var delay: Duration

    public static var isRequested: Bool { UserDefaults.standard.bool(forKey: "MealAdvisorStub") }

    public init(availability: MealAdvisorAvailability = .available, failure: MealAdvisorError? = nil, picks: [MealPick]? = nil, delay: Duration = .zero) {
        self.availability = availability
        self.failure = failure
        self.picks = picks
        self.delay = delay
    }

    /// The ones with a word of the wish in them.
    public func meals(suiting wish: String, from meals: [String]) async throws -> [Int] {
        if let failure { throw failure }
        let words = MealReasonCheck.words(wish)
        return meals.indices.filter { !Set(MealReasonCheck.words(meals[$0])).isDisjoint(with: words) }.map { $0 + 1 }
    }

    public func choose(from brief: MealSuggestionBrief) async throws -> [MealPick] {
        if delay > .zero { try await Task.sleep(for: delay) }
        if let failure { throw failure }
        return picks ?? brief.slots.compactMap { slot in
            guard let option = slot.options.dropFirst().first ?? slot.options.first else { return nil }
            return MealPick(slot: slot.number, meal: option.number, why: "Stub: \(option.candidate.title)")
        }
    }
}
#endif
