#if DEBUG
import Core
import CoreData
import Foundation

/// Fills a week with made-up to-dos so the module has something in it on a
/// fresh simulator. Debug builds only, only when launched with `-TodoSeed`,
/// and a no-op once any to-do exists.
public enum TodoDebugSeed {
    public static var isRequested: Bool {
        UserDefaults.standard.bool(forKey: "TodoSeed")
    }

    @MainActor
    public static func run(
        context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer?,
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) {
        guard ((try? context.count(for: SharedTodoItem.fetchRequest())) ?? 0) == 0 else { return }

        let today = TodoDay(now, in: calendar)
        let week = TodoWeek(containing: today, calendar: calendar)
        let samples: [(title: String, day: TodoDay?, isDone: Bool, notes: String)] = [
            ("Return library books", today.adding(days: -8), false, ""),
            ("Water the plants", today.adding(days: -1), false, ""),
            ("Buy stamps", today, false, ""),
            ("Book a haircut", today, false, "Ask for a morning. Late afternoons fill up first."),
            ("Take out the recycling", today, true, ""),
            ("Pick up dry cleaning", today.adding(days: 1), false, ""),
            ("Call the plumber", today.adding(days: 2), false, ""),
            ("Bake banana bread", today.adding(days: 3), false, ""),
            ("Renew the parking permit", week.next.days[1], false, ""),
            ("Order printer ink", week.next.days[4], false, ""),
            ("Sort the photo albums", nil, false, ""),
            ("Learn to make pasta", nil, false, ""),
            ("Fix the squeaky door", nil, false, ""),
            ("Plan a picnic", nil, false, ""),
        ]
        let list = TodoListResolver.forWriting(in: context, container: container)
        for (index, sample) in samples.enumerated() {
            let item = SharedTodoItem(title: sample.title, day: sample.day, list: list, asOf: now)
            item.notes = sample.notes
            item.sortOrder = Double(index + 1)
            if sample.isDone { item.completedAt = now }
        }
        try? context.saveIfNeeded()
    }
}
#endif
