import Core
import Foundation

/// A prep step of a planned meal, and when it's due here.
struct MealPrepTask: Identifiable, Equatable, Sendable {
    /// What a tick on it is remembered by: one for each copy of the meal two
    /// devices made, so ticking one ticks them all.
    let keys: [String]
    let step: PrepStep
    /// The meal it's for, by its `PlannedMeal.id`.
    let mealID: String
    let ref: MealSlotRef
    /// "dinner", or an extra's own name.
    let slotTitle: String
    let mealTitle: String
    /// Who has it, nil when it's for everybody.
    let eaters: String?
    let due: Date
    /// When the meal is, nil for an extra nobody gave a time.
    let mealAt: Date?

    var id: String { keys[0] }
}

/// Which prep steps are ahead, and which of them to be told about.
///
/// Every device works it out for itself from the plan they share, so nothing
/// about reminders is ever synced, and a meal moved by anybody moves them.
enum MealPrepPlanner {
    /// iOS keeps the 64 soonest notifications of the whole app and drops the
    /// rest without a word. Finance has 12 of them, TV up to 25, Recipes 8,
    /// and Meals' weekly one; with these it comes to 62, and the two left over
    /// are for what Core posts at once.
    static let maximumPending = 16
    /// How far ahead a step is on the Week screen's list.
    static let soon: TimeInterval = 24 * 3600

    /// Every step of every meal still to come, soonest first: done ones too.
    ///
    /// - Parameter covers: what Recipes' own reminders on this device already
    ///   say. Those steps are left out: see `PrepCover`.
    static func tasks(
        meals: [PlannedMeal],
        ideas: [MealIdea] = [],
        roster: MealRoster,
        times: MealTimes,
        covers: [PrepCover] = [],
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> [MealPrepTask] {
        let calendar = gregorian(calendar)
        let today = MealDay(now, in: calendar)
        let coming = Dictionary(grouping: meals.filter { $0.day >= today }, by: \.ref)
        var tasks: [MealPrepTask] = []
        for (ref, meals) in coming {
            let plan = MealSlotPlan(ref, meals: meals, roster: roster)
            let minute = plan.minute(in: times)
            let day = ref.day.date(in: calendar)
            let mealAt = minute.flatMap { ClockTime.date($0, on: day, calendar: calendar) }
            if let mealAt, mealAt <= now { continue }
            for meal in plan.meals where isEaten(meal, in: plan, roster: roster) {
                for step in meal.prep.written {
                    guard let due = step.timing.date(mealDay: day, mealMinute: minute, calendar: calendar) else { continue }
                    // Written for eight in the morning and the meal is at
                    // seven: it would only say what's too late.
                    if let mealAt, due >= mealAt { continue }
                    if isCovered(step, of: meal, ideas: ideas, by: covers) { continue }
                    let key = MealPrepTicks.key(meal: meal.id, step: step.id)
                    // Two devices can each have planned the same meal before
                    // either had synced.
                    if let index = tasks.firstIndex(where: {
                        $0.ref == ref && $0.due == due && $0.step.isSame(as: step) && MealText.folded($0.mealTitle) == MealText.folded(meal.title)
                    }) {
                        let same = tasks[index]
                        tasks[index] = MealPrepTask(
                            keys: same.keys + [key], step: same.step, mealID: same.mealID, ref: ref, slotTitle: same.slotTitle,
                            mealTitle: same.mealTitle, eaters: same.eaters == nil ? nil : plan.lines.first { $0.id == meal.id }?.label.map { label in
                                same.eaters == label ? label : "\(same.eaters ?? ""), \(label)"
                            }, due: due, mealAt: mealAt
                        )
                        continue
                    }
                    let line = plan.lines.first { $0.id == meal.id }
                    tasks.append(MealPrepTask(
                        keys: [key],
                        step: step,
                        mealID: meal.id,
                        ref: ref,
                        slotTitle: plan.titleInSentence,
                        mealTitle: meal.title,
                        eaters: line?.isForTheRest == true ? nil : line?.label,
                        due: due,
                        mealAt: mealAt
                    ))
                }
            }
        }
        return tasks.sorted { ($0.due, $0.ref.id, $0.step.title, $0.id) < ($1.due, $1.ref.id, $1.step.title, $1.id) }
    }

    /// Whether anybody is having it: not a meal for the rest when everyone has
    /// something of their own, nor one for somebody who's also down as out.
    private static func isEaten(_ meal: PlannedMeal, in plan: MealSlotPlan, roster: MealRoster) -> Bool {
        guard meal.state == .planned else { return false }
        let others = plan.meals.filter { $0.id != meal.id }
        if meal.eaters.isEmpty { return !roster.isEveryone(others.flatMap(\.eaters)) }
        let away = Set(others.filter { $0.state == .notNeeded }.flatMap(\.eaters).map(\.key))
        return meal.eaters.contains { !away.contains($0.key) }
    }

    private static func isCovered(_ step: PrepStep, of meal: PlannedMeal, ideas: [MealIdea], by covers: [PrepCover]) -> Bool {
        let covers = covers.filter { $0.year == meal.day.year && $0.month == meal.day.month && $0.day == meal.day.day && $0.covers(step) }
        guard !covers.isEmpty else { return false }
        let idea = ideas.idea(for: meal.title)
        let names = [meal.title, MealTitle(meal.title).base] + (idea.map { [$0.recipeName] } ?? [])
        return covers.contains { $0.isAbout(names: names, key: idea?.recipeKey ?? "") }
    }

    // MARK: - On the Week screen

    /// The steps to see to now: due within a day, or due already with the meal
    /// still to come.
    static func soon(_ tasks: [MealPrepTask], asOf now: Date = .now) -> [MealPrepTask] {
        tasks.filter { $0.due <= now.addingTimeInterval(soon) }
    }

    // MARK: - Notifications

    struct Alert: Equatable, Sendable {
        /// Every request's identifier starts with this, and a replan clears
        /// only those.
        static let identifierPrefix = "meals.prep."

        let identifier: String
        let title: String
        let body: String
        let date: Date
        let destination: String
    }

    /// The soonest to come that nobody has ticked off here.
    static func alerts(
        _ tasks: [MealPrepTask],
        ticked: Set<String>,
        asOf now: Date = .now,
        limit: Int = maximumPending,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> [Alert] {
        tasks.filter { $0.due > now && !$0.isTicked(in: ticked) }.prefix(limit).map { task in
            Alert(
                identifier: identifier(task),
                title: title(task, calendar: calendar, locale: locale),
                body: body(task, calendar: calendar, locale: locale),
                date: task.due,
                destination: MealDestination(mealID: task.mealID, ref: task.ref).string
            )
        }
    }

    static func identifier(_ task: MealPrepTask) -> String { Alert.identifierPrefix + task.id }

    /// "Soak the beans for Tuesday's dinner". The day by its name and not
    /// "tomorrow", which is wrong by the time it's read the next morning.
    static func title(_ task: MealPrepTask, calendar: Calendar = .current, locale: Locale = .current) -> String {
        "\(task.step.title) for \(MealDayText.weekday(task.ref.day, calendar: calendar, locale: locale))’s \(task.slotTitle)"
    }

    /// "Chilli + Rice for Mia · Tue 22 Dec at 6:30 PM".
    static func body(_ task: MealPrepTask, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let day = MealDayText.short(task.ref.day, calendar: calendar, locale: locale)
        let time = task.mealAt.map { " at \(ClockTime.text(ClockTime.minute(of: $0, calendar: calendar), calendar: calendar, locale: locale))" } ?? ""
        return "\(task.mealTitle)\(task.eaters.map { " for \($0)" } ?? "") · \(day)\(time)"
    }

    /// Days are counted as Gregorian ones whatever calendar the reader uses.
    private static func gregorian(_ calendar: Calendar) -> Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian
    }
}

extension MealPrepTask {
    func isTicked(in ticked: Set<String>) -> Bool { !ticked.isDisjoint(with: keys) }
}

extension PrepStep {
    /// Why it won't be heard for a meal at `minute`, nil when it will be.
    func problem(mealMinute minute: Int?) -> String? {
        switch timing {
        case .before where minute == nil: "Set a time for this meal to be reminded"
        case .clock(daysBefore: 0, let at) where at >= minute ?? .max: "That’s not before the meal"
        default: nil
        }
    }
}

/// Where a tapped prep reminder goes: the string Core carries to
/// `MealRootView` without reading it.
struct MealDestination: Equatable, Sendable {
    /// The meal as this device knows it, wherever it has been moved to since.
    let mealID: String
    /// Where it was, for one that has gone.
    let ref: MealSlotRef

    private static let prefix = "meals.meal:"

    init(mealID: String, ref: MealSlotRef) {
        self.mealID = mealID
        self.ref = ref
    }

    var string: String { Self.prefix + [ref.day.key, ref.slot.rawValue, ref.key, mealID].joined(separator: "|") }

    /// Nil for another tracker's.
    init?(_ string: String) {
        guard string.hasPrefix(Self.prefix) else { return nil }
        let parts = string.dropFirst(Self.prefix.count).split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4, let day = MealDay(key: parts[0]), let slot = MealSlot(rawValue: parts[1]) else { return nil }
        self.init(mealID: parts[3], ref: MealSlotRef(day: day, slot: slot, key: parts[2]))
    }

    func ref(among meals: [PlannedMeal]) -> MealSlotRef { meals.first { $0.id == mealID }?.ref ?? ref }
}
