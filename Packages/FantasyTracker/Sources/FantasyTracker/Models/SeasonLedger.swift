import Core
import Foundation

/// One season as the screens read it: who's in, who won what, and every
/// amount worked out. Plain values, so a row still on screen for a moment
/// after a partner deletes its record has nothing left to crash on.
///
/// The pot is everyone's buy-in. The weekly prizes and second place, if it
/// wins anything, come out of it, and the champion gets the rest.
struct SeasonLedger: Identifiable, Equatable, Sendable {
    struct Member: Identifiable, Equatable, Sendable {
        /// The person's, the same in every season.
        let id: String
        var name: String
        var paidAt: Date?
        var draftPosition: Int?

        var isPaid: Bool { paidAt != nil }
    }

    /// One win as it was recorded.
    struct Win: Equatable, Sendable {
        var slot: FantasySlot
        var personID: String
        var name: String
        var paidOutAt: Date?
        /// Set by hand, in place of the usual prize.
        var amount: Int?
        var recordedAt = Date.distantPast
    }

    /// One win with what it's worth.
    struct Award: Identifiable, Equatable, Sendable {
        let slot: FantasySlot
        let personID: String
        let name: String
        /// nil when the season's amounts aren't known.
        let amount: Int?
        let isPaid: Bool

        var id: String { "\(slot.kind.rawValue)-\(slot.week ?? 0)-\(personID)" }
        /// Nothing to hand over for a prize of $0.
        var hasPrize: Bool { amount != 0 }
        var isOwed: Bool { hasPrize && !isPaid }
    }

    /// Someone still waiting for money.
    struct Owed: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let awards: [Award]
        /// Of the amounts that are known.
        var total: Int { awards.compactMap(\.amount).reduce(0, +) }
        var hasUnknown: Bool { awards.contains { $0.amount == nil } }

        /// "Weeks 3 and 9, Champion".
        var reasons: String {
            let weeks = awards.compactMap(\.slot.week)
            let list = weeks.map(String.init).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
            let first = weeks.isEmpty ? [] : ["\(weeks.count == 1 ? "Week" : "Weeks") \(list)"]
            return (first + awards.filter { $0.slot.week == nil }.map(\.slot.title)).joined(separator: ", ")
        }

        var amountText: String {
            guard hasUnknown else { return FantasyMoney.text(total) }
            return total == 0 ? "Amount not known" : "\(FantasyMoney.text(total)) and more"
        }
    }

    let id: String
    let year: Int
    let buyIn: Int?
    let weeklyPrize: Int?
    let runnerUpPrize: Int?
    let weekCount: Int
    let draftDate: Date?
    let draftOrderNote: String
    let leagueLink: String
    let notes: String
    /// By name.
    let members: [Member]
    /// In order: the weeks, second place, first.
    private(set) var awards: [Award] = []

    init(
        id: String = "",
        year: Int,
        buyIn: Int? = nil,
        weeklyPrize: Int? = nil,
        runnerUpPrize: Int? = nil,
        weekCount: Int = SharedFantasySeason.defaultWeekCount,
        draftDate: Date? = nil,
        draftOrderNote: String = "",
        leagueLink: String = "",
        notes: String = "",
        members: [Member],
        wins: [Win] = []
    ) {
        self.id = id
        self.year = year
        self.buyIn = buyIn
        self.weeklyPrize = weeklyPrize
        self.runnerUpPrize = runnerUpPrize
        // A week somebody won is a week that was played, whatever the count
        // says: another device may have shortened the season meanwhile.
        self.weekCount = max(weekCount, wins.compactMap(\.slot.week).max() ?? 0)
        self.draftDate = draftDate
        self.draftOrderNote = draftOrderNote
        self.leagueLink = leagueLink
        self.notes = notes
        self.members = Self.fold(members)
        awards = Dictionary(grouping: Self.fold(wins), by: \.slot)
            .sorted { $0.key.order < $1.key.order }
            .flatMap { Self.awards($0.value, prize: prize(for: $0.key)) }
    }

    // MARK: - Two devices writing the same thing

    /// Two devices can each have added the same person before either synced.
    /// Read as one, paid if either says so, and never deleted: with every
    /// device tidying at once, both copies could go.
    private static func fold(_ members: [Member]) -> [Member] {
        var folded: [String: Member] = [:]
        for member in members {
            guard var kept = folded[member.id] else { folded[member.id] = member; continue }
            kept.paidAt = [kept.paidAt, member.paidAt].compactMap(\.self).min()
            kept.draftPosition = [kept.draftPosition, member.draftPosition].compactMap(\.self).min()
            folded[member.id] = kept
        }
        return folded.values.sorted { isNamed($0.name, $0.id, before: $1.name, $1.id) }
    }

    /// The same for one person recorded twice for one week. Without it they
    /// would tie with themselves and take half the prize twice.
    private static func fold(_ wins: [Win]) -> [Win] {
        struct Key: Hashable { let slot: FantasySlot; let personID: String }
        var folded: [Key: Win] = [:]
        for win in wins {
            let key = Key(slot: win.slot, personID: win.personID)
            guard var kept = folded[key] else { folded[key] = win; continue }
            // The larger of two amounts typed on two devices, so both agree.
            kept.amount = [kept.amount, win.amount].compactMap(\.self).max()
            kept.paidOutAt = [kept.paidOutAt, win.paidOutAt].compactMap(\.self).min()
            kept.recordedAt = min(kept.recordedAt, win.recordedAt)
            folded[key] = kept
        }
        return Array(folded.values)
    }

    static func isNamed(_ name: String, _ id: String, before other: String, _ otherID: String) -> Bool {
        switch name.localizedStandardCompare(other) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: id < otherID
        }
    }

    /// Splits a prize between whoever tied for it. The order decides who gets
    /// the odd cent, so it goes by what every device has: when each was
    /// recorded, then the name.
    private static func awards(_ wins: [Win], prize: Int?) -> [Award] {
        let ordered = wins.sorted {
            $0.recordedAt == $1.recordedAt ? isNamed($0.name, $0.personID, before: $1.name, $1.personID) : $0.recordedAt < $1.recordedAt
        }
        let set = ordered.compactMap(\.amount).reduce(0, +)
        var shares = prize.map { FantasyMoney.split(max($0 - set, 0), among: ordered.count { $0.amount == nil }) }?.makeIterator()
        return ordered.map { win in
            Award(slot: win.slot, personID: win.personID, name: win.name, amount: win.amount ?? shares?.next(), isPaid: win.paidOutAt != nil)
        }
    }

    // MARK: - The money

    var pot: Int? { buyIn.map { $0 * members.count } }
    var weeklyTotal: Int? { weeklyPrize.map { $0 * weekCount } }

    /// The pot less every other prize. Below zero when they come to more.
    var championShare: Int? {
        guard let pot, let weeklyTotal else { return nil }
        return pot - weeklyTotal - (runnerUpPrize ?? 0)
    }

    /// Whether this year can go into anybody's all-time money.
    var hasKnownMoney: Bool { championShare != nil }

    func prize(for slot: FantasySlot) -> Int? {
        switch slot {
        case .week: weeklyPrize
        // Blank means nothing for second place, but only in a year whose
        // money is known at all.
        case .runnerUp: runnerUpPrize ?? (buyIn == nil ? nil : 0)
        case .champion: championShare.map { max($0, 0) }
        }
    }

    /// What to say under the figures when they don't add up or aren't there.
    var moneyNote: String? {
        if let share = championShare, share < 0, let pot {
            return "The prizes come to \(FantasyMoney.text(pot - share)), \(FantasyMoney.text(-share)) more than the pot."
        }
        return switch (buyIn, weeklyPrize) {
        case (nil, nil): "The buy-in and weekly prize aren't known, so this year isn't in anyone's totals."
        case (nil, _): "The buy-in isn't known, so this year isn't in anyone's totals."
        case (_, nil): "The weekly prize isn't known, so this year isn't in anyone's totals."
        default: nil
        }
    }

    // MARK: - Who's won

    func awards(for slot: FantasySlot) -> [Award] { awards.filter { $0.slot == slot } }

    var weeks: [Int] { weekCount > 0 ? Array(1...weekCount) : [] }
    var champions: [Award] { awards(for: .champion) }
    var runnersUp: [Award] { awards(for: .runnerUp) }
    var showsRunnerUp: Bool { (runnerUpPrize ?? 0) > 0 || !runnersUp.isEmpty }

    var firstUndecidedWeek: Int? {
        let decided = Set(awards.compactMap(\.slot.week))
        return weeks.first { !decided.contains($0) }
    }

    var paidCount: Int { members.count(where: \.isPaid) }
    var unpaid: [Member] { members.filter { !$0.isPaid } }

    /// By draft position, for those who have one.
    var draftOrder: [Member] {
        members.filter { $0.draftPosition != nil }.sorted { ($0.draftPosition ?? 0) < ($1.draftPosition ?? 0) }
    }

    /// Everyone with a prize still to come, the most first.
    var owed: [Owed] {
        Self.byPerson(awards.filter(\.isOwed)).sorted {
            $0.total == $1.total ? Self.isNamed($0.name, $0.id, before: $1.name, $1.id) : $0.total > $1.total
        }
    }

    static func byPerson(_ awards: [Award]) -> [Owed] {
        Dictionary(grouping: awards, by: \.personID).map { Owed(id: $0.key, name: $0.value[0].name, awards: $0.value) }
    }

    // MARK: - Where it stands

    enum Status: Equatable {
        case noMembers
        case draft(Date)
        case buyIns(Int)
        case week(Int)
        case payouts(Int)
        case champion
        case runnerUp
        case won([String])
    }

    /// The one thing to say about it. Which week it is goes by the first one
    /// with no winner, never by a calendar of the NFL's.
    func status(asOf now: Date = .now) -> Status {
        if members.isEmpty, awards.isEmpty { return .noMembers }
        if awards.isEmpty {
            if let draftDate, draftDate > now { return .draft(draftDate) }
            if !unpaid.isEmpty { return .buyIns(unpaid.count) }
        }
        if let week = firstUndecidedWeek { return .week(week) }
        let owed = owed.count
        if owed > 0 { return .payouts(owed) }
        if champions.isEmpty { return .champion }
        if showsRunnerUp, runnersUp.isEmpty { return .runnerUp }
        return .won(champions.map(\.name))
    }

    /// "Week 9 winner needed", "2 payouts due", "Sam won".
    func statusText(asOf now: Date = .now) -> String {
        switch status(asOf: now) {
        case .noMembers: "Add who's in"
        case .draft(let date): "Draft \(date.formatted(.dateTime.month(.abbreviated).day()))"
        case .buyIns(let count): "\(counted(count, "buy-in")) due"
        case .week(let week): "Week \(week) winner needed"
        case .payouts(let count): "\(counted(count, "payout")) due"
        case .champion: "Champion needed"
        case .runnerUp: "Runner-up needed"
        case .won(let names): "\(names.formatted(.list(type: .and))) won"
        }
    }
}

extension SeasonLedger {
    init(_ season: SharedFantasySeason) {
        self.init(
            id: season.uri,
            year: Int(season.year),
            buyIn: season.buyIn,
            weeklyPrize: season.weeklyPrize,
            runnerUpPrize: season.runnerUpPrize,
            weekCount: Int(season.weekCount),
            draftDate: season.draftDate,
            draftOrderNote: season.draftOrderNote,
            leagueLink: season.leagueLink,
            notes: season.notes,
            members: season.livingMembers.map {
                Member(id: $0.personID, name: Self.name($0.manager), paidAt: $0.buyInPaidAt, draftPosition: $0.position)
            },
            wins: season.livingResults.map {
                Win(slot: $0.slot, personID: $0.personID, name: Self.name($0.manager), paidOutAt: $0.paidOutAt, amount: $0.amount, recordedAt: $0.createdAt)
            }
        )
    }

    static func name(_ manager: SharedFantasyManager?) -> String {
        guard let manager, !manager.isGone, !manager.name.isEmpty else { return "Someone" }
        return manager.name
    }

    /// Newest first.
    static func all(_ seasons: some Sequence<SharedFantasySeason>) -> [SeasonLedger] {
        seasons.filter { !$0.isGone }
            .sorted { ($0.year, $0.createdAt) > ($1.year, $1.createdAt) }
            .map(SeasonLedger.init)
    }
}
