import Core
import CoreData
import Foundation

/// Everything that can be done to a to-do. Each of these saves, and one that
/// changes nothing writes nothing: a save is an upload, and an iCloud alert to
/// whoever the list is shared with.
@MainActor
struct TodoDesk {
    let context: NSManagedObjectContext
    let container: NSPersistentCloudKitContainer?

    // MARK: - Adding and deleting

    /// Adds one at the end of `day`, nil for At Some Point. Blank text adds
    /// nothing, and doesn't make a list to put it in either.
    @discardableResult
    func add(_ text: String, on day: TodoDay?, asOf now: Date = .now) -> SharedTodoItem? {
        guard let title = TodoDraft.title(text) else { return nil }
        let order = TodoOrder.last(after: open(on: day).map(\.sortOrder))
        let list = TodoListResolver.forWriting(in: context, container: container)
        let item = SharedTodoItem(title: title, day: day, list: list, asOf: now)
        item.sortOrder = order
        // A row is known by its URI, which would otherwise change on save.
        try? context.obtainPermanentIDs(for: [item])
        save()
        return item
    }

    func delete(_ item: SharedTodoItem) {
        guard isEditable(item) else { return }
        context.delete(item)
        save()
    }

    // MARK: - Changing

    func toggle(_ item: SharedTodoItem, asOf now: Date = .now) {
        guard isEditable(item) else { return }
        item.completedAt = item.isDone ? nil : now
        save()
    }

    /// Writes only what was changed in the editor. Writing back the rest would
    /// undo what a partner changed while it was open.
    func apply(_ draft: TodoDraft, over original: TodoDraft, to item: SharedTodoItem) {
        guard isEditable(item), let title = TodoDraft.title(draft.title) else { return }
        let notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.title != original.title, item.title != title { item.title = title }
        if draft.notes != original.notes, item.notes != notes { item.notes = notes }
        if draft.day != original.day { relocate(item, to: draft.day) }
        save()
    }

    // MARK: - Moving

    /// To the end of `day`'s open to-dos; nil is At Some Point. A done one
    /// stays done. Moving to where it already is does nothing.
    @discardableResult
    func move(_ item: SharedTodoItem, to day: TodoDay?) -> Bool {
        guard isEditable(item), relocate(item, to: day) else { return false }
        save()
        return true
    }

    /// Onto `day`, in front of `next`, or last when that's nil. The same on
    /// another day as within its own.
    @discardableResult
    func place(_ item: SharedTodoItem, on day: TodoDay?, before next: SharedTodoItem?) -> Bool {
        guard isEditable(item), next != item else { return false }
        let isStaying = item.day == day
        // Done ones go by when they were done; there's no order to change.
        if isStaying, item.isDone { return false }

        let group = open(on: day)
        let others = group.filter { $0 != item }
        let index = next.flatMap { others.firstIndex(of: $0) } ?? others.count
        if isStaying, group.firstIndex(of: item) == index { return false }

        switch TodoOrder.placing(at: index, among: others.map(\.sortOrder)) {
        case .one(let order):
            item.sortOrder = order
        case .renumbered(let orders):
            // Someone else's view-only to-dos can't be renumbered.
            guard others.allSatisfy(isEditable) else { return isStaying ? false : move(item, to: day) }
            var renumbered = others
            renumbered.insert(item, at: index)
            for (item, order) in zip(renumbered, orders) where item.sortOrder != order {
                item.sortOrder = order
            }
        }
        if !isStaying { item.dayKey = day?.key ?? "" }
        save()
        return true
    }

    /// `onMove` within one group, given as it's shown.
    func reorder(_ group: [SharedTodoItem], from source: IndexSet, to destination: Int) {
        guard let index = source.first, group.indices.contains(index) else { return }
        let next = group.indices.contains(destination) ? group[destination] : nil
        place(group[index], on: group[index].day, before: next)
    }

    /// What was dragged, if it's still one of this store's to-dos. Anything
    /// else dropped here is ignored.
    ///
    /// Looked for among the to-dos there are, never by asking Core Data for
    /// the URI: `managedObjectID(forURIRepresentation:)` raises an exception,
    /// which Swift can't catch, for one that isn't well formed.
    func items(for drags: [TodoItemDrag]) -> [SharedTodoItem] {
        let wanted = Set(drags.map(\.uri))
        return ((try? context.fetch(SharedTodoItem.fetchRequest())) ?? []).filter { !$0.isGone && wanted.contains($0.uri) }
    }

    // MARK: - Pieces

    func isEditable(_ item: SharedTodoItem) -> Bool {
        !item.isGone && canEdit(item, in: container)
    }

    @discardableResult
    private func relocate(_ item: SharedTodoItem, to day: TodoDay?) -> Bool {
        guard item.day != day else { return false }
        item.sortOrder = TodoOrder.last(after: open(on: day).map(\.sortOrder))
        item.dayKey = day?.key ?? ""
        return true
    }

    /// Every open to-do planned for `day`, from every list this person can
    /// see, in the order it's shown.
    private func open(on day: TodoDay?) -> [SharedTodoItem] {
        ((try? context.fetch(SharedTodoItem.fetchRequest())) ?? [])
            .filter { !$0.isGone && !$0.isDone && $0.day == day }
            .map { (item: $0, entry: TodoEntry($0)) }
            .sorted { TodoEntry.isOrdered($0.entry, before: $1.entry) }
            .map(\.item)
    }

    private func save() { try? context.saveIfNeeded() }
}
