import Core
import CoreData
import Foundation

// MARK: - Kinds and units

/// What sort of loyalty programme an account belongs to. Stored as a raw
/// string, so adding a case is not a schema change.
public enum FinancePointsKind: String, CaseIterable, Identifiable, Sendable {
    case creditCard
    case hotel
    case airline

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .creditCard: "Credit Card"
        case .hotel: "Hotel"
        case .airline: "Airline"
        }
    }

    public var symbolName: String {
        switch self {
        case .creditCard: "creditcard.fill"
        case .hotel: "bed.double.fill"
        case .airline: "airplane"
        }
    }

    /// Airlines count miles; everyone else counts points.
    public var unit: FinancePointsUnit { self == .airline ? .miles : .points }

    var sortIndex: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

public enum FinancePointsUnit: Sendable {
    case points
    case miles

    /// "points", "miles".
    public var plural: String { self == .miles ? "miles" : "points" }
    public var abbreviation: String { self == .miles ? "mi" : "pts" }

    /// "48,900 mi".
    public func text(_ amount: Int) -> String { "\(amount.formatted()) \(abbreviation)" }
}

/// Points and miles added up separately: they're different currencies, so a
/// single grand total would be meaningless.
public struct FinancePointsTotal: Equatable, Sendable {
    public var points = 0
    public var miles = 0

    public init(points: Int = 0, miles: Int = 0) {
        self.points = points
        self.miles = miles
    }

    /// Each account at the latest balance entered for it.
    public init(_ accounts: [SharedFinancePointsAccount]) {
        for account in accounts {
            add(account.latestFigure?.amount ?? 0, in: account.kind.unit)
        }
    }

    public mutating func add(_ amount: Int, in unit: FinancePointsUnit) {
        switch unit {
        case .points: points += amount
        case .miles: miles += amount
        }
    }

    /// "245,000 pts · 80,000 mi", leaving out whichever side is zero.
    public var summary: String {
        var parts: [String] = []
        if points != 0 { parts.append(FinancePointsUnit.points.text(points)) }
        if miles != 0 { parts.append(FinancePointsUnit.miles.text(miles)) }
        return parts.isEmpty ? FinancePointsUnit.points.text(0) : parts.joined(separator: " · ")
    }
}

/// Reads a points figure typed by hand. Text-backed rather than
/// `TextField(value:format:)`, which only writes its binding on commit, and a
/// number pad has no Return key, so tapping Add straight after typing saved
/// an opening balance of 0 in the old Points tracker.
public enum FinancePointsInput {
    /// Digits only, so "184,250" and "184 250" both read; nil when there are
    /// none. Any script's digits: the field shows what `formatted()` writes,
    /// which isn't 0 to 9 in every region.
    public static func parse(_ text: String) -> Int? {
        let digits = text.compactMap { character -> Int? in
            guard character.isNumber, let value = character.wholeNumberValue, (0...9).contains(value) else { return nil }
            return value
        }
        guard !digits.isEmpty else { return nil }
        return digits.prefix(15).reduce(0) { $0 * 10 + $1 }
    }
}

// MARK: - History

/// What an account stood at in one month, beside the entry before it.
public struct FinancePointsFigure: Equatable, Sendable, Identifiable {
    public let period: YearMonth
    public let amount: Int
    /// The balance last entered before this one; nil for the first.
    public let previous: Int?

    public var id: String { period.rawValue }

    /// nil for the first: its "change" would be the whole opening balance,
    /// which reads as a huge earn rather than a starting point.
    public var change: Int? { previous.map { amount - $0 } }

    /// "+1,200", "−300", "No change"; nil for the first.
    public var changeText: String? { change.map(Self.text(forChange:)) }

    static func text(forChange change: Int) -> String {
        change == 0 ? "No change" : "\(change < 0 ? "−" : "+")\(abs(change).formatted())"
    }
}

// MARK: - Account

public extension SharedFinancePointsAccount {
    var id: NSManagedObjectID { objectID }

    /// Deleted, here or by a sync. Its strings are then nil behind
    /// non-optional Swift types and reading one traps, so every view that
    /// observes an account checks this first (see
    /// `SharedFinanceTransaction.isGone`).
    var isGone: Bool { isDeleted || managedObjectContext == nil }

    var kind: FinancePointsKind {
        get { FinancePointsKind(rawValue: kindRaw) ?? .creditCard }
        set { kindRaw = newValue.rawValue }
    }

    /// The name, or the programme when no name was given.
    var displayName: String {
        let name = name.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { return name }
        let program = program.trimmingCharacters(in: .whitespaces)
        return program.isEmpty ? "Untitled" : program
    }

    /// The balances entered for it, newest month first. Months nobody has
    /// got to yet aren't in it. Two devices can each have made the same
    /// month's balance: the one `FinanceFold` will keep is shown, once.
    var history: [FinancePointsFigure] {
        let entered = FinanceFold.live(balances).filter { $0.edited && $0.month?.isDeleted == false }
        var figures: [FinancePointsFigure] = []
        for (yearMonth, rows) in Dictionary(grouping: entered, by: { $0.month?.yearMonth ?? "" }).sorted(by: { $0.key < $1.key }) {
            guard let period = YearMonth(yearMonth), let row = rows.min(by: FinanceFold.Tiebreak.local.pointsBalances) else { continue }
            figures.append(FinancePointsFigure(period: period, amount: row.amount, previous: figures.last?.amount))
        }
        return figures.reversed()
    }

    var latestFigure: FinancePointsFigure? { history.first }

    /// What it stood at by the end of `period`: that month's entry, or the
    /// last one before it.
    func figure(through period: YearMonth) -> FinancePointsFigure? {
        history.first { $0.period <= period }
    }

    /// What `period` is entered against: the last balance before it. Not
    /// only the month just before, so one skipped month doesn't lose the
    /// figure "No Change" takes.
    func figure(before period: YearMonth) -> FinancePointsFigure? {
        history.first { $0.period < period }
    }

    /// Whether the balance expires within `days`, counting an expiry already
    /// passed as soon too: it still needs dealing with.
    func expiresSoon(within days: Int = 90, asOf now: Date = .now) -> Bool {
        guard !isArchived, let expiresAt else { return false }
        return expiresAt <= now.addingTimeInterval(TimeInterval(days) * 86_400)
    }

    /// "Expires Mar 3, 2027", or "Expired …" once that day is over; nil with
    /// no expiry.
    func expiryText(asOf now: Date = .now) -> String? {
        guard let expiresAt else { return nil }
        let verb = expiresAt < FinanceCalendar.startOfDay(now) ? "Expired" : "Expires"
        return "\(verb) \(expiresAt.formatted(.dateTime.month(.abbreviated).day().year()))"
    }

    /// People in their own order and no one last, then by kind and name.
    static func displayOrder(_ lhs: SharedFinancePointsAccount, _ rhs: SharedFinancePointsAccount) -> Bool {
        if lhs.owner != rhs.owner {
            guard let left = lhs.owner else { return false }
            guard let right = rhs.owner else { return true }
            return SharedFinanceOwner.displayOrder(left, right)
        }
        if lhs.kind != rhs.kind { return lhs.kind.sortIndex < rhs.kind.sortIndex }
        let byName = lhs.displayName.localizedStandardCompare(rhs.displayName)
        if byName != .orderedSame { return byName == .orderedAscending }
        return lhs.sortOrder < rhs.sortOrder
    }
}

public extension SharedFinancePointsBalance {
    var id: NSManagedObjectID { objectID }
}

public extension SharedFinanceHousehold {
    /// Every points account, person by person, archived included.
    var sortedPointsAccounts: [SharedFinancePointsAccount] {
        FinanceFold.live(pointsAccounts).sorted(by: SharedFinancePointsAccount.displayOrder)
    }
}

// MARK: - Groups

/// One person's points accounts, for Holdings and the Summary.
struct FinancePointsGroup: Identifiable {
    /// nil for accounts that belong to no one.
    let owner: SharedFinanceOwner?
    let accounts: [SharedFinancePointsAccount]

    var id: String { owner.map { $0.objectID.uriRepresentation().absoluteString } ?? "no-one" }
    var title: String { owner?.name ?? "No one" }
    var total: FinancePointsTotal { FinancePointsTotal(accounts) }
}

enum FinancePointsGrouping {
    /// People in their own order, accounts with no owner last.
    static func byOwner(_ accounts: [SharedFinancePointsAccount]) -> [FinancePointsGroup] {
        let sorted = accounts.sorted(by: SharedFinancePointsAccount.displayOrder)
        var groups = Set(sorted.compactMap(\.owner)).sorted(by: SharedFinanceOwner.displayOrder).map { owner in
            FinancePointsGroup(owner: owner, accounts: sorted.filter { $0.owner == owner })
        }
        let unowned = sorted.filter { $0.owner == nil }
        if !unowned.isEmpty { groups.append(FinancePointsGroup(owner: nil, accounts: unowned)) }
        return groups
    }

    /// Accounts whose balance expires within 90 days, soonest first.
    static func expiringSoon(_ accounts: [SharedFinancePointsAccount], asOf now: Date = .now) -> [SharedFinancePointsAccount] {
        accounts
            .filter { $0.expiresSoon(asOf: now) }
            .sorted { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
    }
}
