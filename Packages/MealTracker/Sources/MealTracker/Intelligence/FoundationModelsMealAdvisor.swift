import Foundation
import FoundationModels

// FoundationModels is weak-linked on its own, as Trips found, as long as every
// use sits behind `#available(iOS 26.0, macOS 26.0, *)`. Both platforms,
// always: `*` alone matches macOS 15 too.

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GeneratedMealPick {
    @Guide(description: "The slot's number")
    var slot: Int
    @Guide(description: "The number of one meal listed under that slot")
    var meal: Int
    @Guide(description: "3 to 7 plain words on what this meal is like to eat, different from every other one")
    var why: String
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GeneratedMealNumbers {
    @Guide(description: "The numbers of the meals that suit best", .maximumCount(14))
    var numbers: [Int]
}

/// Apple's on-device model. It only chooses among `MealSuggestionEngine`'s
/// candidates, by number, and words why; `MealSuggestionBrief.check` throws
/// out what doesn't hold up. Nothing leaves the device.
///
/// Thin and untested, like Trips'. `-MealAdvisorProbe YES` (Debug) runs it on
/// the seeded household.
@available(iOS 26.0, macOS 26.0, *)
public struct FoundationModelsMealAdvisor: MealAdvising {
    static let instructions = """
        You help a household decide what to eat next week. You are given numbered slots, each with a few numbered meals and facts about them. \
        For every slot, pick exactly one of the meals listed under that slot, by its number. \
        The first meal listed is a good default; take another when it gives a more varied week, \
        with different kinds of food on days next to each other. \
        For each pick write 3 to 7 plain words on what the meal is like to eat, the way a friend would say it. One phrase, not a sentence. \
        The facts are shown beside your words, so don't repeat them: no numbers, no days, nothing on how often they have it. \
        Every reason is different and about that meal only: nothing about other meals or people. \
        Never invent cooking times or ingredients.
        """

    static let wishInstructions = """
        You know food well. From a numbered list of a household's meals, pick the ones that best suit what they ask for, by number. \
        Be choosy: leave out every meal that doesn't clearly suit it. Lasagne isn't light, and a stew isn't quick.
        """

    public init() {}

    public var availability: MealAdvisorAvailability {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            return model.supportsLocale() ? .available : .unsupportedLanguage
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled: return .notEnabled
            case .modelNotReady: return .notReady
            case .deviceNotEligible: return .deviceNotEligible
            @unknown default: return .deviceNotEligible
            }
        }
    }

    public func meals(suiting wish: String, from meals: [String]) async throws -> [Int] {
        let session = LanguageModelSession(instructions: Instructions(Self.wishInstructions))
        let list = meals.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n")
        return try await session.respond(
            to: Prompt("Meals:\n\(list)\n\nThey ask for: \(MealSuggestionBrief.clip(wish))"),
            generating: GeneratedMealNumbers.self,
            options: GenerationOptions(temperature: 0)
        ).content.numbers
    }

    public func choose(from brief: MealSuggestionBrief) async throws -> [MealPick] {
        let session = LanguageModelSession(instructions: Instructions(Self.instructions))
        let prompt = await Self.fittedPrompt(for: brief).text
        let count = prompt.split(separator: "\n").count { $0.hasPrefix("Slot ") }
        let answer = try await session.respond(
            to: Prompt(prompt),
            schema: try Self.schema(slots: count),
            options: GenerationOptions(temperature: 0.3)
        ).content
        return try answer.value([GeneratedMealPick].self, forProperty: "picks").map { MealPick(slot: $0.slot, meal: $0.meal, why: $0.why) }
    }

    /// Exactly one pick a slot. Told only "at most 14", the model made up a
    /// fourteenth for a week of thirteen.
    private static func schema(slots: Int) throws -> GenerationSchema {
        let picks = DynamicGenerationSchema(
            arrayOf: DynamicGenerationSchema(type: GeneratedMealPick.self),
            minimumElements: slots,
            maximumElements: slots
        )
        let property = DynamicGenerationSchema.Property(name: "picks", description: "One pick for every slot, in order", schema: picks)
        return try GenerationSchema(root: DynamicGenerationSchema(name: "MealWeek", properties: [property]), dependencies: [])
    }

    /// The brief cut to fit what the model can read with room to answer. From
    /// 26.4 the model counts for itself, and it's cut again if the estimate
    /// was short. The same steps as Trips' `fittedPrompt`.
    static func fittedPrompt(for brief: MealSuggestionBrief) async -> (text: String, budget: Int) {
        let model = SystemLanguageModel.default
        var budget = MealSuggestionBrief.promptBudget(contextSize: model.contextSize)
        var text = brief.prompt(maxTokens: budget)
        if #available(iOS 26.4, macOS 26.4, *) {
            if let instructions = try? await model.tokenCount(for: Instructions(instructions)),
               let schema = try? await model.tokenCount(for: schema(slots: 14)) {
                budget = MealSuggestionBrief.promptBudget(contextSize: model.contextSize, overhead: instructions + schema)
                text = brief.prompt(maxTokens: budget)
            }
            var target = budget
            for _ in 0..<3 {
                guard let counted = try? await model.tokenCount(for: Prompt(text)), counted > budget else { break }
                target = max(64, target * MealSuggestionBrief.estimatedTokens(text) / max(counted, 1) - 32)
                text = brief.prompt(maxTokens: target)
            }
        }
        return (text, budget)
    }

    /// "612 tokens counted by the model, budget 2,396", for the probe.
    static func fittedPromptReport(for brief: MealSuggestionBrief) async -> String {
        let (text, budget) = await fittedPrompt(for: brief)
        var counted = "not counted (before 26.4)"
        if #available(iOS 26.4, macOS 26.4, *), let tokens = try? await SystemLanguageModel.default.tokenCount(for: Prompt(text)) {
            counted = "\(tokens) tokens counted by the model"
        }
        return "\(counted), ~\(MealSuggestionBrief.estimatedTokens(text)) estimated, budget \(budget)"
    }

    /// "available · 4096 tokens", for the probe.
    static var modelDescription: String {
        let model = SystemLanguageModel.default
        var parts = ["\(model.availability)"]
        if #available(iOS 27.0, macOS 27.0, *) { parts.append(model.variant.displayName) }
        return (parts + ["\(model.contextSize) tokens", "supportsLocale: \(model.supportsLocale())"]).joined(separator: " · ")
    }
}
