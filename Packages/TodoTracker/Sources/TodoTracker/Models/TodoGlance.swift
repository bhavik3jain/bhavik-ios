import Core
import Foundation

/// To-Do from outside the module: the home row's line, the long-press peek,
/// and the Mac Overview's card. Counts are of what's still to do.
struct TodoGlance: Equatable {
    let today: TodoDay
    let hasAny: Bool
    /// Longest waiting first.
    let overdue: [TodoEntry]
    let dueToday: [TodoEntry]

    init(_ entries: [TodoEntry], asOf now: Date = .now, calendar: Calendar = .current) {
        let today = TodoDay(now, in: calendar)
        self.today = today
        hasAny = !entries.isEmpty
        overdue = TodoBoard.overdue(entries, on: today)
        dueToday = entries.filter { $0.day == today && !$0.isDone }.sorted(by: TodoEntry.isOrdered)
    }

    /// What to get on with: the overdue ones, then today's.
    var due: [TodoEntry] { overdue + dueToday }

    /// "3 today · 1 overdue".
    var homeDetail: String {
        guard hasAny else { return "Plan your week" }
        var parts: [String] = []
        if !dueToday.isEmpty { parts.append("\(dueToday.count) today") }
        if !overdue.isEmpty { parts.append("\(overdue.count) overdue") }
        return parts.isEmpty ? "Nothing today" : parts.joined(separator: " · ")
    }
}
