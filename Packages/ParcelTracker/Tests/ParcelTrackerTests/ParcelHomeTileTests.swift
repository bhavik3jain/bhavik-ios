import Core
import Foundation
import SwiftData
import Testing
@testable import ParcelTracker

private let now = Date(timeIntervalSince1970: 1_790_000_000)

@MainActor
private func order(_ name: String, _ status: ParcelStatus, in days: Int? = nil) -> Parcel {
    let parcel = Parcel(trackingNumber: "TEST-\(name)", name: name, carrier: .ups)
    parcel.status = status
    parcel.estimatedDelivery = days.map { Calendar.current.date(byAdding: .day, value: $0, to: now)! }
    return parcel
}

@MainActor
@Test func theTileIsTheOrderNearlyHere() {
    let tile = ParcelTrackerModule.homeTile(
        parcels: [order("Bookshelf", .inTransit, in: 3), order("Desk lamp", .outForDelivery, in: 0), order("Kettle", .delivered)],
        asOf: now
    )
    #expect(tile.wide.title == "Desk lamp")
    #expect(tile.wide.figure == .init("Today"))
    #expect(tile.wide.detail == .progress(LookProgress(done: 3, total: 4)))
    #expect(tile.fact == "2 on the way")
    guard case .progress(_, let row) = tile.top.detail else { Issue.record("No progress"); return }
    #expect(row?.title == "Bookshelf")
}

@MainActor
@Test func aDateThatHasGoneByIsNotWhenItComes() {
    let tile = ParcelTrackerModule.homeTile(parcels: [order("Desk lamp", .exception, in: -2)], asOf: now)
    #expect(tile.wide.figure == nil)
    #expect(tile.wide.subtitle == "Needs a look")
}

@MainActor
@Test func nothingComingAndNeverAny() {
    #expect(ParcelTrackerModule.homeTile(parcels: [], asOf: now).state == .unused)
    #expect(ParcelTrackerModule.homeTile(parcels: [], hasArchived: true, asOf: now).state == .quiet, "Every one filed away isn't none ever")
    #expect(ParcelTrackerModule.homeTile(parcels: [order("Kettle", .delivered)], asOf: now).wide.detail == .button("Add order", .add()))
}
