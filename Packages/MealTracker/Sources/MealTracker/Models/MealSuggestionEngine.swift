import Core
import Foundation

/// A meal that would suit a slot, and the plain facts that say why.
struct MealCandidate: Identifiable, Equatable, Sendable {
    /// `MealDish.key`: one dish, whatever it's made with.
    let id: String
    let title: String
    let dish: MealDish
    /// Every one of them true. All the model is told, and all it may repeat.
    let facts: [String]
    /// The facts worth showing, as one line.
    let reason: String
    /// How many of the days looked at it was had on.
    let timesHad: Int
    let isIdea: Bool
    let category: String
    /// Nobody has ever had it, as far as the plan knows.
    var isNew = false
    /// The steps of the idea it is, which come along when it's planned.
    var prep: [PrepStep] = []

    static func == (lhs: MealCandidate, rhs: MealCandidate) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.facts == rhs.facts && lhs.reason == rhs.reason
    }
}

/// An open meal and what could go in it.
struct MealOpenSlot: Identifiable, Equatable, Sendable {
    let ref: MealSlotRef
    /// Best first, each a different dish. Empty when everything there is has
    /// been had too lately.
    let candidates: [MealCandidate]
    /// What the engine would put here, so that no two slots repeat.
    let pick: MealCandidate?
    /// "Not at home on 3 of the last 4 Saturdays": proposed, but not ticked.
    let awayNote: String?
    /// "Mia had something different on 3 of the last 4 Mondays".
    let differentNote: String?

    var id: String { ref.id }
}

/// Works out a week's open lunches and dinners from the four weeks before and
/// the household's ideas. Breakfasts too, for a household that plans them, and
/// only from what it has for breakfast. Extras never: there's no such thing as
/// an empty one.
///
/// Plain rules, the same answer every time, and everything it says is counted
/// here: Apple Intelligence only chooses among these candidates and words the
/// reason (`MealSuggestionBrief`), and without it this is the whole feature.
struct MealSuggestionEngine: Sendable {
    /// How far back it looks.
    static let weeks = 4
    /// A dish had or planned this many days either side is left out.
    static let gap = 5
    /// The same for breakfast, where the same thing twice a week is usual.
    static let breakfastGap = 1

    private struct Had: Sendable {
        let day: MealDay
        let slot: MealSlot
        let dish: MealDish
        let title: String
    }

    /// Meals by what's on the plate, so that a dish looks at the few that have
    /// it and not at years of them.
    private struct Log {
        private let all: [Had]
        private let byPart: [String: [Int]]

        init(_ all: [Had]) {
            self.all = all
            byPart = all.indices.reduce(into: [:]) { byPart, index in
                for part in all[index].dish.parts { byPart[part, default: []].append(index) }
            }
        }

        /// In the order they were given.
        func days(of dish: MealDish) -> [Had] {
            guard let part = dish.parts.first else { return [] }
            return (byPart[part] ?? []).map { all[$0] }.filter { dish.isPart(of: $0.dish) }
        }
    }

    let week: MealWeek
    let today: MealDay
    let open: [MealSlotRef]
    /// How many of those weeks have a meal in them.
    let weeksUsed: Int
    let hasIdeas: Bool

    /// The 28 days up to here are what's learned from. Not the week itself,
    /// nor days still to come: planned isn't had.
    private let end: MealDay
    /// From the oldest week with anything in it: "the last 2 Tuesdays" for
    /// someone who started two weeks ago, not "the last 4".
    private let span: Int
    private let had: [Had]
    /// In those days.
    private let recent: [Had]
    /// By anyone, in the week or near enough to it to be too soon. Fish on
    /// Monday for Mia alone is still fish on Monday.
    private let nearby: [Had]
    private let slots: [MealSlotPlan]
    private let roster: MealRoster
    private let pool: [Dish]

    /// Everything there is to choose from, for asking which of it suits a wish.
    var choices: [(id: MealCandidate.ID, title: String, category: String)] {
        pool.map { ($0.dish.key, $0.title, $0.idea?.category ?? "") }
    }

    /// A dish and what's known of it whatever the slot.
    private struct Dish: Sendable {
        let dish: MealDish
        let title: String
        /// What to call it in a fact, when the title names a variation that
        /// the fact isn't about.
        let subject: String?
        let idea: MealIdea?
        let order: Int
        let days: [Had]
        /// By anyone, as the Ideas list says it.
        let last: MealDay?
        let isPlannedAgain: Bool
        /// How much of the time it was had at each: 1 for always. Nil for
        /// unknown.
        let shares: [MealSlot: Double]?
    }

    init(meals: [PlannedMeal], ideas: [MealIdea], roster: MealRoster, week: MealWeek, today: MealDay) {
        self.week = week
        self.today = today
        self.roster = roster
        hasIdeas = !ideas.isEmpty
        open = Self.openSlots(in: week, meals: meals, ideas: ideas, roster: roster, today: today)
        let end = min(week.start, today)
        self.end = end

        let slots = Dictionary(grouping: meals.filter { $0.slot != .extra }, by: \.ref)
            .map { MealSlotPlan($0.key, meals: $0.value, roster: roster) }
        // The same few titles, over and over.
        var dishes: [String: MealDish] = [:]
        func dish(_ title: String) -> MealDish {
            if let known = dishes[title] { return known }
            let dish = MealDish(title)
            dishes[title] = dish
            return dish
        }
        // What most of them had: someone's exception isn't the household's.
        let all = slots.flatMap { plan in
            plan.lines.filter { $0.isForTheRest && $0.isPlanned }.map {
                Had(day: plan.day, slot: plan.slot, dish: dish($0.title), title: $0.title)
            }
        }
        .sorted { ($0.day, $0.slot.order, $0.title) < ($1.day, $1.slot.order, $1.title) }
        let start = end.adding(days: -7 * Self.weeks)
        had = all.filter { $0.day < today }
        recent = had.filter { $0.day >= start && $0.day < end }
        self.slots = slots.filter { $0.day >= start && $0.day < end }
        let used = Set(recent.map { ($0.day.days(until: end) - 1) / 7 })
        weeksUsed = used.count
        span = (used.max() ?? -1) + 1
        let everyones = meals.filter { $0.state == .planned }
            .map { Had(day: $0.day, slot: $0.slot, dish: dish($0.title), title: $0.title) }
        let near = week.start.adding(days: -Self.gap)...week.start.adding(days: 6 + Self.gap)
        nearby = everyones.filter { near.contains($0.day) }
        pool = Self.pool(had: had, recent: recent, planned: all, everyones: everyones, ideas: ideas, today: today)
    }

    /// The slots from today on with nothing decided, in order. A breakfast is
    /// only open to a household that has planned one or keeps ideas for them:
    /// to the rest, seven empty ones a week aren't seven things left to do.
    static func openSlots(in week: MealWeek, meals: [PlannedMeal], ideas: [MealIdea] = [], roster: MealRoster, today: MealDay) -> [MealSlotRef] {
        let hasBreakfast = plansBreakfast(meals: meals, ideas: ideas)
        return MealBoard(meals, week: week, roster: roster, today: today).days
            .filter { !$0.isPast }.flatMap(\.daily)
            .filter { $0.isOpen && ($0.slot != .breakfast || hasBreakfast) }.map(\.ref)
    }

    static func plansBreakfast(meals: [PlannedMeal], ideas: [MealIdea]) -> Bool {
        meals.contains { $0.slot == .breakfast && $0.state == .planned } || ideas.contains(where: \.isBreakfast)
    }

    /// Nothing to go by at all.
    var hasNothing: Bool { pool.isEmpty }

    /// "From your last 4 weeks and your ideas".
    var basis: String {
        let past: String? = switch weeksUsed {
        case 0: nil
        case Self.weeks: "your last \(Self.weeks) weeks"
        case 1: "1 week of your meals"
        default: "\(weeksUsed) weeks of your meals"
        }
        let sources = [past, hasIdeas ? "your ideas" : nil].compactMap { $0 }
        return sources.isEmpty ? "" : "From \(sources.joined(separator: " and "))."
    }

    // MARK: - The week

    /// - Parameters:
    ///   - seen: how often each dish has been proposed already, so Suggest
    ///     Again has something else to say.
    ///   - chosen: slots somebody has picked for, which are left alone.
    ///   - wanted: the dishes that suit what was asked for, which go first.
    func suggest(
        seen: [MealCandidate.ID: Int] = [:],
        chosen: [MealSlotRef: MealCandidate] = [:],
        wanted: Set<MealCandidate.ID> = []
    ) -> [MealOpenSlot] {
        struct Scored { let candidate: MealCandidate; let score: Double }
        let ranked = open.map { ref -> [Scored] in
            var scored: [(order: Int, item: Scored)] = []
            for (order, dish) in pool.enumerated() where !isTooSoon(dish.dish, for: ref) && suits(dish, ref.slot) {
                let score = score(dish, for: ref) - 4 * Double(seen[dish.dish.key] ?? 0) + (wanted.contains(dish.dish.key) ? 10 : 0)
                scored.append((order, Scored(candidate: candidate(dish, for: ref), score: score)))
            }
            scored.sort { $0.item.score == $1.item.score ? $0.order < $1.order : $0.item.score > $1.item.score }
            var kept: [Scored] = []
            for (_, item) in scored where !kept.contains(where: { $0.candidate.dish.repeats(item.candidate.dish) }) { kept.append(item) }
            return kept
        }
        let aways = open.map(awayNote)

        var picks: [Int: MealCandidate] = [:]
        for (index, ref) in open.enumerated() { picks[index] = chosen[ref] }
        /// The best of what's left for any of the slots, until there's none:
        /// taken in order, Monday got the meal they have every Thursday.
        func fill(_ indices: [Int]) {
            var left = Set(indices.filter { picks[$0] == nil })
            while !left.isEmpty {
                // About one idea they haven't had lately to every two they have.
                let fresh = picks.values.count { $0.timesHad == 0 }
                let isShort = fresh * 2 < picks.count - fresh
                let isLong = fresh * 2 > picks.count - fresh + 1
                var best: (index: Int, candidate: MealCandidate, score: Double)?
                for index in left.sorted() {
                    for item in ranked[index] where !picks.values.contains(where: { $0.dish.repeats(item.candidate.dish) }) {
                        let score = item.score + (item.candidate.timesHad > 0 ? 0 : isShort ? 2 : isLong ? -2 : 0)
                        if score > best?.score ?? -.infinity { best = (index, item.candidate, score) }
                    }
                }
                guard let best else { return }
                picks[best.index] = best.candidate
                left.remove(best.index)
            }
        }
        fill(open.indices.filter { aways[$0] == nil })
        // Last, so they don't take a meal from a night that's at home.
        fill(Array(open.indices))

        // A breakfast with nothing to put in it isn't worth a line saying so.
        return open.indices.filter { open[$0].slot != .breakfast || picks[$0] != nil }.map { index in
            MealOpenSlot(
                ref: open[index],
                candidates: ranked[index].map(\.candidate),
                pick: picks[index],
                awayNote: aways[index],
                differentNote: differentNote(open[index])
            )
        }
    }

    // MARK: - One dish in one slot

    /// Had or planned within a few days of it, or anywhere in the week.
    private func isTooSoon(_ dish: MealDish, for ref: MealSlotRef) -> Bool {
        let gap = ref.slot == .breakfast ? Self.breakfastGap : Self.gap
        return nearby.contains { (week.contains($0.day) || abs($0.day.days(until: ref.day)) <= gap) && $0.dish.repeats(dish) }
    }

    /// Breakfast is only ever something they have for breakfast. The other way
    /// round it only counts against a dish (`score`).
    private func suits(_ dish: Dish, _ slot: MealSlot) -> Bool {
        slot != .breakfast || dish.shares?[.breakfast] ?? 0 > 0
    }

    /// On how many of the last few of that weekday it was had at that meal.
    private func weekdayHits(_ dish: Dish, _ ref: MealSlotRef) -> Int {
        Set(dish.days.filter { $0.slot == ref.slot && $0.day.weekday == ref.day.weekday }.map(\.day)).count
    }

    private func score(_ dish: Dish, for ref: MealSlotRef) -> Double {
        var score = 0.0
        let hits = weekdayHits(dish, ref)
        if hits > 1 { score += 2 + 4 * Double(hits) / Double(span) } else if hits == 1 { score += 0.5 }
        score += 0.5 * Double(min(dish.days.count, 4))
        // Pancakes for dinner, when they've only ever been lunch.
        if let shares = dish.shares {
            let fit = shares[ref.slot] ?? 0
            score += fit == 0 ? -4 : 2 * fit
        }
        // Longer ago is better, and an idea never had counts as long ago.
        let days = min(dish.last.map { $0.days(until: today) } ?? 28, 28)
        score += 2 * Double(days) / 28
        if dish.idea != nil { score += 0.5 }
        return score
    }

    private func candidate(_ dish: Dish, for ref: MealSlotRef) -> MealCandidate {
        let subject = dish.subject.map { " \($0)" } ?? ""
        let times = Set(dish.days.map { $0.day }).count
        let hits = weekdayHits(dish, ref)
        let pattern = hits > 1
            ? "Had\(subject) for \(ref.slot.rawValue) on \(hits) of the last \(span) \(Self.weekdays[ref.day.weekday - 1])"
            : nil
        let often = times > 1 ? "Had\(subject) \(times == 2 ? "twice" : "\(times) times") in the last \(span == 1 ? "week" : "\(span) weeks")" : nil
        let since = dish.isPlannedAgain ? nil : Self.since(dish, today: today)
        let idea = dish.idea == nil ? nil : "From your ideas"
        let ideaReason = idea.map { [$0, since.map { $0.prefix(1).lowercased() + $0.dropFirst() }].compactMap { $0 }.joined(separator: ", ") }
        return MealCandidate(
            id: dish.dish.key,
            title: dish.title,
            dish: dish.dish,
            facts: [pattern, often, since, idea].compactMap { $0 },
            reason: pattern ?? (times == 0 ? ideaReason : nil) ?? often ?? since ?? ideaReason ?? "From your last few weeks",
            timesHad: times,
            isIdea: dish.idea != nil,
            category: dish.idea?.category ?? "",
            isNew: dish.last == nil,
            prep: dish.idea?.prep ?? []
        )
    }

    /// "Not had for 3 weeks", "Last had 8 days ago", "Not had yet".
    private static func since(_ dish: Dish, today: MealDay) -> String {
        guard let last = dish.last else { return "Not had yet" }
        let days = last.days(until: today)
        if days >= 14 {
            return dish.subject.map { "No \($0) for \(days / 7) weeks" } ?? "Not had for \(days / 7) weeks"
        }
        let subject = dish.subject.map { " \($0)" } ?? ""
        return days == 1 ? "Last had\(subject) yesterday" : "Last had\(subject) \(days) days ago"
    }

    /// In English like the sentences they're in.
    static let weekdays = ["Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays"]

    // MARK: - What's usual

    private func usual(_ ref: MealSlotRef, _ isHit: (MealSlotPlan) -> Bool) -> String? {
        let hits = slots.count { $0.slot == ref.slot && $0.day.weekday == ref.day.weekday && isHit($0) }
        // Twice at least: once is an evening out.
        guard hits > 1, hits * 2 > span else { return nil }
        return "\(hits) of the last \(span) \(Self.weekdays[ref.day.weekday - 1])"
    }

    private func awayNote(_ ref: MealSlotRef) -> String? {
        usual(ref) { plan in
            let rest = plan.lines.filter(\.isForTheRest)
            return !rest.isEmpty && rest.allSatisfy { $0.state == .notNeeded }
        }.map { "Not at home on \($0)" }
    }

    private func differentNote(_ ref: MealSlotRef) -> String? {
        // Everyone it's true of, the ones it's as true of together.
        var groups: [(count: String, names: [String])] = []
        for person in roster.people {
            let count = usual(ref) { plan in
                plan.lines.contains { !$0.isForTheRest && $0.isPlanned && $0.label != nil }
                    && plan.meals.contains { $0.state == .planned && $0.eaters.contains { $0.key == person.key } }
            }
            guard let count else { continue }
            if let index = groups.firstIndex(where: { $0.count == count }) {
                groups[index].names.append(person.name)
            } else {
                groups.append((count, [person.name]))
            }
        }
        guard !groups.isEmpty else { return nil }
        return groups.enumerated().map { index, group in
            "\(MealText.list(group.names))\(index == 0 ? " had something different" : "") on \(group.count)"
        }.joined(separator: ", ")
    }

    // MARK: - Everything there is to choose from

    private static func pool(had: [Had], recent: [Had], planned: [Had], everyones: [Had], ideas: [MealIdea], today: MealDay) -> [Dish] {
        let (hadLog, recentLog, plannedLog, everyonesLog) = (Log(had), Log(recent), Log(planned), Log(everyones))
        func shares(_ days: [Had]) -> [MealSlot: Double]? {
            days.isEmpty ? nil : Dictionary(grouping: days, by: \.slot).mapValues { Double($0.count) / Double(days.count) }
        }
        func dish(_ dish: MealDish, title: String, subject: String? = nil, idea: MealIdea?, order: Int, share: [MealSlot: Double]? = nil) -> Dish {
            let (days, anyones) = (hadLog.days(of: dish), everyonesLog.days(of: dish))
            return Dish(
                dish: dish,
                title: title,
                subject: subject,
                idea: idea,
                order: order,
                days: recentLog.days(of: dish),
                last: anyones.filter { $0.day < today }.map(\.day).max(),
                isPlannedAgain: anyones.contains { $0.day >= today },
                shares: shares(days) ?? share
            )
        }

        var found: [Dish] = []
        var keys: Set<String> = []
        // What the ideas under each heading have been had for, for the ones
        // never had: Waffles are filed with Pancakes, which are always lunch.
        var siblings: [String: [Had]] = [:]
        for idea in ideas where !idea.category.isEmpty {
            siblings[MealText.folded(idea.category), default: []] += hadLog.days(of: MealDish(idea.title))
        }
        for idea in ideas.sorted(by: MealIdea.isOrdered) {
            let plate = MealDish(idea.title)
            guard !plate.parts.isEmpty, keys.insert(plate.key).inserted else { continue }
            let days = plannedLog.days(of: plate)
            // Garlic Bread is only ever beside something.
            if !days.isEmpty, days.allSatisfy({ $0.dish.main != plate.main }) { continue }
            let variant = variant(of: idea, in: days)
            found.append(dish(
                plate,
                title: MealTitle.joined(idea.title, variant),
                subject: variant == nil ? nil : idea.title,
                idea: idea,
                order: found.count,
                share: idea.isBreakfast ? [.breakfast: 1] : siblings[MealText.folded(idea.category)].flatMap(shares)
            ))
        }
        for meal in recent.reversed() where keys.insert(meal.dish.key).inserted {
            found.append(dish(meal.dish, title: meal.title, subject: plain(meal.title), idea: nil, order: found.count))
        }
        return found
    }

    /// Of an idea that's made different ways, the one had longest ago. None
    /// for a household that last wrote it down without saying which.
    private static func variant(of idea: MealIdea, in days: [Had]) -> String? {
        if let last = days.last, last.dish.variants.isEmpty { return nil }
        let used = idea.variants.map { variant in
            days.last { $0.dish.variants.contains(MealText.folded(variant)) }?.day
        }
        return zip(idea.variants, used).enumerated().min { lhs, rhs in
            switch (lhs.element.1, rhs.element.1) {
            case (nil, nil): lhs.offset < rhs.offset
            case (nil, _): true
            case (_, nil): false
            case (let left?, let right?): left == right ? lhs.offset < rhs.offset : left < right
            }
        }?.element.0
    }

    /// The title without its brackets, when it has some: what was counted.
    private static func plain(_ title: String) -> String? {
        guard title.contains("(") else { return nil }
        var depth = 0
        let text = title.filter { character in
            if character == "(" { depth += 1 }
            defer { if character == ")" { depth = max(0, depth - 1) } }
            return depth == 0
        }
        return MealText.trimmed(text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
    }
}

extension MealSlotPlan {
    /// Whether it's still to be decided: nothing in it, or "Not decided" for
    /// everyone no one else's meal names.
    var isOpen: Bool {
        let rest = meals.filter(\.eaters.isEmpty)
        return meals.isEmpty || (!rest.isEmpty && rest.allSatisfy { $0.state == .undecided })
    }
}
