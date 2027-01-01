import Core
import CoreData
import Foundation
import Testing
@testable import TripTracker

private func calendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}

private func date(_ key: String) -> Date { TripDay(key: key)!.date(in: calendar()) }

// MARK: - Lengths

@Test func eachLengthStartsFromDatesToSuitIt() {
    func dates(_ length: TripLength, from key: String) -> [String] {
        let dates = length.defaultDates(asOf: date(key).addingTimeInterval(20 * 3600), calendar: calendar())
        return [TripDay(dates.start, in: calendar()).key, TripDay(dates.end, in: calendar()).key]
    }
    // Wednesday 20 May 2026.
    #expect(dates(.quick, from: "2026-05-20") == ["2026-05-23", "2026-05-23"])
    #expect(dates(.weekend, from: "2026-05-20") == ["2026-05-22", "2026-05-24"])
    #expect(dates(.long, from: "2026-05-20") == ["2026-05-23", "2026-05-29"])
    // On the day itself it's next week's, never a trip that has already begun.
    #expect(dates(.weekend, from: "2026-05-22") == ["2026-05-29", "2026-05-31"])
    #expect(dates(.weekend, from: "2026-05-23") == ["2026-05-29", "2026-05-31"])
}

@MainActor
@Test func aLengthThisBuildDoesntKnowReadsAsAWeekend() throws {
    let context = try makeContext()
    let wish = SharedTripWish(list: SharedTripWishList(context: context, name: ""), title: "Porto", length: .long)
    wish.lengthRaw = "sabbatical"
    #expect(wish.length == .weekend)
    #expect(TripWishShelf([wish]).entries(.weekend).map(\.title) == ["Porto"])
}

// MARK: - The shelf

@Test func groupsNameTheirFirstFew() {
    let titles = ["Porto", "Bruges", "Ghent", "Turin", "Lyon"]
    let shelf = TripWishShelf(titles.enumerated().map { index, title in
        TripWishEntry(id: title, title: title, length: .weekend, sortOrder: Double(index))
    })
    #expect(shelf.groups.map(\.length) == [.quick, .weekend, .long], "All three, always")
    #expect(shelf.groups.map(\.entries.count) == [0, 5, 0])
    #expect(shelf.groups[1].summary() == "Porto, Bruges, Ghent")
    #expect(shelf.groups[1].summary(limit: 5) == "Porto, Bruges, Ghent, Turin, Lyon")
    #expect(shelf.groups[0].summary() == "There and back in a day")
}

// MARK: - The desk

@MainActor
@Test func ideasAreAddedMovedReorderedAndDeleted() throws {
    let context = try makeContext()
    let desk = TripWishDesk(context: context, container: nil)
    func titles(_ length: TripLength) throws -> [String] {
        TripWishShelf(try context.fetch(SharedTripWish.fetchRequest())).entries(length).map(\.title)
    }
    #expect(desk.add(TripWishDraft(title: " ")) == nil)
    let porto = try #require(desk.add(TripWishDraft(title: " Porto ", notes: "In spring")))
    desk.add(TripWishDraft(title: "Bruges"))
    desk.add(TripWishDraft(title: "Ghent"))
    desk.add(TripWishDraft(title: "Patagonia", length: .long))
    #expect(try titles(.weekend) == ["Porto", "Bruges", "Ghent"])
    #expect(porto.notes == "In spring")

    desk.move(in: .weekend, from: [2], to: 0)
    #expect(try titles(.weekend) == ["Ghent", "Porto", "Bruges"])

    desk.move(porto, to: .long)
    #expect(try titles(.long) == ["Patagonia", "Porto"], "Last in its new group")

    var draft = TripWishDraft(porto)
    draft.length = .quick
    draft.link = "example.com"
    desk.apply(draft, over: TripWishDraft(porto), to: porto)
    #expect(try titles(.quick) == ["Porto"])
    #expect(porto.link == "example.com")

    desk.delete(porto)
    #expect(try titles(.quick).isEmpty)
    #expect(TripWishShelf([porto]).entries(.quick).isEmpty, "A deleted one is never read")
    #expect(!context.hasChanges, "Every one of these saves")
}

@MainActor
@Test func everyIdeaGoesOnOneListThatSharingHandsOver() throws {
    let context = try makeContext()
    let desk = TripWishDesk(context: context, container: nil)
    let porto = try #require(desk.add(TripWishDraft(title: "Porto")))
    let long = try #require(desk.add(TripWishDraft(title: "Patagonia", length: .long)))
    let list = try #require(porto.list)
    #expect(long.list == list)
    #expect(TripWishListResolver.own(in: context, container: nil) == list)
    #expect(try context.count(for: SharedTripWishList.fetchRequest()) == 1)

    // Two devices each made one before syncing: both settle on the older.
    let older = SharedTripWishList(context: context, name: "Trip Ideas", asOf: list.createdAt.addingTimeInterval(-60))
    #expect(try #require(desk.add(TripWishDraft(title: "Lyon"))).list == older)
    #expect(TripWishShelf(try context.fetch(SharedTripWish.fetchRequest())).entries(.weekend).count == 2, "Both lists' show")
}

@MainActor
@Test func savingAnIdeaKeepsWhatSomeoneElseChangedMeanwhile() throws {
    let context = try makeContext()
    let desk = TripWishDesk(context: context, container: nil)
    let porto = try #require(desk.add(TripWishDraft(title: "Porto", notes: "In spring")))
    let original = TripWishDraft(porto)
    var draft = original
    draft.link = "example.com"
    porto.notes = "In autumn"
    porto.length = .long
    desk.apply(draft, over: original, to: porto)
    #expect(porto.link == "example.com")
    #expect(porto.notes == "In autumn")
    #expect(porto.length == .long)
}

@MainActor
@Test func aSharedListSaysWhatChanged() throws {
    let context = try makeContext()
    let wish = try #require(TripWishDesk(context: context, container: nil).add(TripWishDraft(title: "Porto", notes: "Secret")))
    let list = try #require(wish.list)
    func said(_ object: NSManagedObject, _ kind: SharedChangeKind, _ properties: Set<String> = []) -> String? {
        TripTrackerModule.describeSharedChange(object, SharedObjectChange(kind: kind, updatedProperties: properties))?.action
    }
    #expect(said(wish, .inserted) == "added Porto to the weekend trips")
    #expect(said(wish, .updated, ["lengthRaw", "sortOrder"]) == "moved Porto to the weekend trips")
    #expect(said(wish, .updated, ["notes"]) == "changed Porto")
    #expect(said(wish, .updated, ["sortOrder"]) == nil)
    #expect(said(wish, .deleted) == "removed Porto from the trip ideas")
    #expect(said(list, .updated, ["wishes"]) == nil)
    let shared = TripTrackerModule.describeSharedChange(list, SharedObjectChange(kind: .inserted))
    #expect(shared?.rootTitle == "Trip Ideas")
    #expect(shared?.rootID == list.objectID)
}

@MainActor
@Test func anIdeaThatCantBeChangedIsNeverRenumbered() throws {
    let context = try makeContext()
    let list = SharedTripWishList(context: context, name: "")
    let group = ["A", "B", "C"].map { SharedTripWish(list: list, title: $0, length: .weekend) }
    // All at the same number, so any move has to number them afresh.
    TripOrder.move(group, from: 2, to: 1, canChange: { $0.title != "A" })
    #expect(group.map(\.sortOrder) == [0, 0, 0])
    TripOrder.move(group, from: 2, to: 1)
    #expect(group.map(\.sortOrder) == [1, 3, 2])
}

@Test func aPickedPlaceNamesAnIdeaThatHasNoName() {
    let place = PickedPlace(name: "Porto", address: "Portugal", latitude: 41.1, longitude: -8.6)
    var draft = TripWishDraft()
    draft.pick(place)
    #expect(draft.title == "Porto")
    #expect(draft.destination == "Porto, Portugal")
    #expect(draft.latitude == 41.1)
    draft.title = "Long lunch"
    draft.clearPlace()
    #expect(draft.latitude == nil)
    draft.pick(place)
    #expect(draft.title == "Long lunch")
}

// MARK: - Planning one

@MainActor
@Test func planningAnIdeaTurnsItIntoATripInOneSave() throws {
    let context = try makeContext()
    let desk = TripWishDesk(context: context, container: nil)
    let wish = try #require(desk.add(TripWishDraft(
        title: "Porto", destination: "Porto, Portugal", latitude: 41.1, longitude: -8.6,
        length: .weekend, link: "example.com/porto", notes: "Go in spring"
    )))

    let draft = TripDraft(planning: wish, asOf: date("2026-05-20"), calendar: calendar())
    #expect(draft.startDate == date("2026-05-22"))
    #expect(draft.endDate == date("2026-05-24"))
    #expect(draft.notes == "Go in spring\nexample.com/porto", "A trip has no link, so it isn't lost")
    // Cancelling is all of that and nothing more.
    #expect(!context.hasChanges)
    #expect(try context.count(for: SharedTripWish.fetchRequest()) == 1)

    var saves = 0
    let token = NotificationCenter.default.addObserver(forName: .NSManagedObjectContextDidSave, object: context, queue: nil) { _ in
        MainActor.assumeIsolated { saves += 1 }
    }
    defer { NotificationCenter.default.removeObserver(token) }
    let trip = draft.save(to: nil, in: context, removing: wish, calendar: calendar())
    #expect(saves == 1)
    #expect(trip.title == "Porto")
    #expect(trip.destination == "Porto, Portugal")
    #expect(trip.latitude == 41.1)
    #expect(trip.startDate == date("2026-05-22"))
    #expect(try context.count(for: SharedTripWish.fetchRequest()) == 0)
    #expect(try context.count(for: SharedTrip.fetchRequest()) == 1)
}

@MainActor
@Test func savingAnExistingTripKeepsItAndItsPlan() throws {
    let context = try makeContext()
    let trip = makeRome(in: context)
    let late = addItem("Last day", to: trip, in: context, day: 8)
    let idea = addItem("Maybe", to: trip, in: context, day: -1)
    try context.save()

    var draft = TripDraft(trip)
    draft.title = " Rome "
    draft.endDate = day(6, 9)
    #expect(draft.save(to: trip, in: context) == trip)
    #expect(trip.title == "Rome")
    #expect(late.dayIndex == 3)
    #expect(idea.isUnassigned)
    #expect(try context.count(for: SharedTrip.fetchRequest()) == 1)
}

// MARK: - The seed

@MainActor
@Test func theSeedHasThingsToArrangeAndIdeasOfEveryLength() throws {
    let context = try makeContext()
    TripDebugSeed.run(context: context, asOf: day(5, 20))
    TripDebugSeed.run(context: context, asOf: day(5, 20))
    let board = TripTaskBoard(try context.fetch(SharedTripTask.fetchRequest()))
    #expect(board.open.count == 3)
    #expect(board.done.count == 1)
    #expect(board.overdueCount(on: TripDay(day(5, 20))) == 1)
    let shelf = TripWishShelf(try context.fetch(SharedTripWish.fetchRequest()))
    #expect(shelf.groups.map(\.entries.count) == [1, 4, 1])
}
