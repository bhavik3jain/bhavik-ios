import Foundation

/// The evening-before reminders Recipes has set on this device, where Meals
/// can see them.
///
/// Someone who asked a recipe to remind them on Monday evening, and has that
/// recipe on Tuesday in the meal plan with "soak the beans" on it, was going
/// to be told twice at eight o'clock. Recipes says what it will say here, and
/// Meals leaves out its own where that covers it. Only on this device, like
/// the reminders.
public struct PrepCover: Codable, Equatable, Sendable {
    public let recipeKey: String
    public let recipeName: String
    /// The day it's cooked, Gregorian.
    public let year: Int
    public let month: Int
    public let day: Int
    /// What the reminder says, in the note's own words.
    public let words: String

    public init(recipeKey: String, recipeName: String, year: Int, month: Int, day: Int, words: String) {
        self.recipeKey = recipeKey
        self.recipeName = recipeName
        self.year = year
        self.month = month
        self.day = day
        self.words = words
    }

    /// Whether it's about this dish.
    public func isAbout(names: [String], key: String = "") -> Bool {
        if !key.isEmpty, key == recipeKey { return true }
        let name = PrepStep.folded(recipeName)
        return !name.isEmpty && names.contains { PrepStep.folded($0) == name }
    }

    /// Whether it says to do `step`. By what it says and not by the evening
    /// alone: the recipe's note speaks of the beans and not of the chicken
    /// that has to come out of the freezer.
    public func covers(_ step: PrepStep) -> Bool {
        guard case .clock(daysBefore: 1, let minute) = step.timing, minute >= 17 * 60 else { return false }
        return step.isSaid(in: words)
    }
}

@MainActor
public enum PrepCoverage {
    /// Posted on the main thread when it changes.
    public nonisolated static let didChange = Notification.Name("PrepCoverage.didChange")
    private static let defaultsKey = "core.prepCoverage"

    public static func covers(defaults: UserDefaults = .standard) -> [PrepCover] {
        defaults.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode([PrepCover].self, from: $0) } ?? []
    }

    public static func set(_ covers: [PrepCover], defaults: UserDefaults = .standard) {
        guard covers != self.covers(defaults: defaults) else { return }
        defaults.set(covers.isEmpty ? nil : try? JSONEncoder().encode(covers), forKey: defaultsKey)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
