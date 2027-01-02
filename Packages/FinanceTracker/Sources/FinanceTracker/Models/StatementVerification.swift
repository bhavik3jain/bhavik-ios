import Core
import Foundation

/// Ticking a card's charges off against its statement.
///
/// Goes by `cost`, what the statement says, not `actualCost`: a charge split
/// with a friend is on the statement in full, so the totals here are meant to
/// differ from the Spending screen's and match the bank's.
public enum StatementVerification {
    /// The cards with something to check in `period`. Archived ones too: a card
    /// closed since still has this month's statement. Cash accounts have no
    /// statement, and a card with no charges has nothing to tick.
    public static func cards(
        among accounts: [SharedFinanceAccount],
        transactions: [SharedFinanceTransaction],
        in period: YearMonth
    ) -> [SharedFinanceAccount] {
        let charged = Set(transactions.filter { $0.counts(in: period) }.compactMap(\.card))
        return accounts.filter { $0.category == .card && charged.contains($0) }
    }

    /// A card's charges counted in `period`, in statement order, oldest first.
    /// By `counts(in:)`, never the date: an Oct statement runs into November.
    public static func charges(
        of card: SharedFinanceAccount,
        among transactions: [SharedFinanceTransaction],
        in period: YearMonth
    ) -> [SharedFinanceTransaction] {
        transactions
            .filter { $0.card == card && $0.counts(in: period) }
            .sorted { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }
    }

    /// Whether an edit makes this a different line on the statement, so whoever
    /// ticked it off didn't check what it now says. Fixing its category or
    /// who owes what changes nothing the bank printed.
    public static func editChangesStatementLine(
        of transaction: SharedFinanceTransaction,
        date: Date,
        cost: Double,
        merchant: String,
        card: SharedFinanceAccount?
    ) -> Bool {
        FinanceCalendar.dayString(transaction.date) != FinanceCalendar.dayString(date)
            || abs(transaction.cost - cost) >= 0.005
            || MerchantSuggestions.key(transaction.merchant) != MerchantSuggestions.key(merchant)
            || transaction.card != card
    }
}

/// How far through one card's statement someone is.
public struct StatementProgress: Equatable, Sendable {
    public var total = 0
    public var verified = 0
    public var totalCost = 0.0
    public var verifiedCost = 0.0

    public init(_ charges: [SharedFinanceTransaction]) {
        for charge in charges {
            total += 1
            totalCost += charge.cost
            if charge.isVerified {
                verified += 1
                verifiedCost += charge.cost
            }
        }
    }

    public var fraction: Double { total == 0 ? 0 : Double(verified) / Double(total) }
    public var isComplete: Bool { total > 0 && verified == total }
}

public extension SharedFinanceTransaction {
    var isVerified: Bool { verifiedAt != nil }

    /// Leaves an already verified one's date alone, so a repeat tick or Mark All
    /// isn't a change to sync.
    func setVerified(_ verified: Bool, asOf now: Date = .now) {
        guard verified != isVerified else { return }
        // The month counts these, and nothing watching it hears of a change to
        // one of its charges: Close stayed greyed out after the last tick.
        household?.month(for: countedPeriod)?.objectWillChange.send()
        verifiedAt = verified ? now : nil
    }
}

// MARK: - Finishing a month

public extension MonthRollover {
    /// Everything that will be on a card's statement: not cash, which has none.
    private static func cardCharges(in month: SharedFinanceMonth) -> [SharedFinanceTransaction] {
        month.transactionsInMonth.filter { !$0.isGone && $0.card?.category == .card }
    }

    /// Card charges nobody has checked yet, which keep the month from being
    /// finished. Never any in a closed month.
    static func unverifiedCharges(in month: SharedFinanceMonth) -> [SharedFinanceTransaction] {
        month.isClosed ? [] : cardCharges(in: month).filter { !$0.isVerified }
    }

    static func chargesProgress(of month: SharedFinanceMonth) -> MonthProgress {
        let charges = cardCharges(in: month)
        return MonthProgress(updated: charges.count(where: \.isVerified), total: charges.count)
    }

    static func canFinish(_ month: SharedFinanceMonth) -> Bool {
        missingPoints(in: month).isEmpty && unverifiedCharges(in: month).isEmpty
    }

    /// "Still to verify: 12 charges on Travel and Cash Back.", or nil when
    /// every one has been.
    static func unverifiedText(in month: SharedFinanceMonth) -> String? {
        let charges = unverifiedCharges(in: month)
        guard !charges.isEmpty else { return nil }
        let cards = Set(charges.compactMap(\.card)).sorted(by: SharedFinanceAccount.displayOrder).map(\.displayName)
        return "Still to verify: \(counted(charges.count, "charge")) on \(ListFormatter.localizedString(byJoining: cards)). Check them against the card’s statement."
    }

    /// Everything in the way of closing the month; nil when nothing is.
    static func unfinishedText(in month: SharedFinanceMonth) -> String? {
        let parts = [missingPointsText(in: month), unverifiedText(in: month)].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }
}
