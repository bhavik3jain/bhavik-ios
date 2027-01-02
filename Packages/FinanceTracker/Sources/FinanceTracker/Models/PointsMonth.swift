import CoreData
import Foundation

// MARK: - A month's balances

public extension SharedFinanceMonth {
    /// Every row for `account` in this month, the one to show first. More
    /// than one when two devices each started the month, in this month or in
    /// its not yet folded twin; see `FinanceFold`.
    private func pointsRows(for account: SharedFinancePointsAccount) -> [SharedFinancePointsBalance] {
        FinanceFold.live(account.balances)
            .filter { $0.month?.isDeleted == false && $0.month?.yearMonth == yearMonth }
            .sorted(by: FinanceFold.Tiebreak.local.pointsBalances)
    }

    func pointsBalance(for account: SharedFinancePointsAccount) -> SharedFinancePointsBalance? {
        pointsRows(for: account).first
    }

    /// The balance entered for `account` this month; nil until there is one,
    /// which a zero someone typed is not.
    func points(for account: SharedFinancePointsAccount) -> Int? {
        pointsBalance(for: account).flatMap { $0.edited ? $0.amount : nil }
    }

    /// Enters a balance. Every copy of the row takes it: written to one, the
    /// other's older and larger figure would be the one shown.
    func setPoints(_ amount: Int, for account: SharedFinancePointsAccount) {
        // A balance is an object of its own, so changing one tells nobody
        // watching the month: a row went on offering No Change, and Close
        // stayed greyed out, until the field was left and the month saved.
        objectWillChange.send()
        let rows = pointsRows(for: account)
        guard !rows.isEmpty else {
            _ = SharedFinancePointsBalance(account: account, month: self, amount: amount, edited: true)
            return
        }
        for row in rows {
            // Only what differs, so saying the same thing twice uploads nothing.
            if row.amount != amount { row.amount = amount }
            if !row.edited { row.edited = true }
        }
    }

    /// Takes an entry back: emptying the field undoes a mistaken No Change.
    /// Nothing in a closed month, which has no "still to do" to go back to.
    func clearPoints(for account: SharedFinancePointsAccount) {
        guard !isClosed else { return }
        objectWillChange.send()
        for row in pointsRows(for: account) {
            if row.edited { row.edited = false }
            if row.amount != 0 { row.amount = 0 }
        }
    }
}

// MARK: - Progress

/// How far along a month is: its balances and prices, its points accounts,
/// and its card charges checked against their statements.
///
/// Counted apart because they answer different questions. Whether the net
/// worth is real (`FinanceHome.reportedMonth`, the report's "not finished")
/// depends on the money alone, and points aren't money: counted in there, a
/// month with every balance in would have headlined the month before until
/// the last airline was looked up.
public struct MonthChecklist: Equatable, Sendable {
    public var balances: MonthProgress
    public var points: MonthProgress
    public var charges: MonthProgress

    public init(balances: MonthProgress, points: MonthProgress, charges: MonthProgress = MonthProgress(updated: 0, total: 0)) {
        self.balances = balances
        self.points = points
        self.charges = charges
    }

    public var updated: Int { balances.updated + points.updated + charges.updated }
    public var total: Int { balances.total + points.total + charges.total }
    public var fraction: Double { total == 0 ? 1 : Double(updated) / Double(total) }

    /// "3 of 13 updated", with "· 2 of 6 points" and "· 14 of 38 verified"
    /// when there are any.
    public var label: String {
        var parts = [balances.label]
        if points.total > 0 { parts.append("\(points.updated) of \(points.total) points") }
        if charges.total > 0 { parts.append("\(charges.updated) of \(charges.total) verified") }
        return parts.joined(separator: " · ")
    }
}

public extension MonthRollover {
    /// An unedited balance for every open points account, for a month just made.
    internal static func startPoints(in month: SharedFinanceMonth, household: SharedFinanceHousehold) {
        for account in household.sortedPointsAccounts where !account.isArchived {
            _ = SharedFinancePointsBalance(account: account, month: month, amount: 0, edited: false)
        }
    }

    /// The accounts the month's entry screen lists: those entered this
    /// month, and while it's open every open one. A month closed before an
    /// account was added doesn't mention it.
    static func pointsAccounts(in month: SharedFinanceMonth) -> [SharedFinancePointsAccount] {
        (month.household?.sortedPointsAccounts ?? []).filter {
            month.points(for: $0) != nil || (!month.isClosed && !$0.isArchived)
        }
    }

    /// The accounts the month counts: entered this month, or still to be.
    /// Still to be are the ones it was started with, and in the latest month
    /// any open account at all: two devices offline can start a month and add
    /// an account without seeing each other. An earlier month left open isn't
    /// asked about an account added since, and a closed one about nothing.
    private static func countedPoints(in month: SharedFinanceMonth) -> [SharedFinancePointsAccount] {
        let isLatest = month.household?.latestMonth?.yearMonth == month.yearMonth
        return pointsAccounts(in: month).filter { isLatest || month.pointsBalance(for: $0) != nil }
    }

    /// Accounts with no balance yet this month, which keep it from being
    /// finished. Never any in a closed month.
    static func missingPoints(in month: SharedFinanceMonth) -> [SharedFinancePointsAccount] {
        countedPoints(in: month).filter { month.points(for: $0) == nil }
    }

    static func pointsProgress(of month: SharedFinanceMonth) -> MonthProgress {
        let counted = countedPoints(in: month)
        return MonthProgress(updated: counted.count { month.points(for: $0) != nil }, total: counted.count)
    }

    static func checklist(of month: SharedFinanceMonth, live: MetalPrices? = nil) -> MonthChecklist {
        MonthChecklist(balances: progress(of: month, live: live), points: pointsProgress(of: month), charges: chargesProgress(of: month))
    }

    /// What "No Change" takes: the last balance entered before `month`.
    static func previousPoints(for account: SharedFinancePointsAccount, in month: SharedFinanceMonth) -> FinancePointsFigure? {
        month.period.flatMap(account.figure(before:))
    }

    /// The missing ones "No Change for the Rest" would fill. An account never
    /// given a balance isn't one: there is nothing for it not to have changed from.
    static func unchangeablePoints(in month: SharedFinanceMonth) -> [SharedFinancePointsAccount] {
        missingPoints(in: month).filter { previousPoints(for: $0, in: month) != nil }
    }

    /// Says every missing balance with a figure before it hasn't changed.
    static func confirmUnchangedPoints(in month: SharedFinanceMonth) {
        for account in unchangeablePoints(in: month) {
            guard let previous = previousPoints(for: account, in: month) else { continue }
            month.setPoints(previous.amount, for: account)
        }
    }

    /// "Still to update: Harbor Hotels and Travel Card.", or nil when every
    /// points account is done. Two people's accounts of one name are told
    /// apart by whose they are.
    static func missingPointsText(in month: SharedFinanceMonth) -> String? {
        let missing = missingPoints(in: month)
        guard !missing.isEmpty else { return nil }
        let names = missing.map(\.displayName)
        let labels = zip(missing, names).map { account, name in
            guard names.count(where: { $0 == name }) > 1, let owner = account.owner?.name else { return name }
            return "\(name) (\(owner))"
        }
        return "Points still to update: \(ListFormatter.localizedString(byJoining: labels)). Enter each balance, or choose No Change."
    }

    /// Closes the month at `prices`: the live ones it's been valued at become
    /// its own (see `MetalPriceFeed` for why not before). Refused, changing
    /// nothing, while a points account is still to update or a card charge
    /// still to verify.
    @discardableResult
    static func finish(_ month: SharedFinanceMonth, prices: MetalPrices, asOf now: Date = .now) -> Bool {
        guard canFinish(month) else { return false }
        month.goldPricePerOz = prices.gold
        month.silverPricePerOz = prices.silver
        month.close(asOf: now)
        return true
    }

    /// Puts a balance typed in the account's editor where it belongs: the
    /// latest month, started if there is none yet. With nothing typed an
    /// account still joins an open month, as not yet updated, but never a
    /// closed one, which would have something missing from then on.
    static func recordPoints(_ typed: Int?, for account: SharedFinancePointsAccount, in household: SharedFinanceHousehold, asOf now: Date = .now) {
        let month = household.latestMonth ?? startFirstMonth(in: household, asOf: now)
        if let typed {
            month.setPoints(typed, for: account)
        } else if !month.isClosed, !account.isArchived, month.pointsBalance(for: account) == nil {
            _ = SharedFinancePointsBalance(account: account, month: month, amount: 0, edited: false)
        }
    }
}
