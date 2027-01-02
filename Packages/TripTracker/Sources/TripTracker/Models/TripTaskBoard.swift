import Core
import Foundation

/// One thing to arrange as the screens read it: plain values, so a row still
/// on screen for a moment after a partner deletes its task has nothing left to
/// crash on.
struct TripTaskEntry: Identifiable, Equatable, Sendable {
    /// `SharedTripTask.rowID`.
    let id: String
    var title: String
    var kind: TripTaskKind = .other
    var notes = ""
    var link = ""
    var due: TripDay?
    var sortOrder = 0.0
    var completedAt: Date?
    var createdAt = Date.distantPast

    var isDone: Bool { completedAt != nil }

    /// Not done, and its day has passed. Due today isn't late yet.
    func isOverdue(on today: TripDay) -> Bool {
        guard let due, !isDone else { return false }
        return due < today
    }

    /// "Due 4 Jan", "Due today", "Was due 28 Dec"; nil with no due date, or
    /// once it's done.
    func dueText(on today: TripDay, calendar: Calendar = .current, locale: Locale = .current) -> String? {
        guard let due, !isDone else { return nil }
        if due == today { return "Due today" }
        if due == today.adding(days: 1) { return "Due tomorrow" }
        return "\(due < today ? "Was due" : "Due") \(due.short(calendar: calendar, locale: locale))"
    }

    /// By `sortOrder`. Two devices can give two the same one before either has
    /// synced, so when they were written decides after that.
    static func isOrdered(_ lhs: TripTaskEntry, before rhs: TripTaskEntry) -> Bool {
        (lhs.sortOrder, lhs.createdAt, lhs.id) < (rhs.sortOrder, rhs.createdAt, rhs.id)
    }
}

extension TripTaskEntry {
    init(_ task: SharedTripTask) {
        self.init(
            id: task.rowID,
            title: task.title,
            kind: task.kind,
            notes: task.notes,
            link: task.link,
            due: task.due,
            sortOrder: task.sortOrder,
            completedAt: task.completedAt,
            createdAt: task.createdAt
        )
    }
}

/// A trip's list of things to arrange, sorted for showing.
struct TripTaskBoard: Equatable, Sendable {
    /// In the order they've been put in.
    let open: [TripTaskEntry]
    /// Last ticked off first.
    let done: [TripTaskEntry]

    init(_ entries: [TripTaskEntry]) {
        open = entries.filter { !$0.isDone }.sorted(by: TripTaskEntry.isOrdered)
        done = entries.filter(\.isDone).sorted {
            ($0.completedAt ?? .distantPast, $0.id) > ($1.completedAt ?? .distantPast, $1.id)
        }
    }

    init(_ tasks: some Sequence<SharedTripTask>) {
        self.init(tasks.filter { !$0.isGone }.map(TripTaskEntry.init))
    }

    var isEmpty: Bool { open.isEmpty && done.isEmpty }

    /// The ones to see to first: by due date, soonest (or longest overdue)
    /// first, then those without one in their own order.
    func next(_ limit: Int) -> [TripTaskEntry] {
        let dated = open.enumerated().filter { $0.element.due != nil }
            .sorted { ($0.element.due!, $0.offset) < ($1.element.due!, $1.offset) }
            .map(\.element)
        return Array((dated + open.filter { $0.due == nil }).prefix(limit))
    }

    /// "3 left to arrange", or that there's nothing left.
    var headline: String {
        open.isEmpty ? "Everything arranged" : "\(open.count) left to arrange"
    }

    var progress: LookProgress { LookProgress(done: done.count, total: done.count + open.count) }

    func overdueCount(on today: TripDay) -> Int { open.count { $0.isOverdue(on: today) } }
}

/// What the top of the Plan shows of the list.
enum TripTaskCardState: Equatable {
    case hidden
    /// Nothing on the list yet: one quiet row to start it.
    case add
    case list

    /// A list that exists always shows, so it can always be reached. An empty
    /// one is only worth offering to someone who can fill it, while there's
    /// still something to arrange.
    static func of(isEmpty: Bool, phase: TripPhase, canEdit: Bool) -> TripTaskCardState {
        guard isEmpty else { return .list }
        return canEdit && phase != .finished ? .add : .hidden
    }
}

extension TripOverview {
    /// "3 to arrange", for a trip that hasn't started. Nil once it has, or
    /// with nothing left.
    static func toArrange(count: Int, phase: TripPhase) -> String? {
        phase == .upcoming && count > 0 ? "\(count) to arrange" : nil
    }

    static func toArrange(for trip: SharedTrip, asOf now: Date = .now) -> String? {
        toArrange(count: (trip.tasks ?? []).count { !$0.isGone && !$0.isDone }, phase: trip.dates.phase(asOf: now))
    }
}
