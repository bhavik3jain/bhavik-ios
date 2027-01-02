import Foundation

/// One meal of a day as it's read: a line for everyone, or a line for each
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

    let ref: MealSlotRef
    let meals: [PlannedMeal]
    let lines: [Line]
    /// What an extra is called, "" when nobody has said.
    let name: String
    /// When it is, if that's not the household's usual time for it.
    let time: Int?

    var id: String { ref.id }
    var day: MealDay { ref.day }
    var slot: MealSlot { ref.slot }
    /// "Dinner", "Afternoon snack".
    var title: String { ref.slot == .extra && !name.isEmpty ? name : ref.slot.title }
    /// The same inside a sentence, a name as it was typed.
    var titleInSentence: String { ref.slot == .extra && !name.isEmpty ? name : ref.slot.title.lowercased() }
    func minute(in times: MealTimes) -> Int? { time ?? times.minute(of: slot) }
    var isEmpty: Bool { lines.isEmpty }
    var hasPlannedMeal: Bool { lines.contains(where: \.isPlanned) }

    /// `meals` can hold other slots' too; they're left out.
    init(day: MealDay, slot: MealSlot, meals: [PlannedMeal], roster: MealRoster) {
        self.init(MealSlotRef(day: day, slot: slot), meals: meals, roster: roster)
    }

    init(_ ref: MealSlotRef, meals: [PlannedMeal], roster: MealRoster) {
        self.ref = ref
        let mine = meals.filter { $0.ref == ref }
        // Whoever comes first in the household goes first.
        func place(_ meal: PlannedMeal) -> Int { meal.eaters.compactMap { roster.position(of: $0) }.min() ?? .max }
        let exceptions = mine.filter { !$0.eaters.isEmpty }.sorted { (lhs: PlannedMeal, rhs: PlannedMeal) -> Bool in
            let (left, right) = (place(lhs), place(rhs))
            return left == right ? PlannedMeal.isOrdered(lhs, before: rhs) : left < right
        }
        let rest = mine.filter(\.eaters.isEmpty).sorted(by: PlannedMeal.isOrdered)
        self.meals = exceptions + rest
        // Each of its meals has them, and two devices can have changed
        // different ones: the first in the order they were planned says it.
        let planned = mine.sorted(by: PlannedMeal.isOrdered)
        name = planned.lazy.map(\.slotName).first { !$0.isEmpty } ?? ""
        time = planned.lazy.compactMap(\.time).first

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
    /// Which extra, since a day can have several: each gets a name of its own
    /// when it's added. Empty for the day's three, and only for them.
    var key = ""
    var id: String { "\(day.key).\(slot.rawValue)" + (key.isEmpty ? "" : ".\(key)") }

    /// A new extra on `day`.
    static func extra(on day: MealDay) -> MealSlotRef { MealSlotRef(day: day, slot: .extra, key: UUID().uuidString) }
}

/// One week, day by day.
struct MealBoard: Equatable {
    struct Day: Identifiable, Equatable {
        let day: MealDay
        let isToday: Bool
        let isPast: Bool
        /// Breakfast, lunch and dinner, with or without a meal in them.
        let daily: [MealSlotPlan]
        /// The ones beside those, in the order of the day.
        let extras: [MealSlotPlan]
        /// Everything in the order it's eaten: an extra with a time goes
        /// before the first meal that's later, and one without goes last.
        let slots: [MealSlotPlan]

        var id: MealDay { day }
        var breakfast: MealSlotPlan { daily[0] }
        var lunch: MealSlotPlan { daily[1] }
        var dinner: MealSlotPlan { daily[2] }

        init(day: MealDay, today: MealDay, meals: [PlannedMeal], roster: MealRoster, times: MealTimes) {
            self.day = day
            isToday = day == today
            isPast = day < today
            daily = MealSlot.daily.map { MealSlotPlan(MealSlotRef(day: day, slot: $0), meals: meals, roster: roster) }
            extras = Set(meals.filter { $0.day == day && $0.slot == .extra }.map(\.ref))
                .map { MealSlotPlan($0, meals: meals, roster: roster) }
                .sorted { ($0.time ?? .max, $0.meals.first?.createdAt ?? .distantPast, $0.id) < ($1.time ?? .max, $1.meals.first?.createdAt ?? .distantPast, $1.id) }
            var slots = daily
            for extra in extras {
                let place = extra.time.flatMap { time in slots.firstIndex { $0.slot != .extra && ($0.minute(in: times) ?? .max) > time } }
                slots.insert(extra, at: place ?? slots.endIndex)
            }
            self.slots = slots
        }
    }

    let week: MealWeek
    let days: [Day]

    init(_ meals: [PlannedMeal], week: MealWeek, roster: MealRoster, today: MealDay, times: MealTimes = MealTimes()) {
        self.week = week
        let byDay = Dictionary(grouping: meals.filter { week.contains($0.day) }, by: \.day)
        days = week.days.map { Day(day: $0, today: today, meals: byDay[$0] ?? [], roster: roster, times: times) }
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
