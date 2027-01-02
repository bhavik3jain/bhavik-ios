import Foundation

/// Which four trackers have a tile on the home screen, in their places: the
/// top one, the two small ones, and the wide one.
///
/// Trackers are plain string IDs, as in `TrackerLayout`. What's stored is what
/// was chosen; `tiles(visible:)` fits it to the trackers there are to show, so
/// one that's hidden in Settings loses its tile and gets it back with it.
public struct HomeLayout: Codable, Equatable, Sendable {
    public static let count = 4
    /// Trips, To-Do, Finance and Orders.
    public static let standard = HomeLayout(chosen: ["trips", "todo", "finance", "parcels"])
    /// The rest in the order the home screen gives them while nobody has
    /// ordered the trackers themselves.
    public static let standardOrder = ["trips", "todo", "finance", "parcels", "meals", "tv", "recipes", "gym", "fuel", "explore", "fantasy"]

    public private(set) var chosen: [String]

    public init(chosen: [String]) {
        self.chosen = chosen
    }

    /// Four of `visible`, or all of them when there are fewer: the chosen ones
    /// that are there, then whichever come first in `visible` in the places of
    /// those that aren't.
    public func tiles(visible: [String]) -> [String] {
        var seen = Set<String>()
        // Deduped too: another device's data is only as good as the build that
        // wrote it.
        let kept = chosen.prefix(Self.count).map { visible.contains($0) && seen.insert($0).inserted ? $0 : nil }
        var spare = visible.filter { !seen.contains($0) }[...]
        let slots = kept + Array(repeating: nil, count: Self.count - kept.count)
        return slots.compactMap { $0 ?? spare.popFirst() }
    }

    /// What to keep once Edit Home closes on `edited`. A layout that only says
    /// what's already on screen changes nothing: saved anyway, just looking at
    /// Edit Home gave a hidden tracker's place away for good.
    public func adopting(_ edited: HomeLayout, visible: [String]) -> HomeLayout {
        edited.chosen == tiles(visible: visible) ? self : edited
    }

    /// Which size each of `count` tiles is: the top one is always the dark
    /// card, and nothing small is ever left on its own.
    public static func sizes(count: Int) -> [HomeTile.Size] {
        switch count {
        case ..<1: []
        case 1: [.top]
        case 2: [.top, .wide]
        case 3: [.top, .small, .small]
        default: [.top, .small, .small, .wide]
        }
    }

    /// The trackers with no tile, in `visible`'s order: the row of icons and
    /// More.
    public func others(visible: [String]) -> [String] {
        let tiles = Set(tiles(visible: visible))
        return visible.filter { !tiles.contains($0) }
    }

    /// The home screen's order of `layout`'s trackers: the person's own once
    /// they've arranged them, else `standardOrder`.
    public static func ordered(_ layout: TrackerLayout, known: [String]) -> [String] {
        guard layout.order == TrackerLayout.default(for: known).order else { return layout.visible }
        let place = Dictionary(uniqueKeysWithValues: standardOrder.enumerated().map { ($1, $0) })
        return layout.visible.enumerated()
            .sorted { (place[$0.element] ?? .max, $0.offset) < (place[$1.element] ?? .max, $1.offset) }
            .map(\.element)
    }
}

/// Edit Home while it's open: four places, any of them empty until another
/// tracker is put in it.
public struct HomeLayoutDraft: Equatable, Sendable {
    public private(set) var places: [String?]

    /// - Parameter places: fewer than four when there aren't four trackers to
    ///   show.
    public init(_ tiles: [String], places: Int = HomeLayout.count) {
        self.places = Array((tiles.map(Optional.some) + Array(repeating: nil, count: places)).prefix(places))
    }

    public var isFull: Bool { !places.contains(nil) }

    public mutating func remove(_ id: String) {
        if let index = places.firstIndex(of: id) { places[index] = nil }
    }

    /// Into the first empty place, or in place of the last tile when there is
    /// none: there are always exactly four.
    public mutating func add(_ id: String) {
        guard !places.isEmpty, !places.contains(id) else { return }
        places[places.firstIndex(of: nil) ?? places.count - 1] = id
    }

    /// Takes `id` to `index`, and those between shuffle along.
    public mutating func move(_ id: String, to index: Int) {
        guard let from = places.firstIndex(of: id), places.indices.contains(index), from != index else { return }
        places.insert(places.remove(at: from), at: index)
    }

    /// What to save: an empty place goes to the first of `visible` with no
    /// tile.
    public func layout(visible: [String]) -> HomeLayout {
        let taken = Set(places.compactMap(\.self))
        var spare = visible.filter { !taken.contains($0) }[...]
        return HomeLayout(chosen: places.compactMap { $0 ?? spare.popFirst() })
    }
}
