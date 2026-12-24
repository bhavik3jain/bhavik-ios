import Core
import CoreData
import Foundation

public extension TodoTrackerModule {
    /// To-Do's wording for Core's shared-change notifications — see
    /// `SharedChangeNotifier`, which `BhavikApp` hands this to. The root is
    /// always the list. The title only, never the notes.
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
        switch object {
        case let list as SharedTodoList:
            // It changes whenever a to-do is added or deleted, which would make
            // "added "Buy stamps"" into "made 2 changes to To-Do".
            if change.kind == .updated, !change.updatedProperties.isEmpty,
               change.updatedProperties.isSubset(of: ["items"]) { return nil }
            return description(list, change.kind == .inserted ? "shared \(listName(list))" : "updated \(listName(list))")

        case let item as SharedTodoItem:
            guard let list = item.list else { return nil }
            let title = "\"\(named(item.title, fallback: "a to-do"))\""
            let place = item.day.map { dayName($0, asOf: now, calendar: calendar, locale: locale) } ?? "At Some Point"
            switch change.kind {
            case .inserted:
                return description(list, "added \(title) to \(place)")
            case .deleted:
                return description(list, "deleted \(title)")
            case .updated:
                let properties = change.updatedProperties
                // Putting a day in order isn't news.
                if !properties.isEmpty, properties.isSubset(of: ["sortOrder", "list"]) { return nil }
                if properties.contains("completedAt") {
                    return description(list, "\(item.isDone ? "checked off" : "unchecked") \(title)")
                }
                if properties.contains("dayKey") { return description(list, "moved \(title) to \(place)") }
                return description(list, "edited \(title)")
            }

        default:
            return nil
        }
    }

    /// "Monday" for one in the next week, else "Mon 4 Jan". Never "today": a
    /// notification can be read the day after.
    private static func dayName(_ day: TodoDay, asOf now: Date, calendar: Calendar, locale: Locale) -> String {
        let today = TodoDay(now, in: calendar)
        return day >= today && day < today.adding(days: 7)
            ? TodoDayText.weekday(day, calendar: calendar, locale: locale)
            : TodoDayText.short(day, calendar: calendar, locale: locale)
    }

    private static func description(_ list: SharedTodoList, _ action: String) -> SharedChangeDescription {
        SharedChangeDescription(rootID: list.objectID, rootTitle: listName(list), action: action)
    }

    private static func listName(_ list: SharedTodoList) -> String { named(list.name, fallback: SharedTodoList.defaultName) }

    private static func named(_ text: String, fallback: String) -> String { TodoDraft.title(text) ?? fallback }
}
