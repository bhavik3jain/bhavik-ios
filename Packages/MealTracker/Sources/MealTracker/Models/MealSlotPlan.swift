import Foundation

/// One lunch or dinner as it's read: a line for everyone, or a line for each
/// exception and one for everyone else.
///
/// Two devices can each write a meal for everyone before either has synced.
/// Both are shown, and someone picks; deciding here would throw one away.
struct MealSlotPlan: Equatable, Identifiable, Sendable {
    struct Line: Equatable, Identifiable, Sendable {
        let id: String
        /// "Mia & Leo", "Everyone else", or nil when the slot is one meal
        /// for everybody.
        let label: String?
        let isForTheRest: Bool
        let title: String
        let state: MealState
        let notes: String

        var isPlanned: Bool { state == .planned }
        /// The meal, or what there is in place of one.
        var text: String { isPlanned ? title : state.label }
        /// "Mia: Burrito bowl".
        var sentence: String { label.map { "\($0): \(text)" } ?? text }
    }

    let day: MealDay
    let slot: MealSlot
    let meals: [PlannedMeal]
    let lines: [Line]

    var id: String { "\(day.key).\(slot.rawValue)" }
    var ref: MealSlotRef { MealSlotRef(day: day, slot: slot) }
    var isEmpty: Bool { lines.isEmpty }
    var hasPlannedMeal: Bool { lines.contains(where: \.isPlanned) }

    /// `meals` can hold other slots' too; they're left out.
    init(day: MealDay, slot: MealSlot, meals: [PlannedMeal], roster: MealRoster) {
        self.day = day
        self.slot = slot
        let mine = meals.filter { $0.day == day && $0.slot == slot }
        // Whoever comes first in the household goes first.
        func place(_ meal: PlannedMeal) -> Int { meal.eaters.compactMap { roster.position(of: $0) }.min() ?? .max }
        let exceptions = mine.filter { !$0.eaters.isEmpty }.sorted { (lhs: PlannedMeal, rhs: PlannedMeal) -> Bool in
            let (left, right) = (place(lhs), place(rhs))
            return left == right ? PlannedMeal.isOrdered(lhs, before: rhs) : left < right
        }
        let rest = mine.filter(\.eaters.isEmpty).sorted(by: PlannedMeal.isOrdered)
        self.meals = exceptions + rest

        // One meal that names the whole household is one for everybody.
        let isShared = exceptions.isEmpty || (rest.isEmpty && exceptions.count == 1 && roster.isEveryone(exceptions[0].eaters))
        lines = self.meals.map { meal in
            let isForTheRest = meal.eaters.isEmpty
            return Line(
                id: meal.id,
                label: isShared ? nil : isForTheRest ? "Everyone else" : MealText.list(roster.names(for: meal.eaters)),
                isForTheRest: isForTheRest || isShared,
                title: meal.title,
                state: meal.state,
                notes: meal.notes
            )
        }
    }

    /// The one line that speaks for the slot where there's room for one: what
    /// most of them are having.
    var headline: Line? {
        lines.first { $0.isForTheRest && $0.isPlanned } ?? lines.first(where: \.isPlanned) ?? lines.last
    }

    /// The whole slot on one line.
    var sentence: String { lines.map(\.sentence).joined(separator: " · ") }
}

/// Which slot is being edited.
struct MealSlotRef: Hashable, Identifiable, Sendable {
    let day: MealDay
    let slot: MealSlot
    var id: String { "\(day.key).\(slot.rawValue)" }
}

/// One week, day by day.
struct MealBoard: Equatable {
    struct Day: Identifiable, Equatable {
        let day: MealDay
        let isToday: Bool
        let isPast: Bool
        let lunch: MealSlotPlan
        let dinner: MealSlotPlan

        var id: MealDay { day }
        var slots: [MealSlotPlan] { [lunch, dinner] }
    }

    let week: MealWeek
    let days: [Day]

    init(_ meals: [PlannedMeal], week: MealWeek, roster: MealRoster, today: MealDay) {
        self.week = week
        let byDay = Dictionary(grouping: meals.filter { week.contains($0.day) }, by: \.day)
        days = week.days.map { day in
            let meals = byDay[day] ?? []
            return Day(
                day: day,
                isToday: day == today,
                isPast: day < today,
                lunch: MealSlotPlan(day: day, slot: .lunch, meals: meals, roster: roster),
                dinner: MealSlotPlan(day: day, slot: .dinner, meals: meals, roster: roster)
            )
        }
    }

    var slots: [MealSlotPlan] { days.flatMap(\.slots) }
    var isEmpty: Bool { slots.allSatisfy(\.isEmpty) }
}

/// Last night's dinner, which is usually today's lunch.
enum MealLeftovers {
    /// What `eaters` had the night before `ref`, or nil. Empty `eaters` means
    /// what most of the household had. Only a lunch has leftovers.
    static func title(for ref: MealSlotRef, eaters: [MealEater] = [], meals: [PlannedMeal], roster: MealRoster) -> String? {
        guard ref.slot == .lunch else { return nil }
        let dinner = MealSlotPlan(day: ref.day.adding(days: -1), slot: .dinner, meals: meals, roster: roster)
        let keys = Set(eaters.map(\.key))
        let own = keys.isEmpty ? nil : dinner.meals.first { !keys.isDisjoint(with: $0.eaters.map(\.key)) }
        if let own { return own.state == .planned ? own.title : nil }
        return dinner.lines.first { $0.isForTheRest && $0.isPlanned }?.title
    }
}
