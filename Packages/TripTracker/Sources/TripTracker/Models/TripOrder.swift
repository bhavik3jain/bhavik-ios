import Foundation

/// Working out `sortOrder`s for a trip's tasks and for trip ideas, as To-Do's
/// `TodoOrder` does for its own.
///
/// Each changed row is a record uploaded, so putting one between two others
/// gives it the number halfway and leaves the rest alone. Halving runs out
/// after about fifty goes at the same gap, and two devices can have handed out
/// the same number; only then is the whole group numbered again.
enum TripOrder {
    enum Placement: Equatable {
        /// Only the one being placed changes.
        case one(Double)
        /// No room: every row in the group, the placed one included, in its
        /// new order.
        case renumbered([Double])
    }

    /// Where one goes to stand last.
    static func last(after orders: [Double]) -> Double { (orders.max() ?? 0) + 1 }

    /// `orders` is the group in the order it's shown, without the one being
    /// placed; `index` is where it goes among them.
    static func placing(at index: Int, among orders: [Double]) -> Placement {
        let index = min(max(index, 0), orders.count)
        let before = index > 0 ? orders[index - 1] : nil
        let after = index < orders.count ? orders[index] : nil
        let order: Double = switch (before, after) {
        case let (before?, after?): before + (after - before) / 2
        case let (before?, nil): before + 1
        case let (nil, after?): after - 1
        case (nil, nil): 1
        }
        guard order > before ?? -.infinity, order < after ?? .infinity else {
            return .renumbered((0...orders.count).map { Double($0 + 1) })
        }
        return .one(order)
    }
}

/// Anything put in order by a fractional `sortOrder`.
protocol TripSortable: AnyObject {
    var sortOrder: Double { get set }
}

extension SharedTripTask: TripSortable {}
extension SharedTripWish: TripSortable {}

extension TripOrder {
    /// `onMove` over `group`, given as it's shown. Doesn't save. Letting go
    /// where it was changes nothing, and so does a numbering afresh that would
    /// have to touch one `canChange` turns down.
    static func move<Item: TripSortable>(
        _ group: [Item],
        from source: Int,
        to destination: Int,
        canChange: (Item) -> Bool = { _ in true }
    ) {
        guard group.indices.contains(source), destination != source, destination != source + 1 else { return }
        var others = group
        let moved = others.remove(at: source)
        guard canChange(moved) else { return }
        let index = min(max(destination > source ? destination - 1 : destination, 0), others.count)
        switch placing(at: index, among: others.map(\.sortOrder)) {
        case .one(let order):
            moved.sortOrder = order
        case .renumbered(let orders):
            guard others.allSatisfy(canChange) else { return }
            others.insert(moved, at: index)
            for (item, order) in zip(others, orders) where item.sortOrder != order { item.sortOrder = order }
        }
    }
}
