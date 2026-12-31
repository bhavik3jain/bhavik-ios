import Core
import Foundation

public extension TodoTrackerModule {
    /// The Home Screen widget's lines: what's due, overdue first.
    @MainActor
    static func widgetLines(items: [SharedTodoItem], asOf now: Date) -> [WidgetLine] {
        let glance = TodoGlance(TodoEntry.all(items), asOf: now)
        return glance.due.prefix(3).map { WidgetLine($0.title, value: $0.isOverdue(on: glance.today) ? "Overdue" : "") }
    }
}
