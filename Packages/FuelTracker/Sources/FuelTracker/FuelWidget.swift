import Core
import Foundation

public extension FuelTrackerModule {
    /// The Home Screen widget's lines: each car and when it was last filled.
    @MainActor
    static func widgetLines(vehicles: [SharedVehicle]) -> [WidgetLine] {
        VehicleSummary.fleet(vehicles).prefix(3).map { summary in
            WidgetLine(summary.name, value: summary.lastFillUp.map { "Filled \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? "")
        }
    }
}
