import Core
import CoreData
import Foundation
import Testing
@testable import FinanceTracker

// Everyone and every account here is invented.

private typealias Fixture = ReportDataFixture

@MainActor
private struct PointsHousehold {
    let household = Fixture.household()
    let card: SharedFinancePointsAccount
    let hotel: SharedFinancePointsAccount

    init() {
        let owners = household.sortedOwners
        owners[0].name = "Robin"
        owners[1].name = "Sam"
        card = SharedFinancePointsAccount(name: "Travel Card", kind: .creditCard, household: household, owner: owners[0])
        hotel = SharedFinancePointsAccount(name: "Harbor Hotels", kind: .hotel, household: household, owner: owners[1])
    }

    var context: NSManagedObjectContext { household.managedObjectContext! }
}

private let prices = MetalPrices(gold: 4_000, silver: 50)

// MARK: - Input and totals

@Test func pointsInputReadsWholeNumbersHoweverTheyAreTyped() {
    #expect(FinancePointsInput.parse("184,250") == 184_250)
    #expect(FinancePointsInput.parse(" 184 250 ") == 184_250)
    #expect(FinancePointsInput.parse("0") == 0)
    #expect(FinancePointsInput.parse("") == nil)
    #expect(FinancePointsInput.parse("—") == nil)
    #expect(FinancePointsInput.parse("٤٢") == 42)
    #expect(FinancePointsInput.parse(String(repeating: "9", count: 40)) == 999_999_999_999_999)
    #expect(FinancePointsInput.parse(1_234_567.formatted()) == 1_234_567)
}

@Test func pointsAndMilesAreNeverAddedTogether() {
    var total = FinancePointsTotal()
    #expect(total.summary == "0 pts")
    total.add(1_000, in: .points)
    total.add(500, in: .points)
    #expect(total.summary == "\(1_500.formatted()) pts")
    total.add(2_000, in: .miles)
    #expect(total.summary == "\(1_500.formatted()) pts · \(2_000.formatted()) mi")
}

// MARK: - Starting and finishing a month

@Test @MainActor func aNewMonthGivesEveryOpenPointsAccountAnUneditedBalance() throws {
    let points = PointsHousehold()
    points.hotel.isArchived = true
    let first = MonthRollover.startFirstMonth(in: points.household, asOf: Fixture.now)
    #expect(first.pointsBalances?.count == 1)
    let made = try #require(first.pointsBalance(for: points.card))
    #expect(made.amount == 0 && !made.edited)
    #expect(first.points(for: points.card) == nil, "A zero nobody typed isn't a balance")

    first.setPoints(1_000, for: points.card)
    points.hotel.isArchived = false
    let second = try #require(MonthRollover.startMonth(after: first))
    #expect(second.pointsBalances?.count == 2)
    #expect(second.pointsBalances?.allSatisfy { !$0.edited && $0.amount == 0 } == true)
}

@Test @MainActor func aMonthIsNotFinishedUntilEveryPointsAccountIsDone() {
    let points = PointsHousehold()
    let month = MonthRollover.startFirstMonth(in: points.household, asOf: Fixture.now)
    #expect(MonthRollover.missingPoints(in: month) == [points.card, points.hotel])
    #expect(!MonthRollover.finish(month, prices: prices))
    #expect(!month.isClosed)
    #expect(month.goldPricePerOz == 0, "Refused, it changes nothing")

    month.setPoints(1_000, for: points.card)
    #expect(MonthRollover.missingPointsText(in: month)?.contains("Harbor Hotels") == true)
    #expect(MonthRollover.missingPointsText(in: month)?.contains("Travel Card") == false)
    #expect(MonthRollover.pointsProgress(of: month) == MonthProgress(updated: 1, total: 2))

    // None at all is an answer.
    month.setPoints(0, for: points.hotel)
    #expect(month.points(for: points.hotel) == 0)
    #expect(MonthRollover.missingPointsText(in: month) == nil)
    #expect(MonthRollover.finish(month, prices: prices, asOf: Fixture.now))
    #expect(month.closedAt == Fixture.now)
    #expect(month.goldPricePerOz == 4_000)
    #expect(month.silverPricePerOz == 50)
}

@Test @MainActor func twoAccountsOfOneNameAreToldApartByWhoseTheyAre() {
    let points = PointsHousehold()
    points.hotel.name = "Travel Card"
    let month = MonthRollover.startFirstMonth(in: points.household, asOf: Fixture.now)
    let text = MonthRollover.missingPointsText(in: month) ?? ""
    #expect(text.contains("Travel Card (Robin)"))
    #expect(text.contains("Travel Card (Sam)"))
}

@Test @MainActor func noChangeTakesTheLastBalanceEntered() {
    let points = PointsHousehold()
    let august = Fixture.month(Fixture.august, in: points.household)
    august.setPoints(5_000, for: points.card)
    // September came and went without one.
    _ = Fixture.month(Fixture.september, in: points.household)
    let october = Fixture.month(Fixture.october, in: points.household, closed: false)

    #expect(MonthRollover.previousPoints(for: points.card, in: october)?.amount == 5_000)
    #expect(PointsEntry(account: points.card, month: october).previousText == "August \(5_000.formatted()) pts")
    #expect(MonthRollover.unchangeablePoints(in: october) == [points.card], "The hotel has nothing to be unchanged from")
    MonthRollover.confirmUnchangedPoints(in: october)
    #expect(october.points(for: points.card) == 5_000)
    #expect(PointsEntry(account: points.card, month: october).change == 0)
    #expect(MonthRollover.missingPoints(in: october) == [points.hotel])
}

@Test @MainActor func noChangeForTheRestLeavesTypedBalancesAlone() {
    let points = PointsHousehold()
    let september = Fixture.month(Fixture.september, in: points.household)
    september.setPoints(5_000, for: points.card)
    september.setPoints(7_000, for: points.hotel)
    let october = Fixture.month(Fixture.october, in: points.household, closed: false)
    october.setPoints(5_500, for: points.card)
    MonthRollover.confirmUnchangedPoints(in: october)
    #expect(october.points(for: points.card) == 5_500)
    #expect(october.points(for: points.hotel) == 7_000)
}

@Test @MainActor func emptyingAFieldTakesTheEntryBackOnlyWhileTheMonthIsOpen() {
    let points = PointsHousehold()
    let month = MonthRollover.startFirstMonth(in: points.household, asOf: Fixture.now)
    month.setPoints(5_000, for: points.card)
    month.clearPoints(for: points.card)
    #expect(month.points(for: points.card) == nil)
    month.setPoints(5_000, for: points.card)
    month.close(asOf: Fixture.now)
    month.clearPoints(for: points.card)
    #expect(month.points(for: points.card) == 5_000)
}

@Test @MainActor func aClosedMonthNeverBecomesUnfinished() {
    // Finished before there were any points accounts.
    let household = Fixture.household()
    let september = Fixture.month(Fixture.september, in: household)
    #expect(MonthRollover.checklist(of: september).points.total == 0)
    let card = SharedFinancePointsAccount(name: "Travel Card", kind: .creditCard, household: household)
    #expect(MonthRollover.missingPoints(in: september).isEmpty)
    #expect(MonthRollover.pointsAccounts(in: september).isEmpty)
    #expect(MonthRollover.pointsProgress(of: september).total == 0)

    // Nothing typed in the editor leaves a closed month as it was.
    MonthRollover.recordPoints(nil, for: card, in: household)
    #expect((september.pointsBalances ?? []).isEmpty)

    // An earlier month reopened isn't asked about an account added since.
    let october = Fixture.month(Fixture.october, in: household, closed: false)
    september.reopen()
    #expect(MonthRollover.missingPoints(in: september).isEmpty)
    #expect(MonthRollover.missingPoints(in: october) == [card], "The latest month is, even with no row for it yet")
}

@Test @MainActor func aNewAccountJoinsTheOpenMonth() {
    let household = Fixture.household()
    let month = MonthRollover.startFirstMonth(in: household, asOf: Fixture.now)
    let card = SharedFinancePointsAccount(name: "Travel Card", kind: .creditCard, household: household)
    MonthRollover.recordPoints(nil, for: card, in: household)
    MonthRollover.recordPoints(nil, for: card, in: household)
    #expect(month.pointsBalances?.count == 1)
    #expect(MonthRollover.missingPoints(in: month) == [card])
    MonthRollover.recordPoints(900, for: card, in: household)
    #expect(month.pointsBalances?.count == 1)
    #expect(month.points(for: card) == 900)
}

@Test @MainActor func archivingAnAccountFreesTheOpenMonth() {
    let points = PointsHousehold()
    let month = MonthRollover.startFirstMonth(in: points.household, asOf: Fixture.now)
    month.setPoints(1_000, for: points.card)
    points.hotel.isArchived = true
    #expect(MonthRollover.missingPoints(in: month).isEmpty)
    #expect(MonthRollover.pointsAccounts(in: month) == [points.card])
}

// MARK: - Not money

@Test @MainActor func pointsStayOutOfTheMoney() throws {
    let standard = Fixture.standard()
    let before = MonthSummary(month: standard.september, cards: [], metals: [], filter: .all, live: nil)
    let progress = MonthRollover.progress(of: standard.september)
    let brief = ReportBrief(data: try #require(Fixture.report(.month(Fixture.september), standard.household)))
    let sheet = FinanceMonthDocument(month: standard.september)

    let card = SharedFinancePointsAccount(name: "Travel Card", kind: .creditCard, household: standard.household)
    standard.september.setPoints(123_456, for: card)

    #expect(MonthSummary(month: standard.september, cards: [], metals: [], filter: .all, live: nil).netWorth == before.netWorth)
    #expect(MonthRollover.progress(of: standard.september) == progress)
    let report = try #require(Fixture.report(.month(Fixture.september), standard.household))
    #expect(ReportBrief(data: report).fingerprint == brief.fingerprint, "The review isn't written again for points")
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    #expect(try encoder.encode(FinanceMonthDocument(month: standard.september)) == encoder.encode(sheet))
}

@Test @MainActor func aMonthWaitingOnlyForPointsIsStillTheReportedOne() {
    let points = PointsHousehold()
    _ = Fixture.month(Fixture.september, in: points.household, gold: 1, silver: 1)
    let october = Fixture.month(Fixture.october, in: points.household, gold: 2, silver: 2, closed: false)
    #expect(MonthRollover.missingPoints(in: october).count == 2)
    #expect(FinanceHome.reportedMonth(for: october, live: nil) == october)
    let checklist = MonthRollover.checklist(of: october)
    #expect(checklist.balances.isComplete)
    #expect(checklist.label == "\(checklist.balances.label) · 0 of 2 points")
    #expect(checklist.fraction == 0.5)
}

@Test func withNoPointsAccountsTheChecklistReadsAsBefore() {
    let checklist = MonthChecklist(balances: MonthProgress(updated: 3, total: 9), points: MonthProgress(updated: 0, total: 0))
    #expect(checklist.label == checklist.balances.label)
    #expect(checklist.fraction == checklist.balances.fraction)
}

// MARK: - History, expiry, groups

@Test @MainActor func historyRunsNewestFirstAndTheFirstBalanceIsNoChange() {
    let points = PointsHousehold()
    Fixture.month(Fixture.august, in: points.household).setPoints(5_000, for: points.card)
    Fixture.month(Fixture.september, in: points.household).setPoints(4_700, for: points.card)
    _ = MonthRollover.startMonth(after: points.household.month(for: Fixture.september)!)
    let history = points.card.history
    #expect(history.map(\.period) == [Fixture.september, Fixture.august], "October isn't entered yet")
    #expect(history.map(\.changeText) == ["−300", nil])
    #expect(points.card.figure(through: Fixture.august)?.amount == 5_000)
    #expect(points.card.figure(before: Fixture.august) == nil)
}

@Test @MainActor func expiringSoonCountsWhatHasAlreadyExpired() {
    let points = PointsHousehold()
    let now = Fixture.now
    points.card.expiresAt = now.addingTimeInterval(-5 * 86_400)
    points.hotel.expiresAt = now.addingTimeInterval(89 * 86_400)
    #expect(FinancePointsGrouping.expiringSoon([points.hotel, points.card], asOf: now) == [points.card, points.hotel])
    #expect(points.card.expiryText(asOf: now)?.hasPrefix("Expired") == true)
    #expect(points.hotel.expiryText(asOf: now)?.hasPrefix("Expires") == true)
    points.hotel.expiresAt = now.addingTimeInterval(91 * 86_400)
    points.card.isArchived = true
    #expect(FinancePointsGrouping.expiringSoon([points.hotel, points.card], asOf: now).isEmpty)
}

@Test @MainActor func pointsAreGroupedByPersonWithNoOneLast() {
    let points = PointsHousehold()
    let loose = SharedFinancePointsAccount(name: "", kind: .airline, household: points.household)
    loose.program = "Skyline Miles"
    let month = Fixture.month(Fixture.september, in: points.household)
    month.setPoints(1_000, for: points.card)
    month.setPoints(2_000, for: loose)
    let groups = FinancePointsGrouping.byOwner([loose, points.hotel, points.card])
    #expect(groups.map(\.title) == ["Robin", "Sam", "No one"])
    #expect(groups.map(\.total) == [FinancePointsTotal(points: 1_000), FinancePointsTotal(), FinancePointsTotal(miles: 2_000)])
    #expect(loose.displayName == "Skyline Miles")
}

// MARK: - Two devices

@Test @MainActor func twoDevicesBalancesForOneMonthReadAsOneAndFold() throws {
    let points = PointsHousehold()
    let mine = Fixture.month(Fixture.october, in: points.household, closed: false)
    let theirs = Fixture.month(Fixture.october, in: points.household, closed: false)
    _ = SharedFinancePointsBalance(account: points.card, month: mine, amount: 0, edited: false)
    _ = SharedFinancePointsBalance(account: points.card, month: theirs, amount: 4_000, edited: true)
    _ = SharedFinancePointsBalance(account: points.hotel, month: mine, amount: 9_000, edited: true)
    _ = SharedFinancePointsBalance(account: points.hotel, month: theirs, amount: 0, edited: false)
    try points.context.save()

    // Read before anything is folded: entered beats not entered, either way round.
    #expect(mine.points(for: points.card) == 4_000)
    #expect(points.card.history.count == 1)
    #expect(MonthRollover.missingPoints(in: mine).isEmpty)
    // And an edit reaches every copy, or the larger old one would show.
    mine.setPoints(3_500, for: points.card)
    #expect(mine.points(for: points.card) == 3_500)
    #expect(theirs.points(for: points.card) == 3_500)

    #expect(FinanceFold.tidy(in: points.context, privateStore: nil, canEdit: { _ in true }))
    try points.context.save()
    #expect(points.household.sortedMonths.count == 1)
    let month = try #require(points.household.month(for: Fixture.october))
    #expect(month.pointsBalances?.count == 2)
    #expect(month.points(for: points.card) == 3_500)
    #expect(month.points(for: points.hotel) == 9_000)
}

@Test @MainActor func collidingPointsBalancesInOneMonthFold() throws {
    let points = PointsHousehold()
    let month = Fixture.month(Fixture.october, in: points.household, closed: false)
    _ = SharedFinancePointsBalance(account: points.card, month: month, amount: 1_000, edited: true)
    _ = SharedFinancePointsBalance(account: points.card, month: month, amount: 2_000, edited: true)
    try points.context.save()
    #expect(FinanceFold.hasCollidingChildren(month))
    #expect(FinanceFold.tidy(in: points.context, privateStore: nil, canEdit: { _ in true }))
    try points.context.save()
    #expect(month.pointsBalances?.count == 1)
    #expect(month.points(for: points.card) == 2_000)
}

@Test @MainActor func aCopiedPointsAccountFoldsWithItsHistory() throws {
    let points = PointsHousehold()
    let copy = SharedFinancePointsAccount(name: "Travel Card", kind: .creditCard, household: points.household, owner: points.card.owner)
    copy.status = "Gold"
    Fixture.month(Fixture.august, in: points.household).setPoints(1_000, for: points.card)
    Fixture.month(Fixture.september, in: points.household).setPoints(2_000, for: copy)
    try points.context.save()
    #expect(FinanceFold.hasDuplicateEntities(points.household))
    #expect(FinanceFold.tidy(in: points.context, privateStore: nil, canEdit: { _ in true }))
    try points.context.save()
    let card = try #require(points.household.sortedPointsAccounts.first { $0.name == "Travel Card" })
    #expect(points.household.sortedPointsAccounts.count == 2)
    #expect(card.history.map(\.amount) == [2_000, 1_000])
    #expect(card.status == "Gold")
}

@Test @MainActor func accountsWithDifferentMemberNumbersAreNotCopies() {
    let points = PointsHousehold()
    points.card.memberNumber = "1"
    let other = SharedFinancePointsAccount(name: "Travel Card", kind: .creditCard, household: points.household, owner: points.card.owner)
    other.memberNumber = "2"
    #expect(!FinanceFold.hasDuplicateEntities(points.household))
}

@Test @MainActor func mergingAHouseholdBringsItsPointsAlong() throws {
    let mine = PointsHousehold()
    Fixture.month(Fixture.september, in: mine.household).setPoints(1_000, for: mine.card)
    let context = mine.context
    let theirs = SharedFinanceHousehold(context: context)
    _ = SharedFinanceOwner(name: "Robin", household: theirs)
    let match = SharedFinancePointsAccount(name: "Travel Card", kind: .creditCard, household: theirs, owner: theirs.sortedOwners.first)
    let september = SharedFinanceMonth(period: Fixture.september, household: theirs)
    _ = SharedFinancePointsBalance(account: match, month: september, amount: 0, edited: false)
    try context.save()

    FinanceFold.merge(mine.household, into: theirs, tiebreak: .local)
    try context.save()
    #expect(theirs.sortedPointsAccounts.map(\.name) == ["Travel Card", "Harbor Hotels"])
    #expect(theirs.sortedMonths.count == 1)
    #expect(theirs.sortedMonths.first?.points(for: match) == 1_000, "Entered beats not entered")
    #expect(theirs.sortedMonths.first?.pointsBalances?.count == 1)
}

@Test @MainActor func deletingAPersonKeepsTheirPointsAndAnAccountTakesItsBalances() throws {
    let points = PointsHousehold()
    let month = Fixture.month(Fixture.september, in: points.household)
    month.setPoints(1_000, for: points.card)
    try points.context.save()
    points.context.delete(try #require(points.card.owner))
    try points.context.save()
    #expect(points.card.owner == nil)
    #expect(points.household.sortedPointsAccounts.count == 2)
    points.context.delete(points.card)
    #expect(points.card.isGone)
    try points.context.save()
    #expect((month.pointsBalances ?? []).isEmpty)
}

@Test @MainActor func aHouseholdWithOnlyPointsIsNotEmpty() {
    let household = Fixture.emptyHousehold()
    #expect(household.isEmpty)
    _ = SharedFinancePointsAccount(name: "Travel Card", kind: .creditCard, household: household)
    #expect(!household.isEmpty)
}

// MARK: - Notices, report, seed

@Test @MainActor func aPartnersPointsAreDescribedWithoutTheFigure() throws {
    let points = PointsHousehold()
    let month = Fixture.month(Fixture.september, in: points.household)
    month.setPoints(41_200, for: points.card)
    let balance = try #require(month.pointsBalance(for: points.card))
    let updated = try #require(FinanceTrackerModule.describeSharedChange(balance, SharedObjectChange(kind: .updated, updatedProperties: ["amount"])))
    #expect(updated.action.contains("updated the points for Travel Card in September 2026"))
    #expect(!updated.action.contains("41"))
    let added = try #require(FinanceTrackerModule.describeSharedChange(points.card, SharedObjectChange(kind: .inserted, updatedProperties: [])))
    #expect(added.action.contains("added the points account Travel Card"))
    let empty = SharedFinancePointsBalance(account: points.hotel, month: month, amount: 0, edited: false)
    #expect(FinanceTrackerModule.describeSharedChange(empty, SharedObjectChange(kind: .inserted, updatedProperties: [])) == nil)
}

@Test @MainActor func theMonthReminderAsksForPointsToo() {
    let reminders = FinanceMonthReminder.upcoming(asOf: Fixture.now)
    #expect(reminders.count == 6)
    #expect(reminders.allSatisfy { $0.body.contains("balances and points") })
}

@Test @MainActor func theReportListsPointsInATable() throws {
    let standard = Fixture.standard()
    let before = try #require(Fixture.report(.month(Fixture.september), standard.household))
    #expect(!before.sections.contains { $0.id == "points" })
    #expect(!FinanceReportHTML.render(before, brief: nil).contains("id=\"points\""))

    let owners = standard.household.sortedOwners
    let hotel = SharedFinancePointsAccount(name: "Harbor <Hotels>", kind: .hotel, household: standard.household, owner: owners[0])
    let miles = SharedFinancePointsAccount(name: "Skyline", kind: .airline, household: standard.household, owner: owners[1])
    standard.august.setPoints(1_000, for: hotel)
    standard.august.setPoints(8_000, for: miles)
    standard.september.setPoints(1_250, for: hotel)

    let report = try #require(Fixture.report(.month(Fixture.september), standard.household))
    #expect(report.points.rows.map(\.changeText) == ["+250", nil])
    #expect(report.points.rows.map(\.asOfText) == [nil, "August 2026"])
    #expect(report.points.totalText == "\(1_250.formatted()) pts · \(8_000.formatted()) mi")
    #expect(report.hero == before.hero)
    #expect(report.findings == before.findings)
    let html = FinanceReportHTML.render(report, brief: nil)
    #expect(html.contains("id=\"points\""))
    #expect(html.contains("Harbor &lt;Hotels&gt;"))

    let filtered = try #require(ReportDataFixture.report(.month(Fixture.september), standard.household, filter: .owner(owners[1])))
    #expect(filtered.points.rows.map(\.name) == ["Skyline"])
}

@Test @MainActor func theSeedHasPointsInEveryMonthAndOneDoneInTheOpenOne() throws {
    let household = Fixture.emptyHousehold()
    let context = try #require(household.managedObjectContext)
    FinanceDebugSeed.run(context: context, container: nil, asOf: Fixture.now)
    let seeded = try #require(try context.fetch(SharedFinanceHousehold.fetchRequest()).first { !$0.isEmpty })
    #expect(seeded.sortedPointsAccounts.count == 6)
    #expect(seeded.sortedPointsAccounts.allSatisfy { $0.history.count >= FinanceDebugSeed.monthCount - 1 })
    let latest = try #require(seeded.latestMonth)
    #expect(MonthRollover.pointsProgress(of: latest) == MonthProgress(updated: 1, total: 6))
    #expect(MonthRollover.unchangeablePoints(in: latest).count == 5)
    #expect(FinancePointsGrouping.expiringSoon(seeded.sortedPointsAccounts, asOf: Fixture.now).map(\.name) == ["Harbor Hotels"])
}
