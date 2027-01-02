import Core
import CoreData
import Foundation
import ObjectiveC
import Testing
@testable import FuelTracker

private nonisolated(unsafe) var associatedContainerKey: UInt8 = 0

/// See `FuelTrackerTests`' own.
@MainActor
private func makeContext() -> NSManagedObjectContext {
    let container = CloudSharedStore.makeContainer(
        name: "FuelTileTests-\(UUID().uuidString)",
        model: FuelModel.make(),
        containerID: "iCloud.com.bhavikjain.trackers.tests",
        inMemory: true
    )
    objc_setAssociatedObject(container.viewContext, &associatedContainerKey, container, .OBJC_ASSOCIATION_RETAIN)
    return container.viewContext
}

@MainActor
@Test func theTileIsTheCarFilledLast() {
    let context = makeContext()
    let now = Date(timeIntervalSince1970: 1_790_000_000)
    func daysAgo(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: now)! }
    func fill(_ vehicle: SharedVehicle, _ days: Int, _ odometer: Int) {
        SharedFuelEntry(context: context, date: daysAgo(days), odometer: odometer, gallons: 10, pricePerGallon: 3.5, totalCost: 35).vehicle = vehicle
    }
    let (old, hatchback) = (SharedVehicle(context: context, name: "Old van"), SharedVehicle(context: context, name: "Hatchback"))
    fill(old, 40, 90_000)
    fill(hatchback, 15, 1_000)
    fill(hatchback, 1, 1_300)

    let tile = FuelTrackerModule.homeTile(vehicles: [old, hatchback], asOf: now)
    #expect(tile.top.title == "Hatchback")
    #expect(tile.top.subtitle == "Filled yesterday")
    #expect(tile.top.figure?.unit == "mpg")
    #expect(tile.top.figure?.value.hasPrefix("30") == true)
    #expect(tile.top.detail == .bars([30], caption: .init("$3.50", "a gallon")))
    #expect(tile.fact == "30.0 mpg")
}

@MainActor
@Test func aCarWithNoFillUpsAndNoCar() {
    let car = SharedVehicle(context: makeContext(), name: "Hatchback")
    let quiet = FuelTrackerModule.homeTile(vehicles: [car], asOf: .now)
    #expect(quiet.state == .quiet)
    #expect(quiet.top.detail == .button("Add a fill-up", .add()))
    let unused = FuelTrackerModule.homeTile(vehicles: [], asOf: .now)
    #expect(unused.state == .unused)
    #expect(unused.top.detail == .button("Add a car", .add("car")))
}

@MainActor
@Test func theCarSaysWhenItWasLastFilledAndWhere() {
    let context = makeContext()
    let now = Date(timeIntervalSince1970: 1_790_000_000)
    let car = SharedVehicle(context: context, name: "Hatchback")
    #expect(VehicleSummary.summarize(car).lastFillUpLine(asOf: now) == nil)
    let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
    SharedFuelEntry(context: context, date: yesterday, odometer: 41_200, gallons: 10, pricePerGallon: 3.5, totalCost: 35).vehicle = car
    #expect(VehicleSummary.summarize(car).lastFillUpLine(asOf: now) == "Filled yesterday at \(41_200.formatted()) mi")
}
