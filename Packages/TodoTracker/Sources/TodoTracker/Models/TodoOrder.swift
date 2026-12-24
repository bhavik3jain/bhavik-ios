import Foundation

/// Working out `sortOrder`s.
///
/// Each changed to-do is a record uploaded, so putting one between two others
/// gives it the number halfway and leaves the rest alone. Halving runs out
/// after about fifty goes at the same gap, and two devices can have handed out
/// the same number; only then is the whole group numbered again.
enum TodoOrder {
    enum Placement: Equatable {
        /// Only the to-do being placed changes.
        case one(Double)
        /// No room: every to-do in the group, the placed one included, in its
        /// new order.
        case renumbered([Double])
    }

    /// Where a to-do goes to stand last.
    static func last(after orders: [Double]) -> Double { (orders.max() ?? 0) + 1 }

    /// `orders` is the group in the order it's shown, without the to-do being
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
