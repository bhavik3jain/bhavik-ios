import Core
import CoreData
import Foundation

public extension FinanceTrackerModule {
    /// The Home Screen widget's lines: where the month's money went. Spending
    /// only, as in the hub's row; no balance or net worth goes on a Home Screen.
    @MainActor
    static func widgetLines(months: [SharedFinanceMonth], container: NSPersistentCloudKitContainer?) -> [WidgetLine] {
        guard let latest = FinanceHome.latestMonth(months, container: container) else { return [] }
        return SpendingSummary.byCategory(FinanceHome.transactions(in: latest)).prefix(3).map {
            WidgetLine($0.name, value: FinanceFormat.money($0.total))
        }
    }
}
