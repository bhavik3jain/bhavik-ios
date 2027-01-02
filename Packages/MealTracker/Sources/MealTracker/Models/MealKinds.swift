import Foundation

/// Which meal of the day.
public enum MealSlot: String, CaseIterable, Codable, Sendable {
    case breakfast
    case lunch
    case dinner
    /// A snack, a second dinner: a meal beside the day's three. There can be
    /// several in a day, told apart by `MealSlotRef.key`.
    case extra

    /// The ones every day has.
    static let daily: [MealSlot] = [.breakfast, .lunch, .dinner]

    /// Anything a later version adds reads as dinner, as breakfast and extras
    /// do in the versions before they were added.
    init(raw: String) { self = MealSlot(rawValue: raw) ?? .dinner }

    var title: String {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .dinner: "Dinner"
        case .extra: "Extra Meal"
        }
    }

    /// Its place in the day.
    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// When the household eats, as minutes of the day.
struct MealTimes: Equatable, Sendable {
    static let breakfastDefault = 8 * 60
    static let lunchDefault = 12 * 60
    static let dinnerDefault = 18 * 60 + 30
    /// What a meal with no time of its own has stored.
    static let unset = -1

    var breakfast = breakfastDefault
    var lunch = lunchDefault
    var dinner = dinnerDefault

    /// Nil for an extra, which is whenever it says it is.
    func minute(of slot: MealSlot) -> Int? {
        switch slot {
        case .breakfast: breakfast
        case .lunch: lunch
        case .dinner: dinner
        case .extra: nil
        }
    }
}

/// Where a meal stands.
public enum MealState: String, CaseIterable, Sendable {
    case planned
    /// Not eating at home: "N/A" in the table this replaced.
    case notNeeded
    /// Looked at and left open: "???" there.
    case undecided

    init(raw: String, title: String) {
        let state = MealState(rawValue: raw) ?? .planned
        self = state == .planned && MealText.trimmed(title) == nil ? .undecided : state
    }

    /// What stands in for the meal when there's none.
    var label: String {
        switch self {
        case .planned: ""
        case .notNeeded: "Not at home"
        case .undecided: "Not decided"
        }
    }
}

/// Someone a meal is for: the key they're known by, and what they were called
/// when it was planned.
///
/// They're a list on the meal's own record and not rows of their own, because
/// CloudKit applies records whole and in no order: a meal that arrived before
/// its people would have read as everyone's.
///
/// The name is only for someone who has since been taken off the household.
/// Without it their meals had no one left to be for, which is how a meal for
/// everyone is written.
struct MealEater: Hashable, Codable, Sendable {
    let key: String
    var name: String

    private enum CodingKeys: String, CodingKey {
        case key = "k"
        case name = "n"
    }

    /// Empty text for no one named, so everyone's meal stays an empty string.
    static func encode(_ eaters: [MealEater]) -> String { MealJSON.encode(eaters) }

    /// Anything that can't be read is no one named: the meal still shows.
    static func decode(_ text: String) -> [MealEater] {
        MealJSON.decode([MealEater].self, text) ?? MealJSON.decode([String].self, text)?.map { MealEater(key: $0, name: "") } ?? []
    }
}

/// What an idea can be made with: the fillings of a staple.
enum MealVariants {
    static func encode(_ variants: [String]) -> String { MealJSON.encode(variants) }
    static func decode(_ text: String) -> [String] { MealJSON.decode([String].self, text) ?? [] }
}

private enum MealJSON {
    static func encode(_ values: [some Encodable]) -> String {
        guard !values.isEmpty else { return "" }
        let encoder = JSONEncoder()
        // The same list is always the same text, so an unchanged one saves nothing.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(values)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    static func decode<Value: Decodable>(_ type: Value.Type, _ text: String) -> Value? {
        text.isEmpty ? nil : try? JSONDecoder().decode(type, from: Data(text.utf8))
    }
}

enum MealText {
    /// Without the spaces and line breaks around it; nil when nothing's left.
    static func trimmed(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// For telling whether two titles are the same meal: no case, no accents,
    /// single spaces.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// With no spaces at all: "Flat bread" and "flatbread" are one idea.
    static func squeezed(_ text: String) -> String {
        folded(text).filter { !$0.isWhitespace }
    }

    /// "Mia", "Mia & Leo", "Mia, Leo & Nora".
    static func list(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " & " + last
    }
}
