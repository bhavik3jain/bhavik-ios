import Core
import CoreData
import Foundation

// MARK: - How often, and from when

/// How often a perk comes back. Stored as a raw string, so a new case isn't a
/// schema change.
public enum PerkFrequency: String, CaseIterable, Identifiable, Sendable {
    case monthly, quarterly, twiceAYear, yearly, everyFourYears, once

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .monthly: "Every month"
        case .quarterly: "Every quarter"
        case .twiceAYear: "Twice a year"
        case .yearly: "Once a year"
        case .everyFourYears: "Every 4 years"
        case .once: "Just once"
        }
    }

    /// Months in one turn, for those that reset on a date of their own.
    var months: Int? {
        switch self {
        case .monthly: 1
        case .quarterly: 3
        case .twiceAYear: 6
        case .yearly: 12
        case .everyFourYears, .once: nil
        }
    }

    /// How many days before it's lost there's a reminder about it.
    var leadDays: Int {
        switch self {
        case .monthly: 7
        case .quarterly: 14
        case .twiceAYear, .yearly, .everyFourYears, .once: 30
        }
    }
}

public enum PerkReset: String, CaseIterable, Identifiable, Sendable {
    /// On the 1st: of the month, the quarter, January and July, or January.
    case calendar
    /// On the card's own renewal day, and every so many months from it.
    case cardYear

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .calendar: "Calendar"
        case .cardYear: "Card renewal"
        }
    }
}

/// How many times a year a card should be used.
public enum CardUseGoal {
    public static let standard = 2
    public static let choices = [0, 1, 2, 3, 4, 6, 12]

    public static func title(_ count: Int) -> String {
        switch count {
        case ...0: "Don't track"
        case 1: "Once a year"
        case 2: "Twice a year"
        default: "\(count) times a year"
        }
    }
}

/// The day a card's year starts again: "03-15".
public struct CardRenewal: Equatable, Sendable {
    public let month: Int
    public let day: Int

    public init?(_ text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[0]), (1...31).contains(parts[1]) else { return nil }
        (month, day) = (parts[0], parts[1])
    }

    public init(_ date: Date) {
        let parts = FinanceCalendar.calendar.dateComponents([.month, .day], from: date)
        (month, day) = (parts.month ?? 1, parts.day ?? 1)
    }

    public var rawValue: String { "\(FinanceCalendar.twoDigits(month))-\(FinanceCalendar.twoDigits(day))" }

    /// The next one, today's included.
    public func next(asOf now: Date = .now) -> Date {
        let year = YearMonth(containing: now).year
        let this = date(in: year)
        return this >= FinanceCalendar.startOfDay(now) ? this : date(in: year + 1)
    }

    /// This year's. 29 February is the 28th in most years, not 1 March.
    public func date(in year: Int) -> Date {
        let first = FinanceCalendar.date(year, month, 1)
        let days = FinanceCalendar.calendar.range(of: .day, in: .month, for: first)?.count ?? 28
        return FinanceCalendar.date(year, month, min(day, days))
    }
}

/// One turn of a perk: from `start` up to, not including, `end`.
public struct PerkPeriod: Equatable, Sendable {
    public let start: Date
    public let end: Date

    /// The turn `date` falls in. By the calendar when the card has no renewal
    /// day to go by.
    static func containing(_ date: Date, months: Int, reset: PerkReset, renewal: CardRenewal?) -> PerkPeriod {
        let year = YearMonth(containing: date).year
        let day = FinanceCalendar.startOfDay(date)
        var first = FinanceCalendar.date(year, 1, 1)
        if reset == .cardYear, let renewal {
            first = renewal.date(in: year)
            if first > day { first = renewal.date(in: year - 1) }
        }
        // Each from the year's own start: a month added to the last one moved
        // the 31st to the 28th in February and left it there.
        func boundary(_ index: Int) -> Date {
            FinanceCalendar.calendar.date(byAdding: .month, value: index * months, to: first) ?? first
        }
        let turns = 12 / months
        let index = (0..<turns).last { boundary($0) <= day } ?? 0
        // The last turn ends where the next year starts, which a year added to
        // 28 February misses by a day when that's a leap year.
        let end = index + 1 == turns && reset == .cardYear
            ? renewal?.date(in: YearMonth(containing: first).year + 1) ?? boundary(turns)
            : boundary(index + 1)
        return PerkPeriod(start: boundary(index), end: end)
    }
}

// MARK: - A perk, as plain values

/// A perk and its uses, apart from the store, so what's due can be worked out
/// for any day and tested without one.
public struct CardPerk: Identifiable, Equatable, Sendable {
    public struct Use: Equatable, Sendable {
        public var day: Date
        public var amount: Double

        public init(day: Date, amount: Double) {
            self.day = day
            self.amount = amount
        }
    }

    public var id: String
    public var name: String
    public var card: String
    public var value: Double
    public var frequency: PerkFrequency
    public var reset: PerkReset
    public var renewal: CardRenewal?
    /// Its last day, when it isn't for good.
    public var lastDay: Date?
    public var uses: [Use]

    public init(id: String, name: String, card: String, value: Double, frequency: PerkFrequency, reset: PerkReset = .calendar, renewal: CardRenewal? = nil, lastDay: Date? = nil, uses: [Use] = []) {
        self.id = id
        self.name = name
        self.card = card
        self.value = value
        self.frequency = frequency
        self.reset = reset
        self.renewal = renewal
        self.lastDay = lastDay
        self.uses = uses
    }

    public struct Status: Equatable, Sendable {
        /// Used this turn.
        public var used: Double
        public var isDone: Bool
        /// Past the day it stopped being offered.
        public var hasEnded: Bool
        /// When this turn began, which is when it was there to use.
        public var start: Date
        /// The last day to use it this turn; nil when it doesn't run out.
        public var lastDay: Date?
        /// When it's there to use again; nil when it won't be.
        public var returns: Date?

        /// "Jan 31".
        public func lastDayText() -> String {
            lastDay?.formatted(.dateTime.month(.abbreviated).day()) ?? ""
        }

        /// Something left to use.
        public var isOpen: Bool { !isDone && !hasEnded }
    }

    public func status(asOf now: Date = .now) -> Status {
        let calendar = FinanceCalendar.calendar
        let today = FinanceCalendar.startOfDay(now)
        let start: Date
        var end: Date?
        if let months = frequency.months {
            let period = PerkPeriod.containing(today, months: months, reset: reset, renewal: renewal)
            (start, end) = (period.start, period.end)
        } else if frequency == .everyFourYears {
            // No date of its own: four years from when it was last used.
            start = calendar.date(byAdding: .year, value: -4, to: today).map { calendar.date(byAdding: .day, value: 1, to: $0) ?? $0 } ?? .distantPast
        } else {
            start = .distantPast
        }
        let inPeriod = uses.filter { $0.day >= start && end.map($0.day.isBefore) ?? true }
        let used = inPeriod.reduce(0) { $0 + $1.amount }
        let isDone = value > 0 ? used >= value - 0.005 : !inPeriod.isEmpty
        var last = end.flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }
        if let lastDay { last = min(last ?? lastDay, lastDay) }
        var returns = end
        if frequency == .everyFourYears, isDone {
            returns = inPeriod.map(\.day).min().flatMap { calendar.date(byAdding: .year, value: 4, to: $0) }
        }
        if let back = returns, let lastDay, back > lastDay { returns = nil }
        return Status(used: used, isDone: isDone, hasEnded: lastDay.map { $0 < today } ?? false, start: start, lastDay: last, returns: returns)
    }

    /// Used since January, whatever turn it was in.
    public func used(in year: Int) -> Double {
        uses.filter { YearMonth(containing: $0.day).year == year }.reduce(0) { $0 + $1.amount }
    }
}

private extension Date {
    func isBefore(_ other: Date) -> Bool { self < other }
}

/// How often a card has been used this year, against how often it should be.
///
/// The year is split evenly, so twice is once by the end of June and again by
/// the end of December: both in January would leave it idle for eleven months,
/// which is what gets a card closed.
public struct CardUse: Identifiable, Equatable, Sendable {
    public var id: String
    public var card: String
    public var goal: Int
    /// The days it was charged.
    public var days: [Date]

    public init(id: String, card: String, goal: Int, days: [Date]) {
        self.id = id
        self.card = card
        self.goal = goal
        self.days = days
    }

    static let leadDays = 30

    public struct Status: Equatable, Sendable {
        /// This year's uses, up to the goal.
        public var count: Int
        /// Already used in the stretch of the year `now` is in.
        public var isDone: Bool
        public var lastDay: Date
    }

    public func status(asOf now: Date = .now) -> Status? {
        guard goal > 0, 12 % goal == 0 else { return nil }
        let period = PerkPeriod.containing(now, months: 12 / goal, reset: .calendar, renewal: nil)
        let year = YearMonth(containing: now).year
        // One per stretch: ten coffees in May are still one of the two.
        let stretches = Set(days.filter { YearMonth(containing: $0).year == year }.map { (YearMonth(containing: $0).month - 1) / (12 / goal) })
        return Status(
            count: stretches.count,
            isDone: days.contains { $0 >= period.start && $0 < period.end },
            lastDay: FinanceCalendar.calendar.date(byAdding: .day, value: -1, to: period.end) ?? period.end
        )
    }
}

// MARK: - What's due

/// Something to use before it's gone: a perk, or a card that's been idle.
public struct PerkTask: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var card: String
    /// The last day to do it; nil for a perk with no end.
    public var lastDay: Date?
    /// The first day it counts: on the app's icon, and everywhere that says
    /// how many there are to use. A perk does from the day its turn starts,
    /// until it's used or gone; a card to use only near the end of its half.
    public var countsFrom: Date?
    /// The first day there's a reminder about it, shortly before it's lost.
    public var remindFrom: Date?

    /// A card to use, rather than a perk.
    public var isCardUse: Bool { id.hasPrefix("use.") }

    public func isDue(asOf now: Date) -> Bool {
        // One with no end would be on the icon for years.
        guard let countsFrom, let lastDay else { return false }
        let today = FinanceCalendar.startOfDay(now)
        return today >= countsFrom && today <= lastDay
    }

    /// "Today", "Jan 31".
    public func dayText(asOf now: Date = .now) -> String {
        guard let lastDay else { return "" }
        if FinanceCalendar.calendar.isDate(lastDay, inSameDayAs: now) { return "Today" }
        return lastDay.formatted(.dateTime.month(.abbreviated).day())
    }
}

/// Every perk and card that counts for this device.
public struct CardPerkBook: Equatable, Sendable {
    public var perks: [CardPerk]
    public var cards: [CardUse]

    public init(perks: [CardPerk] = [], cards: [CardUse] = []) {
        self.perks = perks
        self.cards = cards
    }

    /// Everything still to use, what runs out first at the top.
    public func tasks(asOf now: Date = .now) -> [PerkTask] {
        var tasks = perks.compactMap { perk -> PerkTask? in
            let status = perk.status(asOf: now)
            guard status.isOpen else { return nil }
            return PerkTask(id: perk.id, title: perk.name, card: perk.card, lastDay: status.lastDay, countsFrom: status.start, remindFrom: Self.remindFrom(status.lastDay, perk.frequency.leadDays))
        }
        tasks += cards.compactMap { card in
            guard let status = card.status(asOf: now), !status.isDone else { return nil }
            let from = Self.remindFrom(status.lastDay, CardUse.leadDays)
            return PerkTask(id: "use." + card.id, title: "Use \(card.card)", card: card.card, lastDay: status.lastDay, countsFrom: from, remindFrom: from)
        }
        return tasks.sorted {
            let (left, right) = ($0.lastDay ?? .distantFuture, $1.lastDay ?? .distantFuture)
            return left != right ? left < right : $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    /// What the number on the app's icon counts.
    public func due(asOf now: Date = .now) -> [PerkTask] {
        tasks(asOf: now).filter { $0.isDue(asOf: now) }
    }

    private static func remindFrom(_ lastDay: Date?, _ lead: Int) -> Date? {
        lastDay.flatMap { FinanceCalendar.calendar.date(byAdding: .day, value: 1 - lead, to: $0) }
    }
}

// MARK: - From the store

public extension SharedFinanceAccount {
    var sortedPerks: [SharedFinanceCardPerk] {
        FinanceFold.live(perks).sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }

    /// Nil for anything but an open card. One day for each month it was used
    /// this year and no more: that's all the sums need, and the reminders do
    /// them for half a year of days.
    func cardUse(asOf now: Date = .now) -> CardUse? {
        guard category == .card, !isArchived else { return nil }
        let year = FinanceCalendar.date(YearMonth(containing: now).year, 1, 1)
        // A refund isn't using it.
        let days = FinanceFold.live(transactions).filter { $0.cost > 0 && $0.date >= year }.map { FinanceCalendar.startOfDay($0.date) }
        let months = Dictionary(days.map { (YearMonth(containing: $0), $0) }, uniquingKeysWith: min)
        return CardUse(id: objectID.uriRepresentation().absoluteString, card: name.isEmpty ? displayName : name, goal: usesPerYear, days: months.values.sorted())
    }
}

public extension SharedFinanceCardPerk {
    var id: NSManagedObjectID { objectID }
    /// See `SharedFinancePointsAccount.isGone`.
    var isGone: Bool { isDeleted || managedObjectContext == nil }

    var frequency: PerkFrequency {
        get { PerkFrequency(rawValue: frequencyRaw) ?? .yearly }
        set { frequencyRaw = newValue.rawValue }
    }

    var reset: PerkReset {
        get { PerkReset(rawValue: resetRaw) ?? .calendar }
        set { resetRaw = newValue.rawValue }
    }

    var plain: CardPerk {
        CardPerk(
            id: objectID.uriRepresentation().absoluteString,
            name: name.isEmpty ? "Perk" : name,
            card: card.map { $0.name.isEmpty ? $0.displayName : $0.name } ?? "",
            value: value,
            frequency: frequency,
            reset: reset,
            renewal: card.flatMap { CardRenewal($0.renewsOn) },
            lastDay: FinanceCalendar.date(fromDayString: endsOn),
            uses: FinanceFold.live(uses).compactMap { use in
                FinanceCalendar.date(fromDayString: use.usedOn).map { .init(day: $0, amount: use.amount) }
            }
        )
    }

    /// Newest first.
    var sortedUses: [SharedFinancePerkUse] {
        FinanceFold.live(uses).sorted { ($0.usedOn, $0.createdAt) > ($1.usedOn, $1.createdAt) }
    }

    /// Uses what's left of it, or `amount` of it.
    func use(_ amount: Double? = nil, asOf now: Date = .now) {
        let left = max(value - plain.status(asOf: now).used, 0)
        _ = SharedFinancePerkUse(perk: self, day: FinanceCalendar.dayString(now), amount: amount ?? left)
    }

    /// Takes back the newest uses until there's something left to use. Not all
    /// of this turn's: an earlier part of it was really used.
    func undoUse(asOf now: Date = .now) {
        for use in sortedUses where plain.status(asOf: now).isDone {
            uses?.remove(use)
            managedObjectContext?.delete(use)
        }
    }
}

public extension CardPerkBook {
    /// The cards still open, of `owner` alone when one is named.
    init(household: SharedFinanceHousehold?, owner: String = "", asOf now: Date = .now) {
        let all = FinanceFold.live(household?.accounts).filter { $0.category == .card && !$0.isArchived }.sorted(by: SharedFinanceAccount.displayOrder)
        // A joint card is everybody's. A name nobody has any more is everyone.
        let isKnown = all.contains { $0.owner?.name == owner }
        let cards = owner.isEmpty || !isKnown ? all : all.filter { $0.owner?.name == owner || $0.owner == nil || $0.owner?.kind == .joint }
        self.init(perks: cards.flatMap(\.sortedPerks).map(\.plain), cards: cards.compactMap { $0.cardUse(asOf: now) })
    }
}
