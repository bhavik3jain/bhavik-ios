import Core
import CoreData
import SwiftUI

public extension FuelTrackerModule {
    /// Fuel on the home screen: the car filled last.
    @MainActor
    static func homeTile(vehicles: [SharedVehicle], asOf now: Date, calendar: Calendar = .current) -> HomeTile {
        // `fleet` puts it first.
        guard let summary = VehicleSummary.fleet(vehicles).first,
              let vehicle = vehicles.first(where: { $0.objectID == summary.id })
        else {
            return .prompt(.unused, name: "Fuel", title: "No cars yet", message: "Mileage and what you pay for it", button: "Add a car", shortButton: "Add", action: .add("car"), fact: "No cars yet")
        }
        let name = summary.name.isEmpty ? "Car" : summary.name
        guard let filled = summary.lastFillUp else {
            return .prompt(.quiet, name: "Fuel", title: name, message: "No fill-ups yet", smallMessage: "No fill-ups yet", button: "Add a fill-up", shortButton: "Add", fact: "No fill-ups yet")
        }
        let when = "Filled \(TileDay.inSentence(filled, asOf: now, calendar: calendar))"
        let price = vehicle.orderedFillUps.last.map(\.pricePerGallon).flatMap { $0 > 0 ? $0 : nil }
        let priceText = price.map { $0.formatted(.currency(code: "USD").precision(.fractionLength(2))) } ?? ""
        let points = FuelStatistics.mpgPoints(for: vehicle.orderedFillUps).suffix(8).map(\.mpg)
        let mpg = summary.averageMPG.map { HomeTile.Figure(VehicleSummary.mpgText($0), "mpg") }
        let bars = HomeTile.Detail.bars(points, caption: priceText.isEmpty ? nil : .init(priceText, "a gallon"))
        return HomeTile(
            top: .init(eyebrow: "Fuel", title: name, subtitle: when, figure: mpg, detail: points.isEmpty ? .button("Add a fill-up", .add()) : bars),
            small: points.isEmpty
                ? .init(eyebrow: "Fuel", title: name, subtitle: when, detail: .button("Add a fill-up", .add()))
                : .init(eyebrow: name, subtitle: when, figure: mpg, detail: bars),
            wide: .init(detail: .rows([
                .init(name, mpg.map { "\($0.value) \($0.unit)" } ?? ""),
                .init(when, priceText.isEmpty ? "" : "\(priceText) a gallon"),
            ])),
            fact: mpg.map { "\($0.value) \($0.unit)" } ?? when
        )
    }

    /// A fill-up of the car that's open in Fuel, or of the one filled last; a
    /// new car when there is none, or when `what` is "car".
    @MainActor
    @ViewBuilder
    static func addView(_ what: String = "", vehicles: [SharedVehicle], context: NSManagedObjectContext, container: NSPersistentCloudKitContainer) -> some View {
        Group {
            if what != "car", let vehicle = vehicleToFill(vehicles) {
                AddFillUpView(vehicle: vehicle)
            } else {
                NewVehicleView()
            }
        }
        .environment(\.managedObjectContext, context)
        .environment(\.fuelPersistentContainer, container)
    }

    @MainActor
    private static func vehicleToFill(_ vehicles: [SharedVehicle]) -> SharedVehicle? {
        let fleet = VehicleSummary.fleet(vehicles)
        let open = UserDefaults.standard.string(forKey: selectedVehicleDefaultsKey)
        let id = (fleet.first { $0.name == open } ?? fleet.first)?.id
        return vehicles.first { $0.objectID == id }
    }
}

private struct NewVehicleView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @State private var name = ""
    @FocusState private var isTyping: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        SheetStack {
            ModuleForm {
                TextField("Name", text: $name)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit(save)
            }
            .phonePage()
            .navigationTitle("New Car")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add", action: save).disabled(trimmed.isEmpty) }
            }
            .onAppear { isTyping = true }
        }
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        _ = SharedVehicle(context: context, name: trimmed)
        try? context.saveIfNeeded()
        dismiss()
    }
}
