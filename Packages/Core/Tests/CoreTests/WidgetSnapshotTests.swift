import Foundation
import Testing
@testable import Core

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
}()

private func date(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
}

private func snapshot(asOf now: Date) -> WidgetSnapshot {
    let color = WidgetSnapshot.RGB(red: 0, green: 0.5, blue: 1)
    return .make(
        trackers: ["todo", "trips"].map { .init(id: $0, name: $0, symbolName: "circle", light: color, dark: color) },
        asOf: now,
        calendar: calendar
    ) { tracker, moment in
        .init(headline: "\(tracker.id) \(calendar.component(.day, from: moment)) \(calendar.component(.hour, from: moment))", lines: [])
    }
}

@Test func eachDayIsWorkedOutAsOfThatDay() {
    // Across the clocks going back on 1 November.
    let snapshot = snapshot(asOf: date(10, 30, 15))
    #expect(snapshot.days.count == 7)
    #expect(snapshot.day(at: date(10, 30, 23))?.details["todo"]?.headline == "todo 30 15")
    #expect(snapshot.day(at: date(10, 31))?.details["todo"]?.headline == "todo 31 0")
    #expect(snapshot.day(at: date(11, 2, 9))?.details["trips"]?.headline == "trips 2 0")
}

@Test func aSnapshotRunsOutRatherThanShowLastWeek() {
    let snapshot = snapshot(asOf: date(10, 30, 15))
    #expect(snapshot.expires == date(11, 6))
    #expect(snapshot.day(at: date(11, 5, 23)) != nil)
    #expect(snapshot.day(at: date(11, 6)) == nil)
    #expect(snapshot.changes(after: date(11, 4, 12)) == [date(11, 5), date(11, 6)])
}

@Test func onlySomethingNewIsWritten() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    let first = snapshot(asOf: date(10, 30, 15))
    #expect(WidgetSnapshot.read(from: file) == nil)
    #expect(first.write(to: file))
    #expect(!first.write(to: file))
    #expect(WidgetSnapshot.read(from: file) == first)
    #expect(snapshot(asOf: date(10, 31)).write(to: file))
    #expect(!first.write(to: nil))
}

@Test func aLinkNamesItsTracker() throws {
    #expect(TrackerLink.trackerID(try #require(TrackerLink.url("todo"))) == "todo")
    #expect(TrackerLink.trackerID(URL(string: "multitrack://tracker/")!) == nil)
    #expect(TrackerLink.trackerID(URL(string: "https://example.com/todo")!) == nil)
}
