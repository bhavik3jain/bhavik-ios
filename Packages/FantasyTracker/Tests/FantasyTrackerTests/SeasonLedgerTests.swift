import Foundation
import Testing
@testable import FantasyTracker

let us = Locale(identifier: "en_US")
let names = ["Ana", "Ben", "Cleo", "Dev", "Eli", "Fay", "Gus", "Hana"]
let now = Date(timeIntervalSince1970: 1_797_872_400)

func members(_ count: Int = 8, paid: Bool = true) -> [SeasonLedger.Member] {
    names.prefix(count).map { .init(id: $0, name: $0, paidAt: paid ? now : nil) }
}

func win(_ slot: FantasySlot, _ name: String, paid: Bool = false, amount: Int? = nil, at date: Date = now) -> SeasonLedger.Win {
    .init(slot: slot, personID: name, name: name, paidOutAt: paid ? date : nil, amount: amount, recordedAt: date)
}

/// Eight at $30 is a $240 pot; ten weeks at $9 leaves $150.
func season(
    _ year: Int = 2024, buyIn: Int? = 3000, weekly: Int? = 900, runnerUp: Int? = nil, weeks: Int = 10,
    draft: Date? = nil, members people: [SeasonLedger.Member] = members(), wins: [SeasonLedger.Win] = []
) -> SeasonLedger {
    SeasonLedger(id: "\(year)", year: year, buyIn: buyIn, weeklyPrize: weekly, runnerUpPrize: runnerUp, weekCount: weeks, draftDate: draft, members: people, wins: wins)
}

// MARK: - The money

@Test func theChampionGetsWhatThePrizesLeave() {
    #expect(season().pot == 24_000)
    #expect(season().weeklyTotal == 9000)
    #expect(season().championShare == 15_000)
    #expect(season(runnerUp: 3000).championShare == 12_000)
    #expect(season().moneyNote == nil)
}

@Test func prizesBiggerThanThePotAreSaidPlainly() {
    let short = season(weekly: 4000, wins: [win(.champion, "Ana")])
    #expect(short.championShare == -16_000)
    #expect(short.prize(for: .champion) == 0, "Never a prize below nothing")
    #expect(short.moneyNote == "The prizes come to \(FantasyMoney.text(40_000)), \(FantasyMoney.text(16_000)) more than the pot.")
    #expect(short.owed.isEmpty)
}

@Test func unknownAmountsStayUnknown() {
    let unknown = season(buyIn: nil, weekly: nil, wins: [win(.week(1), "Ana"), win(.runnerUp, "Ben"), win(.champion, "Cleo")])
    #expect(unknown.pot == nil)
    #expect(unknown.championShare == nil)
    #expect(unknown.awards.map(\.amount) == [nil, nil, nil])
    #expect(unknown.moneyNote?.contains("buy-in and weekly prize") == true)
    #expect(unknown.owed.map(\.amountText) == Array(repeating: "Amount not known", count: 3))

    #expect(season(weekly: nil).pot == 24_000)
    #expect(season(weekly: nil).championShare == nil)
    #expect(season(weekly: 0).championShare == 24_000, "Nothing a week is known")
}

@Test func secondPlaceWinsNothingUnlessThereIsAPrize() {
    let none = season(wins: [win(.runnerUp, "Ben")])
    #expect(none.runnersUp.first?.amount == 0)
    #expect(none.runnersUp.first?.isOwed == false)
    #expect(none.showsRunnerUp, "Still worth remembering")
    #expect(!season().showsRunnerUp)
    #expect(season(runnerUp: 3000).showsRunnerUp)
}

@Test func moneyReadsAndWritesInTheSameLocale() {
    #expect(FantasyMoney.text(15_000, locale: us) == "$150")
    #expect(FantasyMoney.text(1250, locale: us) == "$12.50")
    #expect(FantasyMoney.signed(-3000, locale: us) == "−$30")
    #expect(FantasyMoney.signed(0, locale: us) == "$0")
    for locale in [us, Locale(identifier: "de_DE"), Locale(identifier: "fr_FR")] {
        for cents in [0, 5, 1250, 3000, 123_456] {
            #expect(FantasyMoney.parse(FantasyMoney.editable(cents, locale: locale), locale: locale) == cents)
        }
    }
    #expect(FantasyMoney.parse("$1,250.5", locale: us) == 125_050)
    for bad in ["", " ", "abc", "1.234", "-5", ".", "1.2.3"] { #expect(FantasyMoney.parse(bad, locale: us) == nil, "\(bad)") }
    #expect(FantasyMoney.editable(nil) == "")
}

// MARK: - Ties

@Test func aTieSplitsThePrizeToTheCent() {
    #expect(FantasyMoney.split(1000, among: 3) == [334, 333, 333])
    #expect(FantasyMoney.split(1000, among: 0).isEmpty)

    let wins = [win(.week(2), "Cleo"), win(.week(2), "Ana"), win(.week(2), "Ben")]
    let tied = season(weekly: 1000, wins: wins)
    #expect(tied.awards.map(\.name) == ["Ana", "Ben", "Cleo"])
    #expect(tied.awards.map(\.amount) == [334, 333, 333])
    #expect(season(weekly: 1000, wins: wins.reversed()) == tied, "Whatever order they arrive in")
}

@Test func anAmountSetByHandComesOutOfTheTie() {
    let tied = season(wins: [win(.week(1), "Ana", amount: 600), win(.week(1), "Ben")])
    #expect(tied.awards.map(\.amount) == [600, 300])
}

@Test func theSameWinRecordedTwiceIsOneWin() {
    let later = now.addingTimeInterval(60)
    let twice = season(
        members: members() + [.init(id: "Ana", name: "Ana", paidAt: nil)],
        wins: [win(.week(1), "Ana"), win(.week(1), "Ana", paid: true, at: later)]
    )
    #expect(twice.awards.count == 1)
    #expect(twice.awards.first?.amount == 900, "Not half of it twice")
    #expect(twice.awards.first?.isPaid == true)
    #expect(twice.members.count == 8)
    #expect(twice.paidCount == 8)
}

// MARK: - Where it stands

@Test func whatIsOwedAddsUpPerPerson() {
    let owing = season(wins: [
        win(.week(1), "Ana"), win(.week(2), "Ben", paid: true), win(.week(3), "Ana"), win(.week(4), "Cleo"), win(.champion, "Ana"),
    ])
    #expect(owing.owed.map(\.name) == ["Ana", "Cleo"])
    #expect(owing.owed.map(\.total) == [16_800, 900])
    #expect(owing.owed.map(\.reasons) == ["Weeks 1 and 3, Champion", "Week 4"])
}

@Test func aWonWeekCountsEvenPastTheEnd() {
    let long = season(weeks: 3, wins: [win(.week(5), "Ana")])
    #expect(long.weeks == [1, 2, 3, 4, 5])
    #expect(long.firstUndecidedWeek == 1)
}

@Test func theStatusIsTheNextThingToDo() {
    let later = now.addingTimeInterval(86_400 * 3)
    #expect(season(members: []).statusText(asOf: now) == "Add who's in")
    #expect(season(draft: later).status(asOf: now) == .draft(later))
    #expect(season(members: members(paid: false)).statusText(asOf: now) == "8 buy-ins due")
    #expect(season(draft: now.addingTimeInterval(-60)).statusText(asOf: now) == "Week 1 winner needed")

    let weeks = (1...3).map { win(.week($0), "Ana", paid: true) }
    #expect(season(weeks: 4, wins: weeks).statusText(asOf: now) == "Week 4 winner needed")
    #expect(season(weeks: 4, wins: weeks + [win(.week(4), "Ben")]).statusText(asOf: now) == "1 payout due")
    #expect(season(weeks: 3, wins: weeks).statusText(asOf: now) == "Champion needed")
    let won = weeks + [win(.champion, "Dev", paid: true)]
    #expect(season(runnerUp: 100, weeks: 3, wins: won).statusText(asOf: now) == "Runner-up needed")
    #expect(season(weeks: 3, wins: won).statusText(asOf: now) == "Dev won")
}

@Test func theHomeRowIsAboutTheLatestSeason() {
    #expect(FantasyGlance([], asOf: now).homeDetail == "Add your league")
    let glance = FantasyGlance([
        season(2023, weeks: 1, wins: [win(.week(1), "Ana", paid: true), win(.champion, "Ana", paid: true)]),
        season(2024, wins: [win(.week(1), "Ben", paid: true), win(.week(2), "Ana", paid: true), win(.week(3), "Ben", paid: true)]),
    ], asOf: now)
    #expect(glance.homeDetail == "2024 · Week 4 winner needed")
    #expect(glance.leaders.map(\.name) == ["Ben", "Ana"])
    #expect(glance.leaders.map(\.wins) == [2, 1])
}

// MARK: - The message

@Test func theSummaryTotalsEachPerson() {
    let done = season(runnerUp: 3000, weeks: 4, wins: [
        win(.week(1), "Ben"), win(.week(2), "Ana"), win(.week(3), "Ben"), win(.week(4), "Cleo"),
        win(.runnerUp, "Dev"), win(.champion, "Ana"),
    ])
    #expect(done.summary() == """
    Fantasy Football 2024

    Weekly winners:
    Ben - \(FantasyMoney.text(1800))
    Ana - \(FantasyMoney.text(900))
    Cleo - \(FantasyMoney.text(900))

    Runner-up:
    Dev - \(FantasyMoney.text(3000))

    Championship:
    Ana - \(FantasyMoney.text(17_400))
    """)
}

@Test func theSummaryNeverMakesUpAnAmount() {
    #expect(season().summary() == nil)
    let unknown = season(buyIn: nil, weekly: nil, wins: [win(.week(1), "Ben"), win(.week(2), "Ben")])
    #expect(unknown.summary(leagueName: "Our League") == """
    Our League 2024

    Weekly winners:
    Ben - 2 wins

    Championship:
    Still to be decided
    """)
}

// MARK: - Records

@Test func recordsAddUpEverySeason() throws {
    let records = FantasyRecords([
        season(2022, buyIn: nil, weekly: nil, weeks: 3, wins: [win(.week(1), "Ben"), win(.week(2), "Ben"), win(.week(3), "Ben"), win(.champion, "Ben")]),
        season(2023, wins: [win(.week(1), "Ana"), win(.week(2), "Ben"), win(.week(4), "Ana"), win(.champion, "Ana"), win(.runnerUp, "Ben")]),
        season(2024, members: members(4), wins: [win(.week(1), "Ana"), win(.week(2), "Ana"), win(.champion, "Ana")]),
    ], everyone: [("Zoe", "Zoe")])

    let ana = try #require(records.person("Ana"))
    #expect((ana.titles, ana.weeklyWins, ana.seasons) == (2, 4, 3))
    // 2024's pot is only four people's: 12,000 − 9,000.
    #expect(ana.winnings == 1800 + 15_000 + 1800 + 3000)
    #expect(ana.buyIns == 6000, "2022's isn't known, so it isn't counted as nothing")
    #expect(ana.net == ana.winnings - 6000)
    #expect(ana.years.map(\.year) == [2024, 2023, 2022])

    let ben = try #require(records.person("Ben"))
    #expect((ben.titles, ben.runnerUps, ben.weeklyWins) == (1, 1, 4))
    #expect(ben.years.last?.net == nil)
    #expect(ben.detail == "1 title · 1 runner-up · 4 weekly wins · 3 seasons")

    #expect(records.person("Zoe")?.detail == "No seasons yet")
    #expect(records.person("Zoe")?.net == nil)
    #expect(records.unknownYears == [2022])
    #expect(records.moneyNote == "2022 isn't in the money: its amounts aren't known.")
}

@Test func recordsSortEachWay() {
    let records = FantasyRecords([
        season(2023, wins: [win(.champion, "Cleo"), win(.week(1), "Ben"), win(.week(2), "Ben")]),
        season(2024, buyIn: nil, weekly: nil, wins: [win(.champion, "Dev"), win(.week(1), "Ben")]),
    ], everyone: [("Zoe", "Zoe")])
    #expect(records.sorted(by: .titles).prefix(3).map(\.name) == ["Cleo", "Dev", "Ben"])
    #expect(records.sorted(by: .weeklyWins).first?.name == "Ben")
    #expect(records.sorted(by: .net).first?.name == "Cleo")
    #expect(records.sorted(by: .net).last?.name == "Zoe")
}

@Test func leagueRecordsNameEveryoneWhoHoldsOne() {
    #expect(FantasyRecords.longestRun([9, 2, 3, 4, 6, 7]) == 3)
    #expect(FantasyRecords.longestRun([]) == 0)
    let records = FantasyRecords([
        season(2023, wins: [win(.week(1), "Ana"), win(.week(2), "Ana"), win(.week(9), "Ben"), win(.week(10), "Ben"), win(.champion, "Ana")]),
        season(2024, wins: [win(.week(1), "Ben"), win(.champion, "Ben")]),
    ])
    #expect(records.mostWeeklyWinsInASeason == .init(count: 2, holders: ["Ana, 2023", "Ben, 2023"]))
    // Ben's last week of 2023 and first of 2024 aren't in a row.
    #expect(records.longestStreak == .init(count: 2, holders: ["Ana, 2023", "Ben, 2023"]))
    #expect(records.mostTitles == .init(count: 1, holders: ["Ana", "Ben"]))
    #expect(FantasyRecords([season()]).mostTitles == nil)
    #expect(LeagueRecord.all(records).map(\.value) == ["2", "1", "2 weeks"])
}

// MARK: - Drafts

@Test func aNewSeasonCopiesTheLastWithNothingPaid() {
    let last = season(2024, runnerUp: 3000, weeks: 13, draft: now, wins: [win(.champion, "Ana")])
    let draft = SeasonDraft.new(after: last, asOf: now, locale: us)
    #expect(draft.year == 2025)
    #expect((draft.buyIn, draft.weeklyPrize, draft.runnerUpPrize) == ("30", "9", "30"))
    #expect(draft.weekCount == 13)
    #expect(!draft.hasDraft)
    #expect(draft.members.map(\.name) == names)
    #expect(SeasonDraft.new(after: nil, asOf: now).year == 2026)
    #expect(draft.preview(locale: us).championShare == 24_000 - 13 * 900 - 3000)
}

@Test func aDraftSaysWhatStopsItBeingSaved() {
    var draft = SeasonDraft.new(after: season(2024), asOf: now, locale: us)
    #expect(draft.problem(takenYears: [2024], locale: us) == nil)
    #expect(draft.problem(takenYears: [2025], locale: us) == .yearTaken(2025))
    draft.buyIn = "lots"
    #expect(draft.problem(takenYears: [], locale: us) == .unreadableAmount("lots"))
    draft.buyIn = " "
    #expect(draft.problem(takenYears: [], locale: us) == nil, "Blank is not known")
}

@Test func addingByNameFindsWhoIsThere() {
    var draft = SeasonDraft(year: 2024, draftDate: now)
    draft.add(" ana ", among: [("a", "Ana")])
    draft.add("ANA", among: [("a", "Ana")])
    draft.add("Ben", among: [("a", "Ana")])
    draft.add("  ", among: [])
    #expect(draft.members.map(\.id) == ["a", "new:ben"])
    #expect(draft.members.map(\.isNew) == [false, true])
}

@Test func draftPositionsSwapAndCloseUp() {
    var draft = SeasonDraft(year: 2024, draftDate: now)
    for name in ["Ana", "Ben", "Cleo"] { draft.add(name, among: []) }
    for (index, member) in draft.members.enumerated() { draft.setPosition(index + 1, for: member.id) }
    draft.setPosition(3, for: "new:ana")
    #expect(draft.members.map(\.position) == [3, 2, 1])
    draft.remove("new:cleo")
    #expect(draft.members.map(\.position) == [2, 1])
    draft.setPosition(nil, for: "new:ben")
    #expect(draft.members.map(\.position) == [2, nil])
}

@Test func onlyWebLinksOpen() {
    #expect(FantasyLink.url("example.com/league")?.absoluteString == "https://example.com/league")
    #expect(FantasyLink.url(" https://example.com/x ") != nil)
    for bad in ["", "not a link", "javascript:alert(1)", "file:///etc/hosts", "word"] { #expect(FantasyLink.url(bad) == nil, "\(bad)") }
}
