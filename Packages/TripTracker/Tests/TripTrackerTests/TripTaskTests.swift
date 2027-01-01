import Core
import CoreData
import Foundation
import Testing
@testable import TripTracker

private let today = TripDay(key: "2026-05-20")!

@MainActor
private func desk(_ trip: SharedTrip, _ context: NSManagedObjectContext) -> TripTaskDesk {
    TripTaskDesk(trip: trip, context: context, container: nil)
}

@MainActor
private func openTitles(_ trip: SharedTrip) -> [String] {
    TripTaskBoard(trip.tasks ?? []).open.map(\.title)
}

// MARK: - Days

@Test func aTripDayReadsBackFromItsKeyAndNothingElse() {
    #expect(TripDay(key: "2026-12-28")?.key == "2026-12-28")
    for bad in ["", "2026-2-3", "2026-02-30", "28-12-2026", "2026/12/28"] {
        #expect(TripDay(key: bad) == nil, "\(bad)")
    }
    #expect(TripDay(key: "2026-12-31")?.adding(days: 1).key == "2027-01-01")
}

@Test func aTripDayStaysItselfFurtherWest() throws {
    var boston = Calendar(identifier: .gregorian)
    boston.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    var tokyo = boston
    tokyo.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let picked = try #require(TripDay(key: "2026-12-28"))
    #expect(TripDay(picked.date(in: tokyo), in: tokyo) == picked)
    #expect(TripDay(picked.date(in: boston), in: boston) == picked)
}

@Test func aTripDayIsWrittenTheSameByAnotherCalendar() throws {
    var buddhist = Calendar(identifier: .buddhist)
    buddhist.timeZone = .gmt
    let moment = try #require(TripDay(key: "2026-12-28")).date(in: buddhist)
    #expect(TripDay(moment, in: buddhist).key == "2026-12-28")
}

// MARK: - The board

@Test func theCardLeadsWithWhatsDueSoonest() {
    let board = TripTaskBoard([
        TripTaskEntry(id: "a", title: "Whenever", sortOrder: 1),
        TripTaskEntry(id: "b", title: "Later", due: today.adding(days: 9), sortOrder: 2),
        TripTaskEntry(id: "c", title: "Late", due: today.adding(days: -2), sortOrder: 3),
        TripTaskEntry(id: "d", title: "Done", due: today.adding(days: -5), sortOrder: 4, completedAt: .now),
        TripTaskEntry(id: "e", title: "Someday", sortOrder: 0.5),
    ])
    #expect(board.next(3).map(\.title) == ["Late", "Later", "Someday"])
    #expect(board.open.map(\.title) == ["Someday", "Whenever", "Later", "Late"], "The list keeps the order it was put in")
    #expect(board.headline == "4 left to arrange")
    #expect(board.overdueCount(on: today) == 1, "One that's done is never late")
}

@Test func dueDatesReadInWords() {
    func text(_ days: Int, done: Bool = false) -> String? {
        TripTaskEntry(id: "a", title: "", due: today.adding(days: days), completedAt: done ? .now : nil)
            .dueText(on: today, calendar: Calendar(identifier: .gregorian), locale: Locale(identifier: "en_GB"))
    }
    #expect(text(0) == "Due today")
    #expect(text(1) == "Due tomorrow")
    #expect(text(5) == "Due 25 May")
    #expect(text(-2) == "Was due 18 May")
    #expect(text(-2, done: true) == nil)
    #expect(!TripTaskEntry(id: "a", title: "", due: today).isOverdue(on: today), "Due today isn't late yet")
}

@Test func theCardOffersToStartAListOnlyToSomeoneWhoCanUseIt() {
    #expect(TripTaskCardState.of(isEmpty: true, phase: .upcoming, canEdit: true) == .add)
    #expect(TripTaskCardState.of(isEmpty: true, phase: .inProgress, canEdit: true) == .add)
    #expect(TripTaskCardState.of(isEmpty: true, phase: .finished, canEdit: true) == .hidden)
    #expect(TripTaskCardState.of(isEmpty: true, phase: .upcoming, canEdit: false) == .hidden)
    #expect(TripTaskCardState.of(isEmpty: false, phase: .upcoming, canEdit: false) == .list, "View-only people still see it")
    #expect(TripTaskCardState.of(isEmpty: false, phase: .finished, canEdit: true) == .list)
    #expect(TripTaskBoard([TripTaskEntry]()).headline == "Everything arranged")
}

@MainActor
@Test func onlyATripThatHasntStartedSaysWhatsLeft() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    let tasks = desk(trip, context)
    #expect(TripOverview.toArrange(for: trip, asOf: day(5, 20)) == nil)
    tasks.add("Hotel in Rome")
    let done = try #require(tasks.add("Museum tickets"))
    tasks.add("Train south")
    tasks.toggle(done)
    #expect(TripOverview.toArrange(for: trip, asOf: day(5, 20)) == "2 to arrange")
    #expect(TripOverview.toArrange(for: trip, asOf: day(6, 6)) == nil)
}

// MARK: - Typing

@Test func aQuicklyTypedTitleSaysWhatKindItIs() {
    #expect(TripTaskKind.guess(from: "Book flight home") == .flight)
    #expect(TripTaskKind.guess(from: "HOTEL near the station") == .hotel)
    #expect(TripTaskKind.guess(from: "Train to the hotel") == .transport)
    #expect(TripTaskKind.guess(from: "Museum tickets") == .activity)
    #expect(TripTaskKind.guess(from: "Carry-on scales") == .other)
    #expect(TripTaskKind.guess(from: "") == .other)
}

@Test func eachLineTypedIsOneThingToArrange() {
    #expect(TripTaskTyping.entry("Hotel").finished.isEmpty)
    #expect(TripTaskTyping.entry("Hotel\n").finished == ["Hotel"])
    let pasted = TripTaskTyping.entry("Hotel\r\n\n  Car \nTick")
    #expect(pasted.finished == ["Hotel", "Car"])
    #expect(pasted.rest == "Tick")
}

@Test func onlyAWebPageOpensAsALink() {
    #expect(TripText.webURL("example.com/rooms?n=2")?.absoluteString == "https://example.com/rooms?n=2")
    #expect(TripText.webURL(" HTTP://example.com ")?.host() == "example.com")
    for bad in ["", "hotel", "ask at the desk", "javascript:alert(1)", "file:///etc/hosts", "tel://555.1234"] {
        #expect(TripText.webURL(bad) == nil, "\(bad)")
    }
}

@Test func tickingAFlightOrHotelOffersItsEditorAndNothingElseDoes() {
    #expect(TripTaskFollowUp(kind: .flight, title: "x")?.editor == .flight)
    #expect(TripTaskFollowUp(kind: .hotel, title: "x")?.editor == .booking)
    for kind in [TripTaskKind.activity, .transport, .other] {
        #expect(TripTaskFollowUp(kind: kind, title: "x") == nil)
    }
}

@Test func editorsArePrefilledFromTheTitle() {
    let full = FlightPrefill(title: "Book BA 285 LHR to FCO")
    #expect(full.airlineCode == "BA")
    #expect(full.number == "285")
    #expect(full.originCode == "LHR")
    #expect(full.destinationCode == "FCO")
    #expect(full.notes.isEmpty)

    let digit = FlightPrefill(title: "U28123 on the 4th")
    #expect(digit.airlineCode == "U2")
    #expect(digit.number == "8123")
    #expect(digit.notes == "U28123 on the 4th", "What wasn't read is kept")

    let words = FlightPrefill(title: "Flight home by 24 June")
    #expect(words.airlineCode.isEmpty && words.number.isEmpty && words.originCode.isEmpty)
    #expect(words.notes == "Flight home by 24 June")

    #expect(BookingPrefill(title: "Book a hotel in Alfama").title == "Hotel in Alfama")
    #expect(BookingPrefill(title: "Reserve Hotel Miramar").title == "Hotel Miramar")
    #expect(BookingPrefill(title: "Bookshop stay").title == "Bookshop stay")
    #expect(BookingPrefill(title: "Book").title == "Book")
    #expect(BookingPrefill(title: "x").kind == .lodging)
}

// MARK: - The desk

@MainActor
@Test func addingGoesLastAndSaves() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    try context.save()
    let tasks = desk(trip, context)
    #expect(tasks.add("  \n ") == nil)
    #expect(!context.hasChanges)
    tasks.add(" Hotel in Rome ")
    tasks.add("Something", kind: .transport)
    #expect(openTitles(trip) == ["Hotel in Rome", "Something"])
    #expect(trip.tasks?.first { $0.title == "Something" }?.kind == .transport)
    #expect(!context.hasChanges)
}

@MainActor
@Test func aTaskGoesInItsTripsOwnStore() throws {
    let container = CloudSharedStore.makeContainer(
        name: "TripTaskStores-\(UUID().uuidString)", model: TripModel.make(),
        containerID: "iCloud.com.bhavikjain.trackers.tests", inMemory: true
    )
    let context = container.viewContext
    let own = try #require(container.privatePersistentStore)
    let shared = try #require(container.persistentStoreCoordinator.persistentStores.first { $0 != own })
    let trip = makeRome(in: context)
    context.assign(trip, to: shared)
    let task = try #require(desk(trip, context).add("Hotel"))
    #expect(!context.hasChanges, "A cross-store relationship fails to save")
    #expect(task.objectID.persistentStore == shared)

    let wish = try #require(TripWishDesk(context: context, container: container).add(TripWishDraft(title: "Porto")))
    #expect(wish.objectID.persistentStore == own, "A trip idea is this person's alone")
}

@MainActor
@Test func tickingOffersOnceAndUntickingDoesNot() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    let tasks = desk(trip, context)
    let hotel = try #require(tasks.add("Hotel"))
    #expect(tasks.toggle(hotel)?.editor == .booking)
    #expect(hotel.isDone)
    #expect((trip.bookings ?? []).isEmpty, "Only an offer")
    #expect(tasks.toggle(hotel) == nil)
    #expect(!hotel.isDone)
}

@MainActor
@Test func editingWritesOnlyWhatWasChanged() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    let tasks = desk(trip, context)
    let task = try #require(tasks.add("Hotel"))
    let original = TripTaskDraft(task)
    // A partner's change arrives while the editor is open.
    task.notes = "Near the river"
    try context.save()

    var draft = original
    draft.due = today
    draft.link = " example.com "
    tasks.apply(draft, over: original, to: task)
    #expect(task.dueKey == "2026-05-20")
    #expect(task.link == "example.com")
    #expect(task.notes == "Near the river")

    let unchanged = TripTaskDraft(task)
    task.managedObjectContext?.processPendingChanges()
    tasks.apply(unchanged, over: unchanged, to: task)
    #expect(!context.hasChanges)

    draft.title = "  "
    tasks.apply(draft, over: original, to: task)
    #expect(task.title == "Hotel")
}

@MainActor
@Test func reorderingTasksWritesOnlyTheOneMoved() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    let tasks = desk(trip, context)
    for title in ["A", "B", "C", "D"] { tasks.add(title) }
    var written: [Int] = []
    let token = NotificationCenter.default.addObserver(forName: .NSManagedObjectContextDidSave, object: context, queue: nil) { note in
        let count = (note.userInfo?[NSUpdatedObjectsKey] as? Set<NSManagedObject>)?.count ?? 0
        MainActor.assumeIsolated { written.append(count) }
    }
    defer { NotificationCenter.default.removeObserver(token) }

    tasks.move(from: [3], to: 1)
    #expect(openTitles(trip) == ["A", "D", "B", "C"])
    tasks.move(from: [0], to: 4)
    #expect(openTitles(trip) == ["D", "B", "C", "A"])
    #expect(written == [1, 1])

    tasks.move(from: [1], to: 1)
    tasks.move(from: [1], to: 2)
    #expect(written.count == 2, "Letting go where it was saves nothing")
}

@Test func withNoRoomLeftTheGroupIsNumberedAgain() {
    #expect(TripOrder.placing(at: 1, among: [1, 2]) == .one(1.5))
    #expect(TripOrder.placing(at: 0, among: [1, 2]) == .one(0))
    #expect(TripOrder.placing(at: 2, among: [1, 2]) == .one(3))
    #expect(TripOrder.placing(at: 1, among: [1, 1]) == .renumbered([1, 2, 3]))
}

@MainActor
@Test func aDeletedTaskIsNeverReadAgain() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    let tasks = desk(trip, context)
    let hotel = try #require(tasks.add("Hotel"))
    tasks.delete(hotel)
    #expect(TripTaskBoard([hotel]).isEmpty)
    #expect(tasks.toggle(hotel) == nil)
}

@MainActor
@Test func deletingATripDeletesItsTasks() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    desk(trip, context).add("Hotel")
    TripWishDesk(context: context, container: nil).add(TripWishDraft(title: "Porto"))
    context.delete(trip)
    try context.save()
    #expect(try context.count(for: SharedTripTask.fetchRequest()) == 0)
    #expect(try context.count(for: SharedTripWish.fetchRequest()) == 1)
}

@MainActor
@Test func whatsLeftToArrangeStaysOutOfThePDF() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    let before = ItineraryDocument(trip: trip, asOf: day(5, 20))
    desk(trip, context).add("Zanzibar hotel")
    let after = ItineraryDocument(trip: trip, asOf: day(5, 20))
    #expect(String(describing: before) == String(describing: after))
    #expect(!String(describing: after).contains("Zanzibar"))
}

@MainActor
@Test func sharedChangesSayWhatWasArranged() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    let task = try #require(desk(trip, context).add("Hotel in Rome"))
    task.notes = "Door code 9"
    func action(_ kind: SharedChangeKind, _ properties: Set<String> = []) -> String? {
        TripTrackerModule.describeSharedChange(task, SharedObjectChange(kind: kind, updatedProperties: properties))?.action
    }
    #expect(action(.inserted) == "added Hotel in Rome to what's left to arrange")
    #expect(action(.updated, ["title"]) == "changed Hotel in Rome")
    #expect(action(.updated, ["notes"]) == "changed Hotel in Rome")
    #expect(action(.updated, ["sortOrder"]) == nil, "Putting the list in order isn't news")
    #expect(action(.deleted) == "removed Hotel in Rome from what's left to arrange")
    #expect(action(.updated, ["completedAt"]) == "unticked Hotel in Rome")
    task.completedAt = .now
    #expect(action(.updated, ["completedAt"]) == "ticked off Hotel in Rome")

    // The trip changes along with its list, and says nothing about it.
    #expect(TripTrackerModule.describeSharedChange(trip, SharedObjectChange(kind: .updated, updatedProperties: ["tasks"])) == nil)
}
