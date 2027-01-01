import CoreData
import Foundation

/// Which balances still want looking at this month.
///
/// Goes by `balanceUpdatedAt`, which confirming an unchanged balance moves as
/// well, so an account that earned nothing can still be ticked off.
public enum PointsMonthCheck {
    /// Not updated or confirmed since the month began.
    public static func isDue(_ updatedAt: Date, asOf now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let start = calendar.dateInterval(of: .month, for: now)?.start else { return false }
        return updatedAt < start
    }

    /// Those accounts, longest unchecked first. One a partner has just deleted
    /// can still be in a fetch for a moment, and reading it crashes.
    public static func due(_ accounts: [SharedPointsAccount], asOf now: Date = .now, calendar: Calendar = .current) -> [SharedPointsAccount] {
        accounts
            .filter { !$0.isDeleted && $0.managedObjectContext != nil && isDue($0.balanceUpdatedAt, asOf: now, calendar: calendar) }
            .sorted { $0.balanceUpdatedAt < $1.balanceUpdatedAt }
    }
}

public extension SharedPointsAccount {
    /// "Still the same": moves the date and nothing else.
    func confirmBalance(asOf now: Date = .now) {
        recordBalance(balance, asOf: now)
    }
}
