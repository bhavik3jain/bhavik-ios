import Foundation
import Observation

/// What's out on the counter already, for the cook going on now, on this
/// device.
///
/// Never synced: each box ticked would be an upload and an alert, and the
/// partner isn't the one standing at the cupboard.
@MainActor
@Observable
final class GatherTicks {
    static let shared = GatherTicks()

    static let defaultsKey = "recipes.gathered"
    /// The next day it's another dinner, as it is for the line they got to.
    static let keptFor = CookProgress.keptFor

    private struct Ticked: Codable, Equatable {
        /// `GatherList.Item.id`s.
        var items: Set<String>
        var savedAt: Date
    }

    private var ways: [String: Ticked]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, asOf now: Date = .now) {
        self.defaults = defaults
        let stored = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([String: Ticked].self, from: $0) } ?? [:]
        ways = stored.filter { Self.isFresh($0.value, asOf: now) }
    }

    /// The ids ticked for one way of a recipe. Ones whose line has been edited
    /// since are in here still, and match nothing.
    func ticked(way uri: String, asOf now: Date = .now) -> Set<String> {
        guard let ticked = ways[uri], Self.isFresh(ticked, asOf: now) else { return [] }
        return ticked.items
    }

    func toggle(_ item: GatherList.Item, way uri: String, asOf now: Date = .now) {
        let items = ticked(way: uri, asOf: now).symmetricDifference([item.id])
        ways[uri] = items.isEmpty ? nil : Ticked(items: items, savedAt: now)
        write()
    }

    /// Done, Start Over, or the recipe has gone.
    func clear(way uri: String) {
        guard ways.removeValue(forKey: uri) != nil else { return }
        write()
    }

    private static func isFresh(_ ticked: Ticked, asOf now: Date) -> Bool {
        abs(now.timeIntervalSince(ticked.savedAt)) < keptFor
    }

    private func write() {
        if ways.isEmpty {
            defaults.removeObject(forKey: Self.defaultsKey)
        } else {
            defaults.set(try? JSONEncoder().encode(ways), forKey: Self.defaultsKey)
        }
    }
}

/// Which page cooking mode opens on.
enum CookOpening: Equatable, Sendable {
    case gather, lines

    /// Gather, for a cook that's only starting. One that's under way — a line
    /// turned, a timer going, or a time tapped on the recipe's page — goes back
    /// to the stove, and a note with nothing in it to take out to its first line.
    init(list: GatherList, isAtALine: Bool, hasTimer: Bool) {
        self = list.isEmpty || isAtALine || hasTimer ? .lines : .gather
    }
}
