import Foundation
import Observation

/// The timers running on this device. Never synced: a pan is in front of one
/// person, and a timer started on the phone going off on the Mac upstairs
/// helps nobody.
///
/// Kept in UserDefaults so a timer outlives the app being closed. What rings
/// while it's closed is the notifications `RecipeAlerts` schedules from here.
@MainActor
@Observable
public final class CookTimers {
    public static let shared = CookTimers(onChange: {
        RecipeAlerts.reschedule()
        TimerBell.shared.arm()
    })

    static let defaultsKey = "recipes.timers"

    public private(set) var timers: [CookTimer]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let onChange: @MainActor () -> Void

    init(defaults: UserDefaults = .standard, asOf now: Date = .now, onChange: @escaping @MainActor () -> Void = {}) {
        self.defaults = defaults
        self.onChange = onChange
        let stored = defaults.data(forKey: Self.defaultsKey).flatMap { try? JSONDecoder().decode([CookTimer].self, from: $0) } ?? []
        timers = stored.filter { !$0.isStale(asOf: now) }
    }

    public func timers(forRecipe uri: String) -> [CookTimer] {
        timers.filter { $0.recipeURI == uri }
    }

    /// The timer started from a time on a line, if it's still going (or has
    /// just gone). The words have to match too: after an edit the same line
    /// number can hold something else.
    public func timer(at place: String, lineText: String) -> CookTimer? {
        timers.last { $0.place == place && $0.lineText == lineText }
    }

    /// Starts one, or hands back the one already running there: the second
    /// tap on a chip means "show me", not "start over". One that has finished
    /// starts again.
    @discardableResult
    public func start(
        recipeURI: String,
        recipeName: String,
        place: String,
        lineText: String,
        label: String,
        time: RecipeTime,
        asOf now: Date = .now
    ) -> CookTimer {
        if let running = timer(at: place, lineText: lineText), !running.isFinished(asOf: now) { return running }
        let timer = CookTimer(
            recipeURI: recipeURI, recipeName: recipeName, place: place,
            lineText: lineText, label: label, time: time, startedAt: now
        )
        timers.removeAll { $0.place == place || $0.isStale(asOf: now) }
        timers.append(timer)
        changed()
        return timer
    }

    public func pause(_ id: UUID, asOf now: Date = .now) {
        update(id) { $0.pause(asOf: now) }
    }

    public func resume(_ id: UUID, asOf now: Date = .now) {
        update(id) { $0.resume(asOf: now) }
    }

    public func stop(_ id: UUID) {
        guard timers.contains(where: { $0.id == id }) else { return }
        timers.removeAll { $0.id == id }
        changed()
    }

    /// Clears away the ones of a recipe that have finished ringing, when its
    /// cook is done. One still going — the dough in the fridge — keeps going.
    public func clearFinished(forRecipe uri: String, asOf now: Date = .now) {
        let kept = timers.filter { $0.recipeURI != uri || !$0.isFinished(asOf: now) }
        guard kept.count != timers.count else { return }
        timers = kept
        changed()
    }

    /// Drops the timers of recipes that are gone, and those long over.
    public func prune(keeping isAlive: (String) -> Bool, asOf now: Date = .now) {
        let kept = timers.filter { !$0.isStale(asOf: now) && isAlive($0.recipeURI) }
        guard kept != timers else { return }
        timers = kept
        changed()
    }

    /// The next moment any timer rings, for cooking mode to wait on.
    public func nextRing(after now: Date = .now) -> Date? {
        timers.flatMap { $0.ringDates(after: now).map(\.date) }.min()
    }

    private func update(_ id: UUID, _ change: (inout CookTimer) -> Void) {
        guard let index = timers.firstIndex(where: { $0.id == id }) else { return }
        let before = timers[index]
        change(&timers[index])
        if timers[index] != before { changed() }
    }

    private func changed() {
        if timers.isEmpty {
            defaults.removeObject(forKey: Self.defaultsKey)
        } else {
            defaults.set(try? JSONEncoder().encode(timers), forKey: Self.defaultsKey)
        }
        onChange()
    }
}

extension CookTimers {
    /// The place of one of a line's times, which is what finds its timer again.
    static func place(line: RecipeLine, mark: Int, way: SharedRecipeWay) -> String {
        CookTimerPlace(way: way.uri, line: line.id, mark: mark).string
    }

    /// Starts one of a line's times, asking for notifications the first time
    /// anyone does. It runs without them too, as long as the app is open.
    func start(line: RecipeLine, mark: Int, way: SharedRecipeWay, of recipe: SharedRecipe, asOf now: Date = .now) {
        let times = line.times
        guard times.indices.contains(mark) else { return }
        start(
            recipeURI: recipe.uri, recipeName: recipe.displayName,
            place: Self.place(line: line, mark: mark, way: way),
            lineText: line.text, label: times[mark].text, time: times[mark].time, asOf: now
        )
        RecipeAlerts.askForPermission()
    }
}
