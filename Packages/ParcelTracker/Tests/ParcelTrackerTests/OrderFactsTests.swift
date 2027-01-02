import Core
import Foundation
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
@Test func theNearestOrderLeadsAndDeliveredOnesAreNotComing() {
    let coming = OrderFacts.coming([order("Rug", .pending), order("Kettle", .delivered), order("Lamp", .inTransit, in: 4), order("Mug", .outForDelivery, in: 0)], asOf: now)
    #expect(coming.map(\.name) == ["Mug", "Lamp", "Rug"])
}

@MainActor
@Test func anOrderPastItsEstimateGivesNoDay() {
    #expect(OrderFacts(parcel: order("Lamp", .inTransit, in: -2), now: now).dueText.isEmpty)
    #expect(OrderFacts(parcel: order("Lamp", .inTransit, in: 1), now: now).dueText == "Tomorrow")
}

@MainActor
@Test func anOrderWithNoNameGoesByItsNumberAndTroubleIsInWords() {
    let parcel = order("", .exception)
    let facts = OrderFacts(parcel: parcel, now: now)
    #expect(facts.name == "TEST-")
    #expect(facts.status == "Needs a look")
    #expect(facts.carrier == "UPS · Set by hand")
    #expect(facts.progress == LookProgress(done: 2, total: 4))
}
