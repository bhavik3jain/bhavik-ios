import Core
import Foundation

public extension ParcelTrackerModule {
    /// The Home Screen widget's lines: what's on the way, soonest first.
    @MainActor
    static func widgetLines(parcels: [Parcel]) -> [WidgetLine] {
        parcels
            .filter { !$0.status.isSettled }
            .sorted { ($0.estimatedDelivery ?? .distantFuture) < ($1.estimatedDelivery ?? .distantFuture) }
            .prefix(3)
            .map { WidgetLine($0.name.isEmpty ? $0.trackingNumber : $0.name, value: $0.status.displayName) }
    }
}
