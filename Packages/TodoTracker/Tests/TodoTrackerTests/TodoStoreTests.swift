import Core
import CoreData
import Foundation
import Testing
@testable import TodoTracker

/// A fresh, uniquely-named in-memory container per test: Swift Testing runs
/// tests in parallel, and two containers under one name share a store URL.
@MainActor
private func makeDesk() -> TodoDesk {
    let container = CloudSharedStore.makeContainer(
        name: "TodoTests-\(UUID().uuidString)",
        model: TodoModel.make(),
        containerID: "iCloud.com.bhavikjain.trackers.tests",
        inMemory: true
    )
    return TodoDesk(context: container.viewContext, container: container)
}

private let start = Date(timeIntervalSince1970: 1_797_872_400)
private let monday = day("2026-12-21")
private let tuesday = day("2026-12-22")

/// What each save wrote, so "changes nothing" can be told from "changes it
/// back".
@MainActor
private final class Saves {
    private(set) var changed: [Set<NSManagedObject>] = []
    private var token: (any NSObjectProtocol)?

    init(_ desk: TodoDesk) {
        token = NotificationCenter.default.addObserver(forName: .NSManagedObjectContextDidSave, object: desk.context, queue: nil) { note in
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated {
                let keys = [NSInsertedObjectsKey, NSUpdatedObjectsKey, NSDeletedObjectsKey]
                self.changed.append(keys.reduce(into: []) { $0.formUnion(note.userInfo?[$1] as? Set<NSManagedObject> ?? []) })
            }
        }
    }

    func stop() { token.map(NotificationCenter.default.removeObserver) }
}

@MainActor
private func titles(_ desk: TodoDesk, on day: TodoDay?) throws -> [String] {
    TodoEntry.all(try desk.context.fetch(SharedTodoItem.fetchRequest()))
        .filter { $0.day == day && !$0.isDone }
        .sorted(by: TodoEntry.isOrdered)
        .map(\.title)
}

// MARK: - Adding

@MainActor
@Test func addingPutsItLastOnItsDay() throws {
    let desk = makeDesk()
    let first = try #require(desk.add("  Buy stamps ", on: monday))
    desk.add("Post the letter", on: monday)
    desk.add("Someday", on: nil)

    #expect(first.title == "Buy stamps")
    #expect(first.dayKey == "2026-12-21")
    #expect(try titles(desk, on: monday) == ["Buy stamps", "Post the letter"])
    #expect(try titles(desk, on: nil) == ["Someday"])
    #expect(try desk.context.count(for: SharedTodoList.fetchRequest()) == 1, "One list, made on the first")
    #expect(!desk.context.hasChanges)
    #expect(!first.objectID.isTemporaryID)
}

@MainActor
@Test func blankTextAddsNothingNotEvenAList() throws {
    let desk = makeDesk()
    #expect(desk.add("  \n ", on: monday) == nil)
    #expect(try desk.context.count(for: SharedTodoItem.fetchRequest()) == 0)
    #expect(try desk.context.count(for: SharedTodoList.fetchRequest()) == 0)
}

@MainActor
@Test func anUnreadableDayKeepsTheToDoInSight() throws {
    let desk = makeDesk()
    let item = try #require(desk.add("Odd one", on: monday))
    item.dayKey = "2026-99-99"
    #expect(item.day == nil)
    #expect(TodoSomeday([TodoEntry(item)]).open.count == 1)
}

// MARK: - Moving

@MainActor
@Test func movingPutsItLastWhereItGoes() throws {
    let desk = makeDesk()
    let item = try #require(desk.add("a", on: monday))
    desk.add("b", on: tuesday)
    let list = item.list

    #expect(desk.move(item, to: tuesday))
    #expect(try titles(desk, on: tuesday) == ["b", "a"])
    #expect(desk.move(item, to: nil))
    #expect(item.dayKey == "")
    #expect(item.list == list, "Never to another list")
    #expect(!desk.context.hasChanges)
}

@MainActor
@Test func movingToWhereItIsSavesNothing() throws {
    let desk = makeDesk()
    let planned = try #require(desk.add("a", on: monday))
    let waiting = try #require(desk.add("b", on: nil))
    let saves = Saves(desk)
    defer { saves.stop() }

    #expect(!desk.move(planned, to: monday))
    #expect(!desk.move(waiting, to: nil))
    desk.reorder([planned], from: [0], to: 1)
    desk.apply(TodoDraft(planned), over: TodoDraft(planned), to: planned)

    #expect(saves.changed.isEmpty)
    #expect(!desk.context.hasChanges)
}

@MainActor
@Test func aDoneOneStaysDoneWhenMoved() throws {
    let desk = makeDesk()
    let item = try #require(desk.add("a", on: monday))
    desk.toggle(item, asOf: start)
    #expect(desk.move(item, to: tuesday))
    #expect(item.completedAt == start)
    #expect(item.day == tuesday)
    desk.toggle(item)
    #expect(item.completedAt == nil)
}

// MARK: - Reordering

@MainActor
@Test func reorderingWritesOnlyTheOneMoved() throws {
    let desk = makeDesk()
    let items = ["a", "b", "c", "d"].compactMap { desk.add($0, on: monday) }
    let saves = Saves(desk)
    defer { saves.stop() }

    desk.reorder(items, from: [3], to: 1)
    #expect(try titles(desk, on: monday) == ["a", "d", "b", "c"])
    #expect(saves.changed == [[items[3]]])

    desk.reorder([items[0], items[3], items[1], items[2]], from: [0], to: 4)
    #expect(try titles(desk, on: monday) == ["d", "b", "c", "a"])
    #expect(saves.changed.last == [items[0]])
}

@MainActor
@Test func lettingGoWhereItWasSavesNothing() throws {
    let desk = makeDesk()
    let items = ["a", "b", "c"].compactMap { desk.add($0, on: monday) }
    let saves = Saves(desk)
    defer { saves.stop() }
    desk.reorder(items, from: [1], to: 1)
    desk.reorder(items, from: [1], to: 2)
    desk.place(items[2], on: monday, before: nil)
    #expect(saves.changed.isEmpty)
}

@MainActor
@Test func outOfRoomTheWholeDayIsNumberedAgain() throws {
    let desk = makeDesk()
    let items = ["a", "b", "c"].compactMap { desk.add($0, on: monday) }
    items[0].sortOrder = 1
    items[1].sortOrder = 1.0.nextUp
    items[2].sortOrder = 7
    try desk.context.save()

    desk.reorder(items, from: [2], to: 1)
    #expect(try titles(desk, on: monday) == ["a", "c", "b"])
    #expect(items.map(\.sortOrder) == [1, 3, 2])
}

@MainActor
@Test func droppingInFrontOfOneOnAnotherDay() throws {
    let desk = makeDesk()
    let items = ["a", "b"].compactMap { desk.add($0, on: monday) }
    let dropped = try #require(desk.add("x", on: nil))
    #expect(desk.place(dropped, on: monday, before: items[1]))
    #expect(try titles(desk, on: monday) == ["a", "x", "b"])
    #expect(try titles(desk, on: nil).isEmpty)
}

@MainActor
@Test func aDropOfAnythingElseIsIgnored() throws {
    let desk = makeDesk()
    let item = try #require(desk.add("a", on: monday))
    let elsewhere = try #require(makeDesk().add("b", on: monday)).uri
    #expect(desk.items(for: [TodoItemDrag(uri: item.uri)]) == [item])
    #expect(desk.items(for: ["", "hello", "https://example.com", "x-coredata://", elsewhere].map(TodoItemDrag.init)).isEmpty)
    let uri = item.uri
    desk.delete(item)
    #expect(desk.items(for: [TodoItemDrag(uri: uri)]).isEmpty, "Deleted while it was being dragged")
}

// MARK: - Editing

@MainActor
@Test func doneWritesOnlyWhatWasEdited() throws {
    let desk = makeDesk()
    let item = try #require(desk.add("Buy stamps", on: monday))
    let original = TodoDraft(item)
    var draft = original
    draft.notes = " Ten of them \n"
    draft.day = tuesday
    // A partner renames it while the editor is open.
    item.title = "Buy more stamps"
    try desk.context.save()

    desk.apply(draft, over: original, to: item)
    #expect(item.title == "Buy more stamps")
    #expect(item.notes == "Ten of them")
    #expect(item.day == tuesday)
    #expect(!desk.context.hasChanges)

    draft.title = "  "
    desk.apply(draft, over: original, to: item)
    #expect(item.title == "Buy more stamps", "A to-do keeps a title")
}

// MARK: - Lists

@MainActor
@Test func newOnesGoInAPartnersListAndShareStaysYours() throws {
    let desk = makeDesk()
    let container = try #require(desk.container)
    let mine = try #require(desk.add("mine", on: monday)?.list)
    let sharedStore = try #require(container.persistentStoreCoordinator.persistentStores.first { $0 != container.privatePersistentStore })
    let partners = SharedTodoList(context: desk.context, name: "Partner's")
    desk.context.assign(partners, to: sharedStore)
    try desk.context.save()

    let item = try #require(desk.add("ours", on: monday))
    #expect(item.list == partners)
    #expect(item.objectID.persistentStore == sharedStore)
    #expect(try titles(desk, on: monday) == ["mine", "ours"], "Shown together")
    #expect(TodoListResolver.own(in: desk.context, container: container) == mine)
}

@MainActor
@Test func deletingAListTakesItsToDosAndDeletingAToDoLeavesTheList() throws {
    let desk = makeDesk()
    let item = try #require(desk.add("a", on: monday))
    desk.add("b", on: nil)
    let list = try #require(item.list)
    desk.delete(item)
    #expect(list.items?.count == 1)
    desk.context.delete(list)
    try desk.context.save()
    #expect(try desk.context.count(for: SharedTodoItem.fetchRequest()) == 0)
}

#if DEBUG
@MainActor
@Test func theSeedFillsAWeekOnce() throws {
    let desk = makeDesk()
    let us = calendar()
    TodoDebugSeed.run(context: desk.context, container: desk.container, asOf: start, calendar: us)
    TodoDebugSeed.run(context: desk.context, container: desk.container, asOf: start, calendar: us)

    let entries = TodoEntry.all(try desk.context.fetch(SharedTodoItem.fetchRequest()))
    let glance = TodoGlance(entries, asOf: start, calendar: us)
    #expect(entries.count == 14)
    #expect(glance.homeDetail == "2 today · 2 overdue")
    #expect(TodoSomeday(entries).open.count == 4)
}
#endif

// MARK: - What a partner is told

@MainActor
private func described(_ object: NSManagedObject, _ kind: SharedChangeKind, _ properties: Set<String> = []) -> String? {
    TodoTrackerModule.describeSharedChange(
        object,
        SharedObjectChange(kind: kind, updatedProperties: properties),
        asOf: start,
        calendar: calendar(),
        locale: Locale(identifier: "en_US")
    )?.action
}

/// `start` is Monday 21 December, midday.
@MainActor
@Test func sharedChangesSayWhatHappenedToWhichToDo() throws {
    let desk = makeDesk()
    let item = try #require(desk.add("Buy stamps", on: monday))

    #expect(described(item, .inserted) == "added \"Buy stamps\" to Monday")
    #expect(described(item, .updated, ["dayKey", "sortOrder"]) == "moved \"Buy stamps\" to Monday")
    #expect(described(item, .updated, ["title"]) == "edited \"Buy stamps\"")
    #expect(described(item, .updated, ["notes"]) == "edited \"Buy stamps\"")
    #expect(described(item, .updated, ["completedAt"]) == "unchecked \"Buy stamps\"")
    #expect(described(item, .deleted) == "deleted \"Buy stamps\"")
    item.completedAt = start
    #expect(described(item, .updated, ["completedAt"]) == "checked off \"Buy stamps\"")

    item.dayKey = ""
    #expect(described(item, .inserted) == "added \"Buy stamps\" to At Some Point")
    #expect(described(item, .updated, ["dayKey"]) == "moved \"Buy stamps\" to At Some Point")
    // A week on, Monday would be the wrong one.
    item.dayKey = "2026-12-28"
    #expect(described(item, .inserted)?.contains("Dec 28") == true)
}

@MainActor
@Test func puttingThemInOrderSaysNothing() throws {
    let desk = makeDesk()
    let item = try #require(desk.add("Buy stamps", on: monday))
    let list = try #require(item.list)
    #expect(described(item, .updated, ["sortOrder"]) == nil)
    // Core Data marks the list changed for every to-do added to it.
    #expect(described(list, .updated, ["items"]) == nil)
    #expect(described(list, .updated, ["name"]) == "updated To-Do")
    #expect(described(list, .inserted) == "shared To-Do")

    let description = TodoTrackerModule.describeSharedChange(item, SharedObjectChange(kind: .inserted))
    #expect(description?.rootID == list.objectID)
    #expect(description?.rootTitle == "To-Do")
}
