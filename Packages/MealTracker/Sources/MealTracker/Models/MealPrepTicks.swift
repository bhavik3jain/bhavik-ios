import Foundation
import Observation

/// The prep steps ticked off on this device. Never synced: a tick would be an
/// upload and an iCloud alert to the others for every bowl of beans, and each
/// device's own reminders are what it stops.
@MainActor
@Observable
final class MealPrepTicks {
    static let shared = MealPrepTicks(onChange: { MealPrepReminders.changed() })

    nonisolated static let defaultsKey = "meals.prepTicks"
    /// Long after the meal it was for.
    private static let keptFor: TimeInterval = 30 * 86_400

    /// When each was ticked.
    private var dates: [String: Date]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let onChange: @MainActor () -> Void

    init(defaults: UserDefaults = .standard, asOf now: Date = .now, onChange: @escaping @MainActor () -> Void = {}) {
        self.defaults = defaults
        self.onChange = onChange
        let stored = defaults.dictionary(forKey: Self.defaultsKey) as? [String: Date] ?? [:]
        dates = stored.filter { now.timeIntervalSince($0.value) < Self.keptFor }
    }

    nonisolated static func key(meal: String, step: String) -> String { "\(meal)#\(step)" }

    var ticked: Set<String> { Set(dates.keys) }

    func toggle(_ task: MealPrepTask, asOf now: Date = .now) {
        if task.isTicked(in: ticked) {
            for key in task.keys { dates[key] = nil }
        } else {
            for key in task.keys { dates[key] = now }
        }
        defaults.set(dates, forKey: Self.defaultsKey)
        onChange()
    }
}
