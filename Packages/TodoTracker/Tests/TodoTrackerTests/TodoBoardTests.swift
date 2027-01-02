import Foundation
import Testing
@testable import TodoTracker

private func entry(_ title: String, _ key: String? = nil, order: Double = 1, done: TimeInterval? = nil, created: TimeInterval = 0) -> TodoEntry {
    TodoEntry(
        id: title,
        title: title,
        day: key.map(day),
        sortOrder: order,
        completedAt: done.map(Date.init(timeIntervalSince1970:)),
        createdAt: Date(timeIntervalSince1970: created)
    )
}

/// Thursday, in a week from Monday the 21st.
private let today = day("2026-12-24")
private let thisWeek = TodoWeek(containing: today, calendar: calendar(firstWeekday: 2))

private func board(_ entries: [TodoEntry], week: TodoWeek = thisWeek) -> TodoBoard {
    TodoBoard(entries, week: week, today: today)
}

private extension TodoBoard {
    func on(_ key: String) -> Day { days.first { $0.day.key == key }! }
}

@Test func aDayShowsOpenInOrderThenDoneAsFinished() {
    let result = board([
        entry("c", "2026-12-25", order: 3),
        entry("late", "2026-12-25", order: 0, done: 200),
        entry("a", "2026-12-25", order: 1),
        entry("early", "2026-12-25", order: 9, done: 100),
        entry("tied, newer", "2026-12-25", order: 2, created: 20),
        entry("tied, older", "2026-12-25", order: 2, created: 10),
        entry("elsewhere", "2026-12-26"),
        entry("someday"),
    ])
    #expect(result.days.count == 7)
    #expect(result.on("2026-12-25").open.map(\.title) == ["a", "tied, older", "tied, newer", "c"])
    #expect(result.on("2026-12-25").done.map(\.title) == ["early", "late"])
}

@Test func aFullTieIsSettledTheSameWayEveryTime() {
    let entries = [entry("b", "2026-12-25"), entry("a", "2026-12-25"), entry("c", "2026-12-25")]
    #expect(board(entries).on("2026-12-25").open.map(\.id) == ["a", "b", "c"])
    #expect(board(entries.reversed()).on("2026-12-25").open.map(\.id) == ["a", "b", "c"])
}

@Test func overdueShowsUnderTodayAndNotItsOwnDay() {
    let result = board([
        entry("yesterday", "2026-12-23"),
        entry("tuesday, second", "2026-12-22", order: 2),
        entry("tuesday, first", "2026-12-22", order: 1),
        entry("weeks ago", "2026-11-30", order: 99),
        entry("today", "2026-12-24"),
        entry("tomorrow", "2026-12-25"),
    ])
    let now = result.on("2026-12-24")
    #expect(now.isToday)
    #expect(now.overdue.map(\.title) == ["weeks ago", "tuesday, first", "tuesday, second", "yesterday"])
    #expect(now.overdue.map(\.day?.key) == ["2026-11-30", "2026-12-22", "2026-12-22", "2026-12-23"], "The day it was planned for stays")
    #expect(now.open.map(\.title) == ["today"])
    #expect(result.on("2026-12-22").open.isEmpty && result.on("2026-12-23").open.isEmpty)
    #expect(result.days.filter { !$0.isToday }.allSatisfy { $0.overdue.isEmpty })
}

@Test func aPastWeekShowsThemWhereTheyWerePlanned() {
    let result = board([entry("missed", "2026-12-16"), entry("this week", "2026-12-22")], week: thisWeek.previous)
    #expect(!result.isCurrentWeek)
    #expect(result.on("2026-12-16").open.map(\.title) == ["missed"])
    #expect(result.days.allSatisfy { $0.overdue.isEmpty })
}

@Test func aWeekToComeHasNothingOverdue() {
    let result = board([entry("missed", "2026-12-16"), entry("planned", "2026-12-30")], week: thisWeek.next)
    #expect(result.days.allSatisfy { $0.overdue.isEmpty })
    #expect(result.on("2026-12-30").open.map(\.title) == ["planned"])
}

@Test func checkedOffItLeavesOverdueForItsPlannedDay() {
    let result = board([entry("caught up", "2026-12-22", done: 100)])
    #expect(result.on("2026-12-24").overdue.isEmpty)
    #expect(result.on("2026-12-22").done.map(\.title) == ["caught up"])
}

@Test func onlyAnEmptyDayGoneByIsCompact() {
    let result = board([entry("done", "2026-12-21", done: 1), entry("overdue", "2026-12-22")])
    #expect(result.days.filter(result.isCompact).map(\.day.key) == ["2026-12-22", "2026-12-23"], "An overdue one is under Today")
    #expect(result.blocks.map(\.count) == [1, 2, 1, 1, 1, 1], "Side by side they're shown together")
    #expect(result.blocks.flatMap { $0 } == result.days)
    let past = board([], week: thisWeek.previous)
    #expect(past.days.filter(past.isCompact).isEmpty)
}

@Test func somedayPutsDoneApartNewestFirst() {
    let someday = TodoSomeday([
        entry("second", order: 2), entry("first", order: 1),
        entry("done first", done: 100), entry("done last", done: 200),
        entry("planned", "2026-12-24"),
    ])
    #expect(someday.open.map(\.title) == ["first", "second"])
    #expect(someday.done.map(\.title) == ["done last", "done first"])
}

// MARK: - Order

@Test func placingRewritesOnlyTheOneMoved() {
    #expect(TodoOrder.placing(at: 1, among: [1, 2, 3]) == .one(1.5))
    #expect(TodoOrder.placing(at: 0, among: [1, 2]) == .one(0))
    #expect(TodoOrder.placing(at: 2, among: [1, 2]) == .one(3))
    #expect(TodoOrder.placing(at: 0, among: []) == .one(1))
}

@Test func noRoomBetweenTwoNumbersTheGroupAgain() {
    #expect(TodoOrder.placing(at: 1, among: [5, 5]) == .renumbered([1, 2, 3]), "The same number from two devices")
    #expect(TodoOrder.placing(at: 1, among: [1, 1.0.nextUp]) == .renumbered([1, 2, 3]))

    // Always dropping into the same gap runs out, but not soon.
    var upper = 2.0
    var goes = 0
    while case .one(let order) = TodoOrder.placing(at: 1, among: [1, upper]) {
        upper = order
        goes += 1
    }
    #expect(goes > 40)
}

// MARK: - Move

private let us = calendar(firstWeekday: 1)

@Test func moveOffersEveryPlaceButThisOne() {
    #expect(TodoMove.options(for: nil, today: today, calendar: us) == [
        .today(today), .tomorrow(day("2026-12-25")), .thisWeek(day("2026-12-26")),
        .nextWeek(day("2026-12-27")), .chooseDate,
    ], "With no day it goes to the start of next week")

    #expect(TodoMove.options(for: today, today: today, calendar: us) == [
        .tomorrow(day("2026-12-25")), .thisWeek(day("2026-12-26")),
        .nextWeek(day("2026-12-31")), .chooseDate, .someday,
    ], "Thursday's goes to next Thursday")
}

@Test func moveOffersTodayForAnOverdueOne() {
    let options = TodoMove.options(for: day("2026-12-15"), today: today, calendar: us)
    #expect(options.first == .today(today))
    #expect(options.contains(.nextWeek(day("2026-12-29"))))
}

@Test func nextWeekIsLeftOutForOneAlreadyThere() {
    let options = TodoMove.options(for: day("2026-12-31"), today: today, calendar: us)
    #expect(!options.contains { if case .nextWeek = $0 { true } else { false } })
}

@Test func theLastDayOfTheWeekHasNoDaysLeftToName() {
    let options = TodoMove.options(for: nil, today: day("2026-12-26"), calendar: us)
    #expect(!options.contains { if case .thisWeek = $0 { true } else { false } })
    #expect(options.contains(.tomorrow(day("2026-12-27"))))
}

// MARK: - From the hub

private func glance(_ entries: [TodoEntry]) -> TodoGlance {
    TodoGlance(entries, asOf: today.date(in: us).addingTimeInterval(50_000), calendar: us)
}

@Test func theHomeLineCountsWhatsLeft() {
    let threeToday = (1...3).map { entry("t\($0)", "2026-12-24") }
    let overdue = entry("old", "2026-12-01")
    #expect(glance(threeToday + [overdue]).homeDetail == "3 today · 1 overdue")
    #expect(glance(threeToday).homeDetail == "3 today")
    #expect(glance([overdue]).homeDetail == "1 overdue")
    #expect(glance([entry("someday"), entry("later", "2026-12-30")]).homeDetail == "Nothing today")
    #expect(glance([entry("done", "2026-12-24", done: 1), entry("old, done", "2026-12-01", done: 1)]).homeDetail == "Nothing today")
    #expect(glance([]).homeDetail == "Plan your week")
}

@Test func overdueComesFirstAtAGlance() {
    let result = glance([entry("today", "2026-12-24"), entry("old", "2026-12-20"), entry("older", "2026-12-10")])
    #expect(result.due.map(\.title) == ["older", "old", "today"])
}

@Test func aTitleIsTrimmedAndNeverBlank() {
    #expect(TodoDraft.title("  Buy stamps \n") == "Buy stamps")
    #expect(TodoDraft.title(" \n\t ") == nil)
    #expect(!TodoDraft(title: "  ").canSave)
    #expect(TodoDraft(title: "x").canSave)
}

@Test func eachLineFinishedInTheAddFieldIsAToDo() {
    #expect(TodoDraft.entry("Buy st") == ([], "Buy st"))
    #expect(TodoDraft.entry("Buy stamps\n") == (["Buy stamps"], ""))
    #expect(TodoDraft.entry("Milk\r\n Eggs \n\nBre") == (["Milk", "Eggs"], "Bre"), "Pasted")
    #expect(TodoDraft.entry("\n") == ([], ""))
    #expect(TodoDraft.entry("") == ([], ""))
}

@Test func aStripDaySaysWhatIsLeft() {
    let result = board([
        entry("late", "2026-12-22"),
        entry("now", "2026-12-24"),
        entry("finished", "2026-12-25", done: 100),
    ])
    #expect(result.on("2026-12-24").hasOpen)
    #expect(result.on("2026-12-24").spoken.hasSuffix("Today, 1 overdue, 1 to do"))
    #expect(!result.on("2026-12-25").hasOpen)
    #expect(result.on("2026-12-25").spoken.hasSuffix("nothing to do"))
}

@Test func aStripDayIsALetterAndANumber() {
    let locale = Locale(identifier: "en_US")
    #expect(TodoDayText.letter(today, calendar: calendar(firstWeekday: 2), locale: locale) == "T")
    #expect(TodoDayText.number(today, calendar: calendar(firstWeekday: 2), locale: locale) == "24")
}
