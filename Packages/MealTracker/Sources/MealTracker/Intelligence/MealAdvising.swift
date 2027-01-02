import Foundation
import SwiftUI

/// Whether the model can choose meals here, and if not, why. The same cases as
/// Trips' `TripAdvisorAvailability`, kept separate because no feature package
/// imports another.
public enum MealAdvisorAvailability: Sendable, Equatable {
    case available
    /// The device could, but Apple Intelligence is off in Settings.
    case notEnabled
    /// No Apple Intelligence on this hardware.
    case deviceNotEligible
    /// Switched on, still downloading or preparing the model.
    case notReady
    /// Below iOS 26 / macOS 26: no Foundation Models at all.
    case unsupportedOS
    /// The model doesn't speak the device's language; asking it anything throws.
    case unsupportedLanguage
    /// The person turned Meals off under Settings' Apple Intelligence.
    case turnedOff

    /// Whether Settings shows the switch: not where the model can never run.
    /// An unsupported language keeps it, since that can change in Settings.
    public var showsSetting: Bool {
        switch self {
        case .deviceNotEligible, .unsupportedOS: false
        case .available, .notEnabled, .notReady, .unsupportedLanguage, .turnedOff: true
        }
    }

    /// The line under the suggestions. Nothing about a model that can't run
    /// here or was turned off.
    func footnote(usedModel: Bool) -> String? {
        if usedModel { return "Chosen from your own meals and ideas by Apple Intelligence, on this device." }
        return switch self {
        case .notEnabled: "Turn on Apple Intelligence in Settings to ask for something lighter or quicker."
        case .notReady: "Apple Intelligence is still getting ready. These are picked without it."
        case .available, .deviceNotEligible, .unsupportedOS, .unsupportedLanguage, .turnedOff: nil
        }
    }

    /// The button's symbol. Sparkles are Apple Intelligence's.
    var symbolName: String { self == .available ? "sparkles" : "wand.and.stars" }
}

public enum MealAdvisorError: Error, Equatable, Sendable {
    case unavailable(MealAdvisorAvailability)
}

/// Chooses among the engine's candidates: the only way Meals reaches a
/// language model. Nothing here is a FoundationModels type, so views and tests
/// depend on this alone.
///
/// Every failure is the cue to show the engine's own week, never an error.
public protocol MealAdvising: Sendable {
    /// Read it in a view's body: `SystemLanguageModel.default.availability` is
    /// `Observable`, so the view follows when the model becomes ready.
    var availability: MealAdvisorAvailability { get }

    /// Which of `meals` suit `wish`, as 1-based numbers.
    func meals(suiting wish: String, from meals: [String]) async throws -> [Int]

    /// One of each slot's meals, by number, with a few words why.
    func choose(from brief: MealSuggestionBrief) async throws -> [MealPick]
}

public extension MealAdvising {
    /// What the screen goes by: turned off in Settings, nothing is sent to the
    /// model and nothing of it shows.
    func availability(isEnabled: Bool) -> MealAdvisorAvailability {
        isEnabled ? availability : .turnedOff
    }
}

/// For systems with no model, and for tests.
public struct UnavailableMealAdvisor: MealAdvising {
    public let availability: MealAdvisorAvailability

    public init(availability: MealAdvisorAvailability = .unsupportedOS) {
        self.availability = availability
    }

    public func meals(suiting wish: String, from meals: [String]) async throws -> [Int] {
        throw MealAdvisorError.unavailable(availability)
    }

    public func choose(from brief: MealSuggestionBrief) async throws -> [MealPick] {
        throw MealAdvisorError.unavailable(availability)
    }
}

public enum MealAdvisors {
    /// Both platforms are named: `*` alone would let the check pass on a
    /// macOS 15 Mac, where the framework isn't there.
    public static func makeDefault() -> any MealAdvising {
        if #available(iOS 26.0, macOS 26.0, *) {
            return FoundationModelsMealAdvisor()
        }
        return UnavailableMealAdvisor()
    }
}

public extension EnvironmentValues {
    /// The on-device model by default; `-MealAdvisorStub YES` swaps in
    /// `StubMealAdvisor` at the app root.
    @Entry var mealAdvisor: any MealAdvising = MealAdvisors.makeDefault()
    /// Settings' Meals switch, set at the app root from the synced preference.
    @Entry var mealAdvisorEnabled: Bool = true
}
