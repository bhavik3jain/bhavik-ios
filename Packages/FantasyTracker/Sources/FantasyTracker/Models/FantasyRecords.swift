import Core
import Foundation

enum FantasyRecordSort: String, CaseIterable, Identifiable {
    case titles, weeklyWins, net

    var id: Self { self }

    var title: String {
        switch self {
        case .titles: "Titles"
        case .weeklyWins: "Weekly Wins"
        case .net: "Net"
        }
    }
}

/// Every season added up, person by person, and the league's own records.
struct FantasyRecords: Equatable, Sendable {
    /// One person's year.
    struct Year: Identifiable, Equatable, Sendable {
        /// The season's.
        let id: String
        let year: Int
        let weeks: [Int]
        let isChampion: Bool
        let isRunnerUp: Bool
        /// nil for a year whose amounts aren't known.
        let won: Int?
        let buyIn: Int?

        var net: Int? { won.flatMap { won in buyIn.map { won - $0 } } }

        /// "Champion · 3 weekly wins".
        var detail: String {
            var parts: [String] = []
            if isChampion { parts.append("Champion") }
            if isRunnerUp { parts.append("Runner-up") }
            if !weeks.isEmpty { parts.append(counted(weeks.count, "weekly win")) }
            return parts.isEmpty ? "No wins" : parts.joined(separator: " · ")
        }
    }

    struct Person: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        /// Newest first.
        let years: [Year]

        var titles: Int { years.count(where: \.isChampion) }
        var runnerUps: Int { years.count(where: \.isRunnerUp) }
        var weeklyWins: Int { years.reduce(0) { $0 + $1.weeks.count } }
        var seasons: Int { years.count }
        var winnings: Int { years.compactMap(\.won).reduce(0, +) }
        var buyIns: Int { years.filter { $0.won != nil }.compactMap(\.buyIn).reduce(0, +) }
        /// nil for someone who only played in years without known amounts.
        var net: Int? { years.contains { $0.won != nil } ? winnings - buyIns : nil }
        /// "2 titles · 1 runner-up · 9 weekly wins · 4 seasons".
        var detail: String {
            guard seasons > 0 else { return "No seasons yet" }
            var parts: [String] = []
            if titles > 0 { parts.append(counted(titles, "title")) }
            if runnerUps > 0 { parts.append(counted(runnerUps, "runner-up", plural: "runners-up")) }
            if weeklyWins > 0 { parts.append(counted(weeklyWins, "weekly win")) }
            return (parts + [counted(seasons, "season")]).joined(separator: " · ")
        }

        /// For a table's column: nobody's net sorts below everyone's.
        var netSortKey: Int { net ?? .min }
    }

    /// The most of something, and everyone who has it.
    struct Record: Equatable, Sendable {
        let count: Int
        let holders: [String]
    }

    let people: [Person]
    /// Years left out of the money, oldest first.
    let unknownYears: [Int]
    let mostWeeklyWinsInASeason: Record?
    let mostTitles: Record?
    let longestStreak: Record?

    /// `everyone` adds those who haven't played yet, who are otherwise nowhere
    /// to be found, renamed or deleted.
    init(_ seasons: [SeasonLedger], everyone: [(id: String, name: String)] = []) {
        var names = Dictionary(everyone.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var years: [String: [Year]] = names.mapValues { _ in [] }
        var byWins: [(count: Int, holder: String)] = []
        var byStreak: [(count: Int, holder: String)] = []

        for season in seasons.sorted(by: { $0.year > $1.year }) {
            let isMember = Set(season.members.map(\.id))
            for member in season.members { names[member.id] = member.name }
            for award in season.awards { names[award.personID] = award.name }
            let awards = Dictionary(grouping: season.awards, by: \.personID)
            for id in isMember.union(awards.keys) {
                let mine = awards[id] ?? []
                let weeks = mine.compactMap(\.slot.week).sorted()
                years[id, default: []].append(Year(
                    id: season.id,
                    year: season.year,
                    weeks: weeks,
                    isChampion: mine.contains { $0.slot == .champion },
                    isRunnerUp: mine.contains { $0.slot == .runnerUp },
                    won: season.hasKnownMoney ? mine.compactMap(\.amount).reduce(0, +) : nil,
                    // Somebody who won without being in it paid nothing in.
                    buyIn: season.hasKnownMoney ? (isMember.contains(id) ? season.buyIn : 0) : nil
                ))
                let holder = "\(names[id] ?? ""), \(String(season.year))"
                byWins.append((weeks.count, holder))
                byStreak.append((Self.longestRun(weeks), holder))
            }
        }

        people = years.map { Person(id: $0.key, name: names[$0.key] ?? "", years: $0.value) }
            .sorted { SeasonLedger.isNamed($0.name, $0.id, before: $1.name, $1.id) }
        unknownYears = Set(seasons.filter { !$0.hasKnownMoney }.map(\.year)).sorted()
        mostWeeklyWinsInASeason = Self.record(byWins)
        mostTitles = Self.record(people.map { ($0.titles, $0.name) })
        // One in a row is no run.
        longestStreak = Self.record(byStreak).flatMap { $0.count > 1 ? $0 : nil }
    }

    func sorted(by sort: FantasyRecordSort) -> [Person] {
        func rank(_ person: Person) -> [Int] {
            switch sort {
            case .titles: [person.titles, person.runnerUps, person.weeklyWins]
            case .weeklyWins: [person.weeklyWins, person.titles, person.runnerUps]
            case .net: [person.netSortKey, person.titles, person.weeklyWins]
            }
        }
        // `people` is in name order, which settles the ties.
        return people.enumerated().sorted { lhs, rhs in
            let (left, right) = (rank(lhs.element), rank(rhs.element))
            return left == right ? lhs.offset < rhs.offset : right.lexicographicallyPrecedes(left)
        }.map(\.element)
    }

    func person(_ id: String) -> Person? { people.first { $0.id == id } }

    /// Why the money doesn't cover every year.
    var moneyNote: String? {
        guard !unknownYears.isEmpty else { return nil }
        let list = unknownYears.map(String.init).formatted(.list(type: .and))
        return unknownYears.count == 1
            ? "\(list) isn't in the money: its amounts aren't known."
            : "\(list) aren't in the money: their amounts aren't known."
    }

    /// The most weeks won one after another. Within a season only: the weeks
    /// either side of a summer aren't in a row.
    static func longestRun(_ weeks: [Int]) -> Int {
        var (best, run) = (0, 0)
        var last: Int?
        for week in Set(weeks).sorted() {
            run = last == week - 1 ? run + 1 : 1
            best = max(best, run)
            last = week
        }
        return best
    }

    private static func record(_ entries: [(count: Int, holder: String)]) -> Record? {
        guard let most = entries.map(\.count).max(), most > 0 else { return nil }
        return Record(count: most, holders: entries.filter { $0.count == most }.map(\.holder).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }
}
