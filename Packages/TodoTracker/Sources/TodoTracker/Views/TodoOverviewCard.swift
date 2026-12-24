import Core
import SwiftUI

public extension TodoTrackerModule {
    /// The Mac Overview's To-Do card: how many are left today, how many are
    /// overdue, and the first few of them.
    @MainActor
    static func overviewCard(items: [SharedTodoItem], asOf now: Date = .now, open: @escaping () -> Void) -> some View {
        TodoOverviewCard(glance: TodoGlance(TodoEntry.all(items), asOf: now), open: open)
    }
}

struct TodoOverviewCard: View {
    let glance: TodoGlance
    let open: () -> Void

    var body: some View {
        OverviewCard(accent: TodoTrackerModule.accent, icon: TodoTrackerModule.symbolName, open: open) {
            if !glance.hasAny {
                OverviewEmptyState("Nothing to do yet", message: "Plan the week, or keep it for At Some Point.")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    OverviewValue(glance.dueToday.count.formatted(), unit: "today")
                    OverviewCaption(glance.overdue.isEmpty ? "Nothing overdue" : "\(glance.overdue.count) overdue")
                    Spacer(minLength: 6)
                    ForEach(glance.due.prefix(3)) { entry in
                        let isOverdue = entry.isOverdue(on: glance.today)
                        HStack(spacing: 5) {
                            Image(systemName: "circle")
                                .font(.system(size: 9))
                                .foregroundStyle(isOverdue ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                                .accessibilityHidden(true)
                            Text(entry.title)
                                .font(.system(size: 12))
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }
}
