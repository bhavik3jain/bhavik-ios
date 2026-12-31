import Foundation

/// What kind of thing there is to arrange. Stored as its raw value, like
/// `ItemKind`, so adding a case is never a schema change.
public enum TripTaskKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case flight
    case hotel
    case activity
    case transport
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .flight: "Flight"
        case .hotel: "Hotel"
        case .activity: ItemKind.activity.displayName
        case .transport: ItemKind.transit.displayName
        case .other: ItemKind.other.displayName
        }
    }

    /// The same symbols the plan uses for the same things.
    public var symbolName: String {
        switch self {
        case .flight: "airplane"
        case .hotel: ItemKind.lodging.symbolName
        case .activity: ItemKind.activity.symbolName
        case .transport: ItemKind.transit.symbolName
        case .other: "checklist"
        }
    }

    /// The kind a quickly typed title is most likely about. Without it every
    /// one typed in a hurry was Other, and ticking off "Book a hotel" never
    /// offered to keep its booking code. Whole words only, so "flightless" and
    /// "carry-on" stay Other; the row shows the result and the editor changes it.
    public static func guess(from title: String) -> TripTaskKind {
        let words = Set(title.lowercased().split { !$0.isLetter }.map(String.init))
        return keywords.first { !words.isDisjoint(with: $0.words) }?.kind ?? .other
    }

    /// In order: "Train to the hotel" is a train, "Car at the airport" a car.
    private static let keywords: [(kind: TripTaskKind, words: Set<String>)] = [
        (.flight, ["flight", "flights", "fly"]),
        (.transport, ["train", "trains", "car", "taxi", "transfer", "transfers", "bus", "ferry", "transport"]),
        (.hotel, ["hotel", "hotels", "hostel", "airbnb", "apartment", "villa", "cabin", "stay", "room", "rooms"]),
        (.activity, ["ticket", "tickets", "tour", "tours", "museum", "table", "restaurant", "dinner", "class", "show"]),
    ]
}
