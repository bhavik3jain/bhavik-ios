import Core
import Foundation
import Testing
@testable import TodoTracker

private let cal = {
    var calendar = calendar(firstWeekday: 2)
    calendar.locale = Locale(identifier: "en_US")
    return calendar
}()
private let now = day("2026-12-24").date(in: cal).addingTimeInterval(12 * 3_600)

private func entry(_ title: String, _ key: String?, order: Double = 1, done: Date? = nil) -> TodoEntry {
    TodoEntry(id: title, title: title, day: key.map(day), sortOrder: order, completedAt: done, createdAt: .distantPast)
}

private func tile(_ entries: [TodoEntry]) -> HomeTile { TodoTile.make(entries, asOf: now, calendar: cal) }

@Test func theTileOffersTheFirstThreeToTickOff() {
    let tile = tile([
        entry("Call plumber", "2026-12-24", order: 1),
        entry("Library cards", "2026-12-24", order: 2),
        entry("Return kettle", "2026-12-22"),
        entry("Buy stamps", "2026-12-24", order: 3),
        entry("Post parcel", "2026-12-24", done: now),
        entry("Paint fence", nil),
    ])
    guard case .checks(let checks, let footer) = tile.small.detail else { Issue.record("No checks"); return }
    #expect(checks.map(\.id) == ["Return kettle", "Call plumber", "Library cards"])
    #expect(checks.map(\.isLate) == [true, false, false])
    #expect(footer == "1 overdue")
    #expect(tile.top.aside == "1 overdue")
    #expect(tile.wide.figure == .init("4", "to go"))
    #expect(tile.wide.detail == .progress(LookProgress(done: 1, total: 5)))
    #expect(tile.fact == "1 overdue")
}

@Test func nothingDueShowsWhatIsNext() {
    let tile = tile([entry("Post parcel", "2026-12-24", done: now), entry("Order film", "2026-12-27"), entry("Call plumber", "2026-12-26")])
    #expect(tile.state == .quiet)
    #expect(tile.top.title == "All done")
    #expect(tile.top.subtitle == "1 ticked off today")
    #expect(tile.top.detail == .rows([.init("Saturday", "Call plumber", emphasizesValue: true)]))
    #expect(tile.wide.detail == .button("Add", .add()))
}

@Test func anEmptyListOffersTheFirstOne() {
    #expect(tile([]).state == .unused)
    #expect(tile([]).top.detail == .button("Add a to-do", .add()))
    #expect(tile([entry("Paint fence", nil)]).state == .quiet, "Something at some point is still something")
}
