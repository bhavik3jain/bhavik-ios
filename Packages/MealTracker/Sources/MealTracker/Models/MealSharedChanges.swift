import Core
import CoreData
import Foundation

public extension MealTrackerModule {
    /// Meals' wording for Core's shared-change notifications — see
    /// `SharedChangeNotifier`, which `BhavikApp` hands this to. The root is
    /// always the planner. Never the notes.
    static func describeSharedChange(_ object: NSManagedObject, _ change: SharedObjectChange) -> SharedChangeDescription? {
        describeSharedChange(object, change, asOf: .now, calendar: .current, locale: .current)
    }

    internal static func describeSharedChange(
        _ object: NSManagedObject,
        _ change: SharedObjectChange,
        asOf now: Date,
        calendar: Calendar,
        locale: Locale
    ) -> SharedChangeDescription? {
        let properties = change.updatedProperties
        switch object {
        case let planner as SharedMealPlanner:
            // It changes whenever a meal, person or idea is added or deleted,
            // which would make one planned dinner into two changes.
            if change.kind == .updated, !properties.isEmpty, properties.isSubset(of: ["people", "entries", "ideas"]) { return nil }
            return description(planner, change.kind == .inserted ? "shared \(plannerName(planner))" : "updated \(plannerName(planner))")

        case let entry as SharedMealEntry:
            guard let planner = entry.planner, let day = entry.day else { return nil }
            let slot = "\(dayName(day, asOf: now, calendar: calendar, locale: locale)) \(entry.slot.title.lowercased())"
            if change.kind == .updated {
                if isOnlyOrder(properties) { return nil }
                if properties == ["notes"] { return description(planner, "edited the notes for \(slot)") }
                if properties.contains("eatersEncoded"), !properties.contains("title"), !properties.contains("stateRaw") {
                    return description(planner, "changed who's having what for \(slot)")
                }
            }
            if change.kind == .deleted { return description(planner, "cleared \(slot)") }
            let names = MealRoster((planner.people ?? []).compactMap(MealPerson.init)).names(for: entry.eaters)
            let who = names.isEmpty ? "" : " for \(MealText.list(names))"
            switch entry.state {
            case .planned:
                let title = "\"\(entry.title)\""
                return description(planner, change.kind == .inserted ? "planned \(title) for \(slot)\(names.isEmpty ? "" : " (\(MealText.list(names)))")" : "changed \(slot)\(who) to \(title)")
            case .notNeeded: return description(planner, "marked \(slot) as not at home\(who)")
            case .undecided: return description(planner, "left \(slot) undecided\(who)")
            }

        case let idea as SharedMealIdea:
            guard let planner = idea.planner, !isOnlyOrder(properties, in: change) else { return nil }
            let title = "\"\(MealText.trimmed(idea.title) ?? "an idea")\""
            return switch change.kind {
            case .inserted: description(planner, "added \(title) to Ideas")
            case .updated: description(planner, "edited \(title) in Ideas")
            case .deleted: description(planner, "deleted \(title) from Ideas")
            }

        case let person as SharedMealPerson:
            guard let planner = person.planner, !isOnlyOrder(properties, in: change) else { return nil }
            let name = MealText.trimmed(person.name) ?? "someone"
            return switch change.kind {
            case .inserted: description(planner, "added \(name) to the household")
            case .updated: description(planner, "renamed someone to \(name)")
            case .deleted: description(planner, "removed \(name) from the household")
            }

        default:
            return nil
        }
    }

    /// Putting things in order isn't news.
    private static func isOnlyOrder(_ properties: Set<String>) -> Bool {
        !properties.isEmpty && properties.isSubset(of: ["sortOrder", "planner"])
    }

    private static func isOnlyOrder(_ properties: Set<String>, in change: SharedObjectChange) -> Bool {
        change.kind == .updated && isOnlyOrder(properties)
    }

    /// "Monday" for one in the next week, else "Mon 4 Jan". Never "today": a
    /// notification can be read the day after.
    private static func dayName(_ day: MealDay, asOf now: Date, calendar: Calendar, locale: Locale) -> String {
        let today = MealDay(now, in: calendar)
        return day >= today && day < today.adding(days: 7)
            ? MealDayText.weekday(day, calendar: calendar, locale: locale)
            : MealDayText.short(day, calendar: calendar, locale: locale)
    }

    private static func description(_ planner: SharedMealPlanner, _ action: String) -> SharedChangeDescription {
        SharedChangeDescription(rootID: planner.objectID, rootTitle: plannerName(planner), action: action)
    }

    private static func plannerName(_ planner: SharedMealPlanner) -> String {
        MealText.trimmed(planner.name) ?? SharedMealPlanner.defaultName
    }
}
