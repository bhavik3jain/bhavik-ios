import Foundation
import Observation

/// Where someone got to in a way, on this device. Closing cooking mode to look
/// something up and opening it again lands on the same line, not the first.
///
/// Never synced: each line turned would be an upload and an alert.
@MainActor
@Observable
final class CookProgress {
    static let shared = CookProgress()

    static let defaultsKey = "recipes.cooking"
    /// The next day it's another dinner.
    static let keptFor: TimeInterval = 24 * 3_600

    struct Place: Codable, Equatable {
        var position: CookPosition
        /// The words of the line, which have to be there still: an edit can put
        /// something else at the same number.
        var lineText: String
        var savedAt: Date
    }

    private(set) var places: [String: Place]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, asOf now: Date = .now) {
        self.defaults = defaults
        let stored = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([String: Place].self, from: $0) } ?? [:]
        places = stored.filter { Self.isFresh($0.value, asOf: now) }
    }

    /// Nil when it hasn't been started, or not lately.
    func position(way uri: String, in plan: CookPlan, asOf now: Date = .now) -> CookPosition? {
        guard let place = places[uri], Self.isFresh(place, asOf: now) else { return nil }
        if plan.steps.indices.contains(place.position.step), plan.steps[place.position.step].line.text == place.lineText {
            return place.position
        }
        // The note was edited under it: the same words further up or down.
        return plan.steps.first { $0.line.text == place.lineText }.map { CookPosition(step: $0.id) }
    }

    func save(_ position: CookPosition, way uri: String, in plan: CookPlan, asOf now: Date = .now) {
        guard plan.steps.indices.contains(position.step) else { return }
        places[uri] = Place(position: position, lineText: plan.steps[position.step].line.text, savedAt: now)
        write()
    }

    func clear(way uri: String) {
        guard places.removeValue(forKey: uri) != nil else { return }
        write()
    }

    private static func isFresh(_ place: Place, asOf now: Date) -> Bool {
        abs(now.timeIntervalSince(place.savedAt)) < keptFor
    }

    private func write() {
        if places.isEmpty {
            defaults.removeObject(forKey: Self.defaultsKey)
        } else {
            defaults.set(try? JSONEncoder().encode(places), forKey: Self.defaultsKey)
        }
    }
}
