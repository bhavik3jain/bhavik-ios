import Core
import CoreData
import SwiftData
import SwiftUI

public enum FuelTrackerModule {
    public static let accent = ModuleAccent(name: "Fuel", color: Color(red: 0.06, green: 0.62, blue: 0.56))

    /// The white-on-accent symbol on the hub row, the Mac sidebar tile and
    /// its Overview card.
    public static let symbolName = "fuelpump.fill"

    /// Its tabs on the phone and, in the same order, the rows nested under it
    /// in the Mac sidebar. The first is where the module opens.
    public static let sections = [
        ModuleSection("vehicle", title: "Vehicle", systemImage: "car.fill"),
        ModuleSection("trends", title: "Trends", systemImage: "chart.xyaxis.line"),
        ModuleSection("garage", title: "Garage", systemImage: "building.2.fill"),
    ]

    /// The vehicle the module last opened on, by name.
    ///
    /// Unlike `TVTrackerModule.apiKeyDefaultsKey` and the FedEx keys — whose
    /// names say user defaults but which are really iCloud Keychain accounts —
    /// this one genuinely is `UserDefaults`.
    ///
    /// Stored by name rather than by an object identifier, which is not stable
    /// across a store rebuild or a reinstall. Name is already this module's
    /// de-facto vehicle identity: `FuellyImporter` both de-duplicates and looks
    /// up existing vehicles by it.
    public static let selectedVehicleDefaultsKey = "fuel.selectedVehicle"

    /// The original SwiftData models (`Vehicle`, `FuelEntry` — see `Vehicle`'s
    /// own doc comment in `SwiftDataVehicle.swift`), not the new Core Data
    /// ones (`SharedVehicle` and `SharedFuelEntry`) — this is what keeps them
    /// registered in `AppSchema.models` in `BhavikApp.swift`, so
    /// `FuelLegacyMigration` still has a store to read real vehicles from. Do
    /// NOT change this to the new Core Data types, and do NOT drop it from
    /// `AppSchema.models` — both are a later, human-gated step.
    public static var models: [any PersistentModel.Type] {
        [Vehicle.self, FuelEntry.self]
    }

    /// `context` is the module's own Core Data context — see
    /// `CloudSharedStore.makeContainer` and `BhavikApp.init()`, which builds it
    /// and passes it to this call at `HomeView.swift`'s `moduleContent(for:)`.
    /// Set on the environment here, at the top of the module's own view tree,
    /// rather than relying on the app shell having set it globally — every
    /// view below this one that reads `@Environment(\.managedObjectContext)`
    /// gets it from here.
    ///
    /// `container` is that same store's `NSPersistentCloudKitContainer`
    /// itself — the Share button and sharing-status badges (`VehicleLogView`,
    /// `GarageView`, `AddFillUpView`) need it to call `presentShareSheet` and
    /// `SharingStatusResolver`, which a context alone can't get them back to.
    /// See Core's `ModulePersistentContainers.swift`.
    ///
    /// `section` is the Mac sidebar's selection, which picks the section in
    /// place of the section pill; leave it nil on the phone.
    @MainActor
    public static func rootView(
        context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer,
        section: Binding<String>? = nil
    ) -> some View {
        FuelRootView(section: section)
            .environment(\.managedObjectContext, context)
            .environment(\.fuelPersistentContainer, container)
    }
}
