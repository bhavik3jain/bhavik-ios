import Core
import Foundation

/// Earlier weeks, and when a meal was last had.
enum MealHistory {
    struct Week: Identifiable, Equatable {
        let week: MealWeek
        let summary: String
        var id: String { week.id }
    }

    /// Every week before `today`'s with anything in it, newest first.
    static func weeks(_ meals: [PlannedMeal], roster: MealRoster, today: MealDay) -> [Week] {
        let current = MealWeek(containing: today)
        return Dictionary(grouping: meals) { MealWeek(containing: $0.day) }
            .filter { $0.key < current }
            .sorted { $0.key > $1.key }
            .map { week, meals in
                Week(week: week, summary: summary(MealBoard(meals, week: week, roster: roster, today: today)))
            }
    }

    /// "Pasta, Tacos, Curry + Rice and 5 more": the dinners first, then the
    /// lunches, and what's the same most mornings after those. Each meal once.
    static func summary(_ board: MealBoard, limit: Int = 4) -> String {
        let slots = board.days.map(\.dinner) + board.days.map(\.lunch) + board.days.map(\.breakfast) + board.days.flatMap(\.extras)
        var seen: Set<String> = []
        let titles = slots.flatMap(\.lines).filter(\.isPlanned).map(\.title).filter { seen.insert(MealText.folded($0)).inserted }
        guard !titles.isEmpty else {
            return board.slots.flatMap(\.lines).contains { $0.state == .notNeeded } ? "Nothing at home" : "Nothing decided"
        }
        let rest = titles.count - limit
        // "and 1 more" takes the room the one would have.
        guard rest > 1 else { return titles.joined(separator: ", ") }
        return titles.prefix(limit).joined(separator: ", ") + " and \(rest) more"
    }

    /// One time a meal was had.
    struct Hit: Identifiable, Equatable {
        let id: String
        let day: MealDay
        /// "Dinner", or what an extra was called.
        let slotTitle: String
        let title: String
        /// Who had it, nil when it was for everybody.
        let label: String?
    }

    /// Every day up to today a meal with `query`'s words in it was had, newest
    /// first.
    static func search(_ query: String, in meals: [PlannedMeal], roster: MealRoster, today: MealDay) -> [Hit] {
        let words = MealText.folded(query).split(separator: " ")
        guard !words.isEmpty else { return [] }
        let refs = Set(meals.filter { meal in
            guard meal.day <= today, meal.state == .planned else { return false }
            let title = MealText.folded(meal.title)
            return words.allSatisfy { title.contains($0) }
        }.map(\.ref))
        let byDay = Dictionary(grouping: meals, by: \.day)
        return refs
            // The later of a day's first.
            .sorted { ($0.day, $0.slot.order, $0.key) > ($1.day, $1.slot.order, $1.key) }
            .flatMap { ref in
                let plan = MealSlotPlan(ref, meals: byDay[ref.day] ?? [], roster: roster)
                return plan.lines
                    .filter { line in
                        let title = MealText.folded(line.title)
                        return line.isPlanned && words.allSatisfy { title.contains($0) }
                    }
                    .map { Hit(id: $0.id, day: ref.day, slotTitle: plan.title, title: $0.title, label: $0.label) }
            }
    }
}

/// When each idea was last had and is next planned.
///
/// "Pasta + Garlic Bread" is a day they had Pasta, and "Curry + Rice
/// (Chickpea)" one they had Curry + Rice: a meal counts for an idea when it
/// has every part of it, whatever else was on the plate.
struct MealUses {
    struct Use: Equatable {
        /// The last day up to today.
        var last: MealDay?
        /// The first day after it.
        var next: MealDay?
    }

    private struct Meal {
        let parts: Set<String>
        var use: Use
    }

    private var meals: [Meal] = []
    /// Which meals have a part, so an idea looks at those few and not at years
    /// of dinners.
    private var byPart: [String: [Int]] = [:]
    let today: MealDay

    init(_ planned: [PlannedMeal], today: MealDay) {
        self.today = today
        for (title, days) in Dictionary(grouping: planned.filter { $0.state == .planned }, by: \.title) {
            let days = days.map(\.day)
            let parts = Self.parts(title).union(Self.parts(MealTitle(title).base))
            for part in parts { byPart[part, default: []].append(meals.count) }
            meals.append(Meal(parts: parts, use: Use(last: days.filter { $0 <= today }.max(), next: days.filter { $0 > today }.min())))
        }
    }

    func use(of title: String) -> Use {
        let parts = Self.parts(title)
        guard let first = parts.first else { return Use() }
        return (byPart[first] ?? []).lazy.map { meals[$0] }.filter { parts.isSubset(of: $0.parts) }.reduce(into: Use()) { use, meal in
            use.last = [use.last, meal.use.last].compactMap { $0 }.max()
            use.next = [use.next, meal.use.next].compactMap { $0 }.min()
        }
    }

    /// "Last had 3 weeks ago", with "Planned for Thu 31 Dec" after it when
    /// it's coming up.
    func caption(for title: String, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let use = use(of: title)
        var parts: [String] = []
        if let next = use.next { parts.append("Planned for \(MealDayText.short(next, calendar: calendar, locale: locale))") }
        if let last = use.last {
            parts.insert(Self.ago(last, today: today, calendar: calendar, locale: locale), at: 0)
        }
        return parts.isEmpty ? "Not had yet" : parts.joined(separator: " · ")
    }

    static func ago(_ day: MealDay, today: MealDay, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let days = day.days(until: today)
        return switch days {
        case ...0: "Planned for today"
        case 1: "Last had yesterday"
        case ..<14: "Last had \(days) days ago"
        case ..<60: "Last had \(days / 7) weeks ago"
        default: "Last had \(MealDayText.full(day, calendar: calendar, locale: locale))"
        }
    }

    /// "Curry + Rice" is curry and rice.
    private static func parts(_ title: String) -> Set<String> {
        Set(title.split { "+&,".contains($0) }.map { MealText.folded(String($0)) }.filter { !$0.isEmpty })
    }
}

/// "Curry + Rice (Chickpea)": an idea's title with one of its variants.
struct MealTitle: Equatable {
    /// "Curry + Rice".
    let base: String
    /// "Chickpea".
    let variant: String?

    init(_ title: String) {
        let title = MealText.trimmed(title) ?? ""
        guard title.hasSuffix(")"), let open = title.lastIndex(of: "("),
              let base = MealText.trimmed(String(title[..<open])),
              let variant = MealText.trimmed(String(title[title.index(after: open)...].dropLast()))
        else {
            (base, variant) = (title, nil)
            return
        }
        (self.base, self.variant) = (base, variant)
    }

    static func joined(_ base: String, _ variant: String?) -> String {
        variant.map { "\(base) (\($0))" } ?? base
    }
}
