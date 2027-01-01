import Core
import Foundation

public extension PointsTrackerModule {
    /// The Home Screen widget's lines: what's about to expire, soonest first,
    /// then the household's total.
    @MainActor
    static func widgetLines(accounts: [SharedPointsAccount], asOf now: Date) -> [WidgetLine] {
        guard !accounts.isEmpty else { return [] }
        let expiring = PointsSummary.expiringSoon(accounts, asOf: now).prefix(2).map { account in
            WidgetLine(account.displayName, value: account.expiresAt?.formatted(.dateTime.month(.abbreviated).day()) ?? "")
        }
        // With nothing expiring the total is already the headline.
        return expiring + [expiring.isEmpty
            ? WidgetLine(counted(accounts.count, "account"))
            : WidgetLine("Total", value: PointsTotal(accounts).summary)]
    }
}
