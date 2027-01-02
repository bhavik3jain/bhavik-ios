import Foundation

/// One to-do as the screens read it: plain values, so a row still on screen
/// for a moment after a partner deletes its to-do has nothing left to crash on.
struct TodoEntry: Identifiable, Equatable, Sendable {
    /// `SharedTodoItem.uri`.
    let id: String
    var title: String
    var notes = ""
    var day: TodoDay?
    var sortOrder = 0.0
    var completedAt: Date?
    var createdAt = Date.distantPast

    var isDone: Bool { completedAt != nil }

    /// Not done, and its day has passed.
    func isOverdue(on today: TodoDay) -> Bool {
        guard let day, !isDone else { return false }
        return day < today
    }

    /// By `sortOrder`. Two devices can give two to-dos the same one before
    /// either has synced, so when they were written decides after that.
    static func isOrdered(_ lhs: TodoEntry, before rhs: TodoEntry) -> Bool {
        (lhs.sortOrder, lhs.createdAt, lhs.id) < (rhs.sortOrder, rhs.createdAt, rhs.id)
    }

    static func wasDone(_ lhs: TodoEntry, before rhs: TodoEntry) -> Bool {
        (lhs.completedAt ?? .distantPast, lhs.id) < (rhs.completedAt ?? .distantPast, rhs.id)
    }

    /// Longest waiting first: by the day it was planned for, then its place
    /// on that day.
    static func isLonger(_ lhs: TodoEntry, overdueThan rhs: TodoEntry) -> Bool {
        guard let left = lhs.day, let right = rhs.day, left != right else { return isOrdered(lhs, before: rhs) }
        return left < right
    }
}

extension TodoEntry {
    init(_ item: SharedTodoItem) {
        self.init(
            id: item.uri,
            title: item.title,
            notes: item.notes,
            day: item.day,
            sortOrder: item.sortOrder,
            completedAt: item.completedAt,
            createdAt: item.createdAt
        )
    }

    static func all(_ items: some Sequence<SharedTodoItem>) -> [TodoEntry] {
        items.filter { !$0.isGone }.map(TodoEntry.init)
    }
}

/// One week of to-dos, day by day.
///
/// An overdue to-do keeps the day it was planned for: nothing is ever
/// rewritten because a day passed, which would be an upload (and an iCloud
/// alert to a partner) for every one of them every midnight. It's only *shown*
/// under Today, and only in the week that has today in it, and then not under
/// its own day as well. Paging back to a past week shows it where it was
/// planned.
struct TodoBoard {
    struct Day: Identifiable, Equatable {
        let day: TodoDay
        let isToday: Bool
        let isPast: Bool
        /// From earlier days, longest waiting first. Only ever on Today.
        var overdue: [TodoEntry] = []
        var open: [TodoEntry] = []
        var done: [TodoEntry] = []

        var id: TodoDay { day }
        var isEmpty: Bool { overdue.isEmpty && open.isEmpty && done.isEmpty }
        var hasOpen: Bool { !overdue.isEmpty || !open.isEmpty }

        /// The day as VoiceOver reads it off the week strip.
        var spoken: String {
            var parts = ["\(TodoDayText.weekday(day)) \(TodoDayText.date(day))"]
            if isToday { parts.append("Today") }
            if !overdue.isEmpty { parts.append("\(overdue.count) overdue") }
            parts.append(open.isEmpty ? "nothing to do" : "\(open.count) to do")
            return parts.joined(separator: ", ")
        }
    }

    let days: [Day]
    let isCurrentWeek: Bool

    init(_ entries: [TodoEntry], week: TodoWeek, today: TodoDay) {
        let isCurrentWeek = week.contains(today)
        let byDay = Dictionary(grouping: entries.filter { $0.day != nil }, by: \.day)
        self.isCurrentWeek = isCurrentWeek
        days = week.days.map { day in
            let entries = byDay[day] ?? []
            var group = Day(day: day, isToday: day == today, isPast: day < today)
            group.done = entries.filter(\.isDone).sorted(by: TodoEntry.wasDone)
            if !(isCurrentWeek && group.isPast) {
                group.open = entries.filter { !$0.isDone }.sorted(by: TodoEntry.isOrdered)
            }
            return group
        }.map { group in
            guard group.isToday else { return group }
            var group = group
            group.overdue = Self.overdue(entries, on: today)
            return group
        }
    }

    static func overdue(_ entries: [TodoEntry], on today: TodoDay) -> [TodoEntry] {
        entries.filter { $0.isOverdue(on: today) }.sorted(by: TodoEntry.isLonger)
    }

    /// A day already gone, in the week being lived, with nothing on it: one
    /// quiet line. Nothing new gets planned for it.
    func isCompact(_ day: Day) -> Bool { isCurrentWeek && day.isPast && day.isEmpty }

    /// The days as the phone's list groups them: each on its own, but compact
    /// ones side by side together, so four of them don't push today down.
    var blocks: [[Day]] {
        days.reduce(into: []) { blocks, day in
            if isCompact(day), let last = blocks.last?.last, isCompact(last) {
                blocks[blocks.count - 1].append(day)
            } else {
                blocks.append([day])
            }
        }
    }
}

/// The to-dos with no day.
struct TodoSomeday: Equatable {
    let open: [TodoEntry]
    /// Newest first.
    let done: [TodoEntry]

    init(_ entries: [TodoEntry]) {
        let undated = entries.filter { $0.day == nil }
        open = undated.filter { !$0.isDone }.sorted(by: TodoEntry.isOrdered)
        done = undated.filter(\.isDone).sorted(by: TodoEntry.wasDone).reversed()
    }

    var isEmpty: Bool { open.isEmpty && done.isEmpty }
}
