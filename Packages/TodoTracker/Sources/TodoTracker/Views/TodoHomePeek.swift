import Core
import SwiftUI

public extension TodoTrackerModule {
    /// What long-pressing To-Do on the home screen shows: today's open
    /// to-dos, the overdue ones first.
    @MainActor
    static func homePeek(items: [SharedTodoItem], asOf now: Date = .now) -> some View {
        TodoHomePeek(glance: TodoGlance(TodoEntry.all(items), asOf: now))
    }

    /// The home screen's one-line summary: "3 today · 1 overdue".
    static func homeDetail(items: [SharedTodoItem], asOf now: Date = .now) -> String {
        TodoGlance(TodoEntry.all(items), asOf: now).homeDetail
    }
}

struct TodoHomePeek: View {
    let glance: TodoGlance

    private static let limit = 4

    var body: some View {
        let due = glance.due
        ModulePeekCard(accent: TodoTrackerModule.accent, icon: TodoTrackerModule.symbolName, subtitle: due.isEmpty ? "" : glance.homeDetail) {
            if due.isEmpty {
                PeekEmpty("Nothing to do today.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(due.prefix(Self.limit)) { entry in
                        let isOverdue = entry.isOverdue(on: glance.today)
                        PeekRow(
                            entry.title,
                            detail: isOverdue ? entry.day.map { "from \(TodoDayText.short($0))" } ?? "" : "",
                            value: isOverdue ? "Overdue" : "",
                            tint: Look.red
                        )
                    }
                    if due.count > Self.limit {
                        PeekEmpty("and \(due.count - Self.limit) more")
                    }
                }
            }
        }
    }
}
