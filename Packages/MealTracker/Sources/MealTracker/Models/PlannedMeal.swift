import Core
import Foundation

/// One meal as the screens read it: plain values, so a row still on screen
/// for a moment after a partner deletes its meal has nothing left to crash on.
struct PlannedMeal: Identifiable, Equatable, Sendable {
    /// `SharedMealEntry.uri`.
    let id: String
    var day: MealDay
    var slot: MealSlot
    var title = ""
    var state = MealState.planned
    /// Empty for everyone no other meal in the slot names.
    var eaters: [MealEater] = []
    var notes = ""
    var sortOrder = 0.0
    var createdAt = Date.distantPast
    /// Which of a day's extras it's in; see `MealSlotRef.key`.
    var slotKey = ""
    /// What that extra is called.
    var slotName = ""
    /// When it's eaten, when that isn't the household's usual time.
    var time: Int?
    var prep: [PrepStep] = []

    var ref: MealSlotRef { MealSlotRef(day: day, slot: slot, key: slotKey) }

    static func isOrdered(_ lhs: PlannedMeal, before rhs: PlannedMeal) -> Bool {
        (lhs.sortOrder, lhs.createdAt, lhs.id) < (rhs.sortOrder, rhs.createdAt, rhs.id)
    }
}

extension PlannedMeal {
    /// Nil for a meal whose day can't be read.
    init?(_ entry: SharedMealEntry) {
        guard !entry.isGone, let day = entry.day else { return nil }
        self.init(
            id: entry.uri,
            day: day,
            slot: entry.slot,
            title: MealText.trimmed(entry.title) ?? "",
            state: entry.state,
            eaters: entry.eaters,
            notes: entry.notes,
            sortOrder: entry.sortOrder,
            createdAt: entry.createdAt,
            slotKey: entry.ref?.key ?? "",
            slotName: MealText.trimmed(entry.slotName) ?? "",
            time: entry.time,
            prep: entry.prep
        )
    }
}

/// Someone in the household, as a value.
struct MealPerson: Identifiable, Equatable, Sendable {
    /// `SharedMealPerson.uri`.
    let id: String
    let key: String
    var name: String
    var sortOrder = 0.0
    var createdAt = Date.distantPast
    /// The planner they're in, by its URI.
    var plannerID = ""

    var eater: MealEater { MealEater(key: key, name: name) }
}

extension MealPerson {
    init?(_ person: SharedMealPerson) {
        guard !person.isGone else { return nil }
        self.init(
            id: person.uri,
            key: person.personKey,
            name: MealText.trimmed(person.name) ?? "Someone",
            sortOrder: person.sortOrder,
            createdAt: person.createdAt,
            plannerID: person.planner?.uri ?? ""
        )
    }
}

/// Everyone in the household, in the order they were put in.
struct MealRoster: Equatable, Sendable {
    let people: [MealPerson]
    private let positions: [String: Int]

    init(_ people: [MealPerson] = []) {
        self.people = people.sorted { ($0.sortOrder, $0.createdAt, $0.id) < ($1.sortOrder, $1.createdAt, $1.id) }
        positions = Dictionary(self.people.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func position(of eater: MealEater) -> Int? { positions[eater.key] }

    /// Who a meal is for, by what they're called now, in the household's order.
    ///
    /// Someone who has been taken off is left out while anybody else remains.
    /// A meal that was only ever theirs keeps the name they had: left out of
    /// that one it would read as everyone's.
    func names(for eaters: [MealEater]) -> [String] {
        let current = eaters.compactMap { position(of: $0) }
        guard current.isEmpty else { return Set(current).sorted().map { people[$0].name } }
        return eaters.isEmpty ? [] : [MealText.list(eaters.map { MealText.trimmed($0.name) ?? "Someone" })]
    }

    /// Whether these are all the people of one household's plan. Names from a
    /// second planner don't count against it.
    func isEveryone(_ eaters: [MealEater]) -> Bool {
        let keys = Set(eaters.map(\.key))
        let planners = Dictionary(grouping: people, by: \.plannerID).values
        return planners.contains { Set($0.map(\.key)).isSubset(of: keys) }
    }
}
