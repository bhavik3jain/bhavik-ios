import Core
import Foundation
import Observation

/// "Remind me the evening before": one recipe, the day it's being cooked, and
/// what has to be started, in the note's own words.
public struct NightBeforeReminder: Codable, Equatable, Identifiable, Sendable {
    public let recipeURI: String
    public var recipeName: String
    /// The day it's cooked, as a day and not a moment: eight in the evening
    /// before it, wherever the phone is by then.
    public let year: Int
    public let month: Int
    public let day: Int
    public var words: String

    /// What Meals knows the recipe by. Nil in one set before there was one.
    public var recipeKey: String?

    public var id: String { recipeURI }

    /// What Meals reads, to leave out a step this already reminds them of.
    var cover: PrepCover {
        PrepCover(recipeKey: recipeKey ?? "", recipeName: recipeName, year: year, month: month, day: day, words: words)
    }

    public init(recipeURI: String, recipeName: String, cookingOn date: Date, words: String, recipeKey: String? = nil, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.recipeURI = recipeURI
        self.recipeName = recipeName
        self.year = parts.year ?? 0
        self.month = parts.month ?? 0
        self.day = parts.day ?? 0
        self.words = words
        self.recipeKey = recipeKey
    }

    public func cookingDay(calendar: Calendar = .current) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    public func fireDate(calendar: Calendar = .current) -> Date? {
        cookingDay(calendar: calendar).flatMap { NightBefore.fireDate(cookingOn: $0, calendar: calendar) }
    }

    public func isUpcoming(asOf now: Date = .now, calendar: Calendar = .current) -> Bool {
        fireDate(calendar: calendar).map { $0 > now } ?? false
    }
}

public enum NightBefore {
    /// Eight in the evening.
    static let hour = 20

    /// The evening before the day it's cooked.
    public static func fireDate(cookingOn day: Date, calendar: Calendar = .current) -> Date? {
        guard let evening = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: day)) else { return nil }
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: evening)
    }

    /// Tomorrow, which is what "the night before" means tonight.
    public static func defaultDay(asOf now: Date = .now, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
    }

    /// What picking that day comes to, said under the date.
    static func explanation(cookingOn day: Date, asOf now: Date = .now, calendar: Calendar = .current) -> String {
        guard let fires = fireDate(cookingOn: day, calendar: calendar) else { return "" }
        guard fires > now else {
            return calendar.isDate(fires, inSameDayAs: now)
                ? "It’s past 8 pm already, so start it now. Or pick a later day."
                : "The evening before has gone. Pick a later day."
        }
        return "Reminds you \(RecipeDay.inSentence(fires, asOf: now, calendar: calendar)) at 8 pm, on this device."
    }

    /// Whether there's still an evening left to remind them in. At nine at
    /// night, tomorrow is too late: it has to be started now.
    public static func canRemind(cookingOn day: Date, asOf now: Date = .now, calendar: Calendar = .current) -> Bool {
        fireDate(cookingOn: day, calendar: calendar).map { $0 > now } ?? false
    }
}

/// The night-before reminders set on this device. One per recipe, never
/// synced: whoever asked is the one who'll be in the kitchen.
@MainActor
@Observable
public final class NightBeforeStore {
    public static let shared = NightBeforeStore(onChange: { RecipeAlerts.reschedule() })

    static let defaultsKey = "recipes.nightBefore"
    /// iOS keeps 64 pending notifications for the whole app and drops the
    /// furthest off without a word. Recipes keeps to eight, four of them for
    /// these, so a fifth is refused out loud instead.
    public nonisolated static let maximumReminders = 4

    public private(set) var reminders: [NightBeforeReminder]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let onChange: @MainActor () -> Void

    init(defaults: UserDefaults = .standard, asOf now: Date = .now, onChange: @escaping @MainActor () -> Void = {}) {
        self.defaults = defaults
        self.onChange = onChange
        let stored = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([NightBeforeReminder].self, from: $0) } ?? []
        reminders = stored.filter { $0.isUpcoming(asOf: now) }
    }

    public func reminder(forRecipe uri: String, asOf now: Date = .now) -> NightBeforeReminder? {
        reminders.first { $0.recipeURI == uri && $0.isUpcoming(asOf: now) }
    }

    /// What Meals needn't remind of as well.
    func covers(asOf now: Date = .now) -> [PrepCover] {
        reminders.filter { $0.isUpcoming(asOf: now) }.map(\.cover)
    }

    /// Whether another can be set. Changing a recipe's own always can.
    public func hasRoom(forRecipe uri: String, asOf now: Date = .now) -> Bool {
        reminders.filter { $0.recipeURI != uri && $0.isUpcoming(asOf: now) }.count < Self.maximumReminders
    }

    /// Sets a recipe's reminder in place of any it had. Returns false, and
    /// changes nothing, when that evening has gone or there's no room.
    @discardableResult
    public func set(_ reminder: NightBeforeReminder, asOf now: Date = .now) -> Bool {
        guard reminder.isUpcoming(asOf: now), hasRoom(forRecipe: reminder.recipeURI, asOf: now) else { return false }
        reminders.removeAll { $0.recipeURI == reminder.recipeURI || !$0.isUpcoming(asOf: now) }
        reminders.append(reminder)
        changed()
        return true
    }

    public func cancel(recipe uri: String) {
        guard reminders.contains(where: { $0.recipeURI == uri }) else { return }
        reminders.removeAll { $0.recipeURI == uri }
        changed()
    }

    /// The recipe was edited: the reminder says what the note says now, and
    /// goes if nothing in it has to be started the night before any more.
    public func update(recipe uri: String, name: String, words: String) {
        guard let index = reminders.firstIndex(where: { $0.recipeURI == uri }) else { return }
        guard !words.isEmpty else { return cancel(recipe: uri) }
        guard reminders[index].words != words || reminders[index].recipeName != name else { return }
        reminders[index].words = words
        reminders[index].recipeName = name
        changed()
    }

    public func prune(keeping isAlive: (String) -> Bool, asOf now: Date = .now) {
        let kept = reminders.filter { $0.isUpcoming(asOf: now) && isAlive($0.recipeURI) }
        guard kept != reminders else { return }
        reminders = kept
        changed()
    }

    private func changed() {
        if reminders.isEmpty {
            defaults.removeObject(forKey: Self.defaultsKey)
        } else {
            defaults.set(try? JSONEncoder().encode(reminders), forKey: Self.defaultsKey)
        }
        onChange()
    }
}
