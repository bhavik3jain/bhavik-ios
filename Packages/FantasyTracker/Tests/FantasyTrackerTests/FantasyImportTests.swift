import Foundation
import Testing
@testable import FantasyTracker

/// Invented, in the shape these notes come in: headings, checkboxes that are
/// people and checkboxes that are rules, tables pasted with tabs, and names
/// that change from one year to the next.
enum NoteSamples {
    static let league = """
    Our Fantasy Football Years

    Fantasy Football 2019
    - [x] Priya
    - [x] Lucia\u{20}
    - [x] Theo
    - [ ] Omar

    Week\tWinner\tPaid Out (Yes/No)
    1\tPriya\tYes
    2\tLu\tyes
    3\tTheo\tNO
    Finals 1st Place\tTheo\tYes
    Finals 2nd Place\tOmar\tYes
    Fantasy Football 2020

    Come and join us.

    League ID: 4242424
    Password: hunter2

    Click to sign up: https://example.com/join?leagueId=4242424

    Members:
    - [x] Priya
    - [x] Lucia
    - [x] Theo Marsh
    - [x] Omar

    Winnings:
    Week\tWinner\tPaid Out
    1\tOmar\tYes
    2\tTheo\tYes
    3\t\t
    4\tPriya / Lucia\tNo
    Finals\t\t
    Fantasy Football 2021

    Link to Fantasy League: https://example.com/league/7

    Rules:
    - [ ] Buy in is 40 dollars. Pay up before we draft
    - [ ] Highest points get 6 dollars? Or skip it

    Setting the draft for Sept 7th at 7:15pm. Shout if that's no good.
    Whoever wins the quiz picks first in the draft order.

    Weekly winners:
    Priya - 12
    Omar - 12

    Championship:
    Theo - 136

    See you all in August 2022!

    Members:
    - [x] Omar
    - [x] Theo
    - [x] Lucia
    - [ ] Priya

    Winnings:
    Week\tWinner\tPaid Out
    1\tPriya\tYes
    2\tOmar \tYes
    3\tPriya\tYes
    4\tLucia\tYes
    Finals\tTheo\tYes
    """

    static let years = [2019, 2020, 2021]
}

let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

private func parsed(_ text: String) throws -> FantasyNote.Season {
    try #require(FantasyNote.parse(text, calendar: utc).first)
}

// MARK: - Headings

@Test(arguments: [
    ("Fantasy Football 2021", 2021), ("  ## fantasy football 2019: ", 2019), ("Football League 2020", 2020),
])
func headingsEndInTheYear(line: String, year: Int) {
    #expect(FantasyNote.heading(line) == year)
}

@Test(arguments: [
    "Our Fantasy Football Years", "See you all in August 2022!", "Fantasy Football", "2021", "- [ ] Fantasy football 2021",
    "Fantasy football is back, and I can't wait to see everyone again in 2021", "Fantasy 12021",
])
func otherLinesAreNoHeading(line: String) {
    #expect(FantasyNote.heading(line) == nil)
}

// MARK: - A whole note

@Test func everySeasonIsReadOutOfOnePaste() throws {
    let seasons = FantasyNote.parse(NoteSamples.league, calendar: utc)
    #expect(seasons.map(\.year) == NoteSamples.years)

    let first = seasons[0]
    #expect(first.members.map(\.name) == ["Priya", "Lucia", "Theo", "Omar"])
    #expect(first.members.map(\.isPaid) == [true, true, true, false])
    #expect(first.rows.map(\.slot) == [.week(1), .week(2), .week(3), .champion, .runnerUp])
    #expect(first.rows.map(\.isPaid) == [true, true, false, true, true])
    #expect(first.buyIn == nil)
    #expect(first.weekCount == 3, "Over, so it was a short season")

    let second = seasons[1]
    #expect(second.members.count == 4)
    #expect(second.weekCount == 14, "Not over, so the table's just not filled in")
    #expect(second.rows.first { $0.slot == .week(3) }?.winners == [])
    #expect(second.rows.first { $0.slot == .week(4) }?.winners == ["Priya", "Lucia"])
    #expect(second.rows.first { $0.slot == .champion }?.winners == [])
    #expect(second.droppedPassword)
    #expect(second.notes == "Come and join us.\nLeague ID: 4242424\nClick to sign up: https://example.com/join?leagueId=4242424")

    let third = seasons[2]
    #expect(third.members.map(\.name) == ["Omar", "Theo", "Lucia", "Priya"], "Rules and totals aren't people")
    #expect((third.buyIn, third.weeklyPrize) == (4000, 600))
    #expect(third.unsure == ["Highest points get 6 dollars? Or skip it"])
    #expect(third.leagueLink == "https://example.com/league/7")
    #expect(third.draftDate == utc.date(from: DateComponents(year: 2021, month: 9, day: 7, hour: 19, minute: 15)))
    #expect(third.draftOrderNote == "Whoever wins the quiz picks first in the draft order.")
    #expect(third.totals.map(\.name) == ["Priya", "Omar", "Theo"])
    #expect(third.totals.map(\.cents) == [1200, 1200, 13_600])
    #expect(third.notes.contains("Setting the draft for Sept 7th"))
    #expect(third.notes.contains("See you all in August 2022!"))
}

@Test func aPasswordIsNeverKept() throws {
    for line in ["Password: hunter2", "the passcode is hunter2", "Password:\nhunter2", "PWD hunter2", "https://example.com/?password=hunter2"] {
        let season = try parsed("Fantasy Football 2020\n\(line)\nBring snacks")
        #expect(!"\(season)".contains("hunter2"), "\(line)")
        #expect(season.notes == "Bring snacks", "\(line)")
    }
}

// MARK: - Tables

@Test(arguments: [
    "1\tAna\tYes", "1  Ana   yes", "| 1 | Ana | YES |", "1 | Ana | Yes", "Week 1\t Ana \t yes ", "1 Ana Yes",
])
func tablesComeInManyShapes(line: String) throws {
    let season = try parsed("Fantasy Football 2020\n\(line)")
    #expect(season.rows == [.init(slot: .week(1), winners: ["Ana"], isPaid: true)])
}

@Test func blankWinnersAreUndecided() throws {
    let season = try parsed("Fantasy Football 2020\n| Week | Winner | Paid |\n|---|:-:|---|\n| 1 | | |\n| 2 | TBD | No |\nFinals")
    #expect(season.rows.map(\.slot) == [.week(1), .week(2), .champion])
    #expect(season.rows.allSatisfy { $0.winners.isEmpty && !$0.isPaid })
    #expect(season.members.isEmpty)
    #expect(try parsed("Fantasy Football 2020\nWeek\tWinner\n1  No").rows == [.init(slot: .week(1), winners: [], isPaid: false)])
}

@Test func theWeekCountFollowsTheTable() throws {
    let long = (1...16).map { "\($0)\t\($0 < 3 ? "Ana" : "")\t" }.joined(separator: "\n")
    #expect(try parsed("Fantasy Football 2020\n\(long)").weekCount == 16)
    #expect(try parsed("Fantasy Football 2020\n1\tAna\tYes").weekCount == 14)
    #expect(try parsed("Fantasy Football 2020\n- [x] Ana").weekCount == 14)
}

@Test func windowsLineEndingsAndNonBreakingSpacesAreFine() throws {
    let season = try parsed("Fantasy Football 2020\r\n- [x]\u{00A0}Ana\u{00A0}\r\n1\tAna\u{00A0}\tYes\r\n")
    #expect(season.members == [.init(name: "Ana", isPaid: true)])
    #expect(season.rows.first?.winners == ["Ana"])
}

// MARK: - Rules

private struct Rule {
    let line: String
    var buyIn: Int?
    var weekly: Int?
    var runnerUp: Int?
}

@Test(arguments: [
    Rule(line: "- [ ] Buy in is 40 dollars. Pay before the draft", buyIn: 4000),
    Rule(line: "- [x] Buy-in: $40", buyIn: 4000),
    Rule(line: "- [ ] $6.50 every week to the high score", weekly: 650),
    Rule(line: "- [ ] Highest points get 6 dollars each week", weekly: 600),
    Rule(line: "- [ ] 2nd place gets 25 bucks", runnerUp: 2500),
    Rule(line: "Buy-in: $1,200", buyIn: 120_000),
    Rule(line: "Weekly prize: $6", weekly: 600),
])
private func rulesGiveTheAmounts(rule: Rule) throws {
    let season = try parsed("Fantasy Football 2020\n\(rule.line)")
    #expect(season.buyIn == rule.buyIn)
    #expect(season.weeklyPrize == rule.weekly)
    #expect(season.runnerUpPrize == rule.runnerUp)
    #expect(season.members.isEmpty)
    #expect(season.notes.isEmpty)
}

@Test func otherCheckboxesAreNotes() throws {
    let season = try parsed("Fantasy Football 2020\n- [ ] No trades after week 10\n- [ ] Be nice to each other this time.\n- [x] Ana Maria Lopez")
    #expect(season.members.map(\.name) == ["Ana Maria Lopez"])
    #expect(season.notes == "No trades after week 10\nBe nice to each other this time.")
    #expect(season.buyIn == nil)
}

@Test(arguments: [
    ("Draft is August 28 at 8pm", 8, 28, 20, 0), ("The draft: 9/4, 19:30", 9, 4, 19, 30), ("Drafting on Sept. 1st", 9, 1, 12, 0),
])
func draftDatesAreInThatYear(line: String, month: Int, day: Int, hour: Int, minute: Int) throws {
    let season = try parsed("Fantasy Football 2020\n\(line)")
    #expect(season.draftDate == utc.date(from: DateComponents(year: 2020, month: month, day: day, hour: hour, minute: minute)))
}

@Test func aDayThatDoesNotExistIsNoDraft() throws {
    #expect(try parsed("Fantasy Football 2020\nDraft on September 31st").draftDate == nil)
    #expect(try parsed("Fantasy Football 2020\nMarket 5 draft picks").draftDate == nil)
}

// MARK: - Names

@Test func aNameOnlyMatchesWhenItCanOnlyBeOnePerson() {
    let people: [FantasyNames.Candidate] = [
        .init(id: "1", name: "Lucia"), .init(id: "2", name: "Theo Marsh", aliases: ["Teddy"]), .init(id: "3", name: "Theodora"), .init(id: "4", name: "José"),
    ]
    func find(_ name: String) -> String? { FantasyNames.find(name, among: people).map { "\($0.id) \($0.match)" } }
    #expect(find(" lucia ") == "1 exact")
    #expect(find("JOSE") == "4 exact")
    #expect(find("teddy") == "2 alias")
    #expect(find("Lu") == "1 prefix")
    #expect(find("Lucia Reyes") == "1 prefix")
    #expect(find("Theo") == nil, "Two it could be")
    #expect(find("Nobody") == nil)
    #expect(find("") == nil)
}

@Test func onePersonAcrossYearsThatWriteThemDifferently() throws {
    let plan = FantasyImportPlan(FantasyNote.parse(NoteSamples.league, calendar: utc))
    #expect(plan.people.map(\.name) == ["Lucia", "Omar", "Priya", "Theo Marsh"], "The longer name is the one to keep")
    #expect(plan.seasons.map(\.year) == [2021, 2020, 2019])
    #expect(plan.seasons.allSatisfy { $0.members.count == 4 })

    let links = Dictionary(uniqueKeysWithValues: plan.links.map { ($0.written, $0) })
    #expect(Set(links.keys) == ["Lu", "Theo Marsh", "Theo"])
    #expect(links["Lu"]?.years == [2019])
    #expect(links["Theo"]?.years == [2020, 2021])
    #expect(plan.links.allSatisfy { !$0.isMissingFromMembers })
    #expect(plan.seasons[2].detail == "4 members · 3 weeks · Theo Marsh won")
    #expect(plan.seasons[1].ledger.awards(for: .week(4)).count == 2)
}

@Test func twoMembersAreNeverMatchedToOnePerson() {
    let plan = FantasyImportPlan(FantasyNote.parse("""
    Fantasy Football 2020
    - [x] Theo
    Fantasy Football 2021
    - [x] Theo Marsh
    - [x] Theo Banks
    Fantasy Football 2022
    - [x] Theo
    - [x] Theo Marsh
    """, calendar: utc))
    #expect(plan.people.map(\.name).sorted() == ["Theo", "Theo Banks", "Theo Marsh"])
    #expect(plan.seasons.map(\.members.count) == [2, 2, 1])
}

@Test func aShortFormDoesNotTakeAFullNameFurtherDown() {
    let plan = FantasyImportPlan(
        FantasyNote.parse("Fantasy Football 2021\n- [x] Theo\n- [x] Theo Marsh", calendar: utc),
        people: [.init(id: "t", name: "Theo Marsh", aliases: ["Theo"])]
    )
    #expect(plan.people.count == 2)
    #expect(plan.seasons[0].members.contains { $0.personID == "t" })
}

@Test func aWinnerNobodyListedIsPointedOut() throws {
    let plan = FantasyImportPlan(FantasyNote.parse("Fantasy Football 2021\n- [x] Ana\n1\tGus\tYes\n2\tAna\tYes", calendar: utc))
    let link = try #require(plan.links.first)
    #expect(link.isMissingFromMembers)
    #expect(link.match == .none)
    #expect(plan.seasons[0].members.count == 1, "The pot is the members', so nobody's added to it")
    #expect(plan.seasons[0].wins.count == 2)
}

@Test func aMatchCanBeChanged() throws {
    let note = FantasyNote.parse("Fantasy Football 2021\n- [x] Lucia\n- [x] Omar\n1\tLu\tYes\nFantasy Football 2022\n- [x] Lucia\n- [x] Omar\n1\tLu\tYes", calendar: utc)
    let plan = FantasyImportPlan(note)
    let link = try #require(plan.links.first)
    #expect(link.years == [2021, 2022])

    let omar = try #require(plan.people.first { $0.name == "Omar" })
    let choices = Dictionary(uniqueKeysWithValues: link.keys.map { ($0, FantasyImportPlan.Choice.person(id: omar.id, name: omar.name)) })
    let changed = FantasyImportPlan(note, choices: choices)
    #expect(changed.seasons.allSatisfy { $0.wins.map(\.personID) == [omar.id] })
    #expect(changed.links.count == 1, "Still there to be changed back")

    let fresh = FantasyImportPlan(note, choices: choices.mapValues { _ in .someoneNew })
    #expect(fresh.people.map(\.name) == ["Lu", "Lucia", "Omar"], "One new person, not one a year")
}

// MARK: - What looks wrong

@Test func totalsAddedUpWrongAreSaid() {
    let plan = FantasyImportPlan(FantasyNote.parse(NoteSamples.league, calendar: utc))
    // Four at $40 is $160, less four weeks at $6 is $136.
    #expect(plan.seasons[0].ledger.championShare == 13_600)
    #expect(plan.seasons[0].notices.filter { $0.contains("table") } == [
        "The note adds up \(FantasyMoney.text(1200)) for weekly wins for Omar. The table gives \(FantasyMoney.text(600)).",
        "The note's totals leave out Lucia. The table gives them \(FantasyMoney.text(600)).",
    ])
    #expect(plan.seasons[0].notices.contains { $0.contains("question mark") })
    #expect(plan.seasons[1].notices.contains("A line with a password in it is left out."))
}

@Test func aSeasonHereOrPastedTwiceIsSkipped() {
    let text = "Fantasy Football 2020\n- [x] Ana\nFantasy Football 2021\n- [x] Ana\nFantasy Football 2021\n- [x] Ana"
    let plan = FantasyImportPlan(FantasyNote.parse(text, calendar: utc), years: [2020])
    #expect(plan.seasons.map(\.isInApp) == [false, false, true])
    #expect(plan.seasons.map(\.isRepeat) == [true, false, false])
    #expect(plan.defaultSelection == [1])
}
