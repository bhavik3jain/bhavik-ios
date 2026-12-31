import Foundation

/// One trip idea as the screens read it: plain values, for the reason on
/// `TripTaskEntry`.
struct TripWishEntry: Identifiable, Equatable, Sendable {
    /// `SharedTripWish.rowID`.
    let id: String
    var title: String
    var destination = ""
    var length: TripLength = .weekend
    var notes = ""
    var link = ""
    var sortOrder = 0.0
    var createdAt = Date.distantPast

    static func isOrdered(_ lhs: TripWishEntry, before rhs: TripWishEntry) -> Bool {
        (lhs.sortOrder, lhs.createdAt, lhs.id) < (rhs.sortOrder, rhs.createdAt, rhs.id)
    }

    /// Where and what about it, under the title.
    var detail: String {
        [destination, notes].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension TripWishEntry {
    init(_ wish: SharedTripWish) {
        self.init(
            id: wish.rowID,
            title: wish.title,
            destination: wish.destination,
            length: wish.length,
            notes: wish.notes,
            link: wish.link,
            sortOrder: wish.sortOrder,
            createdAt: wish.createdAt
        )
    }
}

/// Trip ideas grouped by length, always all three, shortest first.
struct TripWishShelf: Equatable, Sendable {
    struct Group: Identifiable, Equatable, Sendable {
        let length: TripLength
        let entries: [TripWishEntry]

        var id: TripLength { length }

        /// "Porto, Bruges, Ghent", or the length's hint. How many there are is
        /// beside it.
        func summary(limit: Int = 3) -> String {
            entries.isEmpty ? length.hint : entries.prefix(limit).map(\.title).joined(separator: ", ")
        }
    }

    let groups: [Group]

    init(_ entries: [TripWishEntry]) {
        groups = TripLength.allCases.map { length in
            Group(length: length, entries: entries.filter { $0.length == length }.sorted(by: TripWishEntry.isOrdered))
        }
    }

    init(_ wishes: some Sequence<SharedTripWish>) {
        self.init(wishes.filter { !$0.isGone }.map(TripWishEntry.init))
    }

    func entries(_ length: TripLength) -> [TripWishEntry] {
        groups.first { $0.length == length }?.entries ?? []
    }
}
