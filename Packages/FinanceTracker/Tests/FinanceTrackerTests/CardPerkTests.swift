import Core
import CoreData
import Foundation
import Testing
import UserNotifications
@testable import FinanceTracker

// Every card and perk here is invented.

private typealias Fixture = ReportDataFixture

private func day(_ text: String) -> Date { FinanceCalendar.date(fromDayString: text)! }
private func text(_ date: Date?) -> String? { date.map(FinanceCalendar.dayString) }

private func perk(
    _ frequency: PerkFrequency, value: Double = 10, reset: PerkReset = .calendar, renewal: String = "", lastDay: String? = nil, uses: [(String, Double)] = []
) -> CardPerk {
    CardPerk(
        id: "p", name: "Dining credit", card: "Travel", value: value, frequency: frequency, reset: reset,
        renewal: CardRenewal(renewal), lastDay: lastDay.map(day), uses: uses.map { .init(day: day($0.0), amount: $0.1) }
    )
}

// MARK: - Resets

@Test(arguments: [
    (PerkFrequency.monthly, "2027-02-28", "2027-03-01"),
    (.quarterly, "2027-03-31", "2027-04-01"),
    (.twiceAYear, "2027-06-30", "2027-07-01"),
    (.yearly, "2027-12-31", "2028-01-01"),
])
func aPerkResetsByTheCalendar(frequency: PerkFrequency, last: String, back: String) {
    let status = perk(frequency).status(asOf: day("2027-02-14"))
    #expect(text(status.lastDay) == last)
    #expect(text(status.returns) == back)
    #expect(status.isOpen)
}

@Test func aPerkCanResetByTheCardsOwnYear() {
    let yearly = perk(.yearly, reset: .cardYear, renewal: "03-15")
    #expect(text(yearly.status(asOf: day("2027-03-14")).lastDay) == "2027-03-14")
    #expect(text(yearly.status(asOf: day("2027-03-15")).lastDay) == "2028-03-14")
    let half = perk(.twiceAYear, reset: .cardYear, renewal: "03-15")
    #expect(text(half.status(asOf: day("2027-10-01")).lastDay) == "2028-03-14")
    // No renewal day to go by: the calendar.
    #expect(text(perk(.yearly, reset: .cardYear).status(asOf: day("2027-03-14")).lastDay) == "2027-12-31")
}

@Test func aRenewalAtAMonthsEndStaysThere() {
    let monthly = perk(.monthly, reset: .cardYear, renewal: "01-31")
    #expect(text(monthly.status(asOf: day("2027-02-10")).lastDay) == "2027-02-27")
    #expect(text(monthly.status(asOf: day("2027-03-10")).lastDay) == "2027-03-30", "Not stuck on the 28th after February")
    let leap = perk(.yearly, reset: .cardYear, renewal: "02-29")
    #expect(text(leap.status(asOf: day("2027-06-01")).lastDay) == "2028-02-28")
    #expect(text(leap.status(asOf: day("2028-02-28")).lastDay) == "2028-02-28")
    #expect(CardRenewal("02-29")?.next(asOf: day("2027-03-01")) == day("2028-02-29"))
    #expect(CardRenewal("13-01") == nil)
}

@Test func aPerkIsDoneWhenAllOfItIsUsedThisTurn() {
    let half = perk(.monthly, uses: [("2027-01-31", 10), ("2027-02-03", 4)])
    let status = half.status(asOf: day("2027-02-14"))
    #expect(status.used == 4 && status.isOpen, "January's doesn't count")
    #expect(half.status(asOf: day("2027-01-31")).isDone)
    #expect(perk(.monthly, uses: [("2027-02-03", 4), ("2027-02-09", 6)]).status(asOf: day("2027-02-14")).isDone)
    #expect(half.used(in: 2027) == 14)
    // Nothing to price: used is used.
    #expect(perk(.yearly, value: 0, uses: [("2027-02-03", 0)]).status(asOf: day("2027-02-14")).isDone)
}

@Test func everyFourYearsCountsFromTheDayItWasUsed() {
    let security = perk(.everyFourYears, uses: [("2027-02-03", 10)])
    let status = security.status(asOf: day("2028-01-01"))
    #expect(status.isDone)
    #expect(text(status.returns) == "2031-02-03")
    #expect(security.status(asOf: day("2031-02-02")).isDone)
    #expect(security.status(asOf: day("2031-02-03")).isOpen)
    #expect(status.lastDay == nil)
}

@Test func aPerkWithALastDayStopsThere() {
    let ending = perk(.monthly, lastDay: "2027-02-20", uses: [("2027-02-03", 10)])
    let status = ending.status(asOf: day("2027-02-14"))
    #expect(text(status.lastDay) == "2027-02-20")
    #expect(status.returns == nil)
    #expect(ending.status(asOf: day("2027-02-21")).hasEnded)
    #expect(perk(.once, uses: [("2020-02-03", 10)]).status(asOf: day("2027-02-14")).isDone)
}

// MARK: - Using a card

@Test func aCardIsUsedOnceInEachHalfOfTheYear() throws {
    let card = CardUse(id: "c", card: "Cash Back", goal: 2, days: ["2026-12-30", "2027-02-03", "2027-02-04"].map(day))
    let winter = try #require(card.status(asOf: day("2027-03-01")))
    #expect(winter.count == 1 && winter.isDone, "Two in one half are still one")
    let autumn = try #require(card.status(asOf: day("2027-09-01")))
    #expect(!autumn.isDone)
    #expect(text(autumn.lastDay) == "2027-12-31")
    #expect(CardUse(id: "c", card: "", goal: 0, days: []).status(asOf: day("2027-03-01")) == nil)
    #expect(CardUseGoal.choices.allSatisfy { $0 == 0 || 12 % $0 == 0 })
}

// MARK: - What's due

@Test func aPerkCountsFromTheDayItStartsUntilItIsUsed() {
    let book = CardPerkBook(perks: [perk(.monthly, uses: [("2027-01-05", 10)])])
    #expect(CardPerkBook(perks: [perk(.monthly)]).due(asOf: day("2027-01-01")).count == 1)
    #expect(book.due(asOf: day("2027-01-31")).isEmpty, "Used")
    #expect(book.due(asOf: day("2027-02-01")).count == 1, "Back on the 1st")
    let ending = CardPerkBook(perks: [perk(.once, lastDay: "2027-02-20")])
    #expect(ending.due(asOf: day("2027-01-01")).count == 1)
    #expect(ending.due(asOf: day("2027-02-21")).isEmpty, "Gone")
}

@Test func aCardToUseCountsOnlyNearTheEndOfItsHalf() {
    let book = CardPerkBook(perks: [perk(.monthly)], cards: [CardUse(id: "c", card: "Cash Back", goal: 2, days: [])])
    #expect(book.due(asOf: day("2027-01-25")).map(\.title) == ["Dining credit"])
    #expect(book.due(asOf: day("2027-05-31")).map(\.title) == ["Dining credit"])
    #expect(book.due(asOf: day("2027-06-01")).map(\.title) == ["Dining credit", "Use Cash Back"])
    #expect(book.due(asOf: day("2027-06-30")).map(\.title) == ["Dining credit", "Use Cash Back"])
    #expect(perk(.once).status(asOf: .now).lastDay == nil)
    #expect(CardPerkBook(perks: [perk(.once)]).due().isEmpty, "Nothing to hurry for")
}

@Test func remindersComeFirstThenJustBeforeAndShareADay() throws {
    var second = perk(.monthly)
    second.id = "q"
    second.name = "Ride credit"
    let alerts = CardPerkPlanner.alerts(CardPerkBook(perks: [perk(.monthly), second]), asOf: day("2027-01-02"))
    #expect(alerts.count == CardPerkPlanner.maximumPending)
    #expect(alerts.prefix(3).map(\.identifier) == ["2027-01-25", "2027-01-29", "2027-02-22"].map { CardPerkPlanner.identifierPrefix + $0 })
    let first = try #require(alerts.first)
    #expect(first.title == "2 card perks to use soon")
    #expect(first.body.contains("Dining credit") && first.body.contains("Ride credit"))
    #expect(first.badge == 2)
    #expect(!alerts.contains { $0.body.contains("$") || $0.title.contains("$") }, "Never an amount on a Lock Screen")
    let request = CardPerkReminders.request(for: first, showsBadge: true)
    #expect(request.content.badge == 2)
    #expect(CardPerkReminders.request(for: first, showsBadge: false).content.badge == nil)
}

@Test func aUsedPerkIsNotRemindedAboutUntilItsNextTurn() {
    let used = CardPerkBook(perks: [perk(.monthly, uses: [("2027-01-02", 10)])])
    let alerts = CardPerkPlanner.alerts(used, asOf: day("2027-01-03"))
    #expect(alerts.prefix(2).map(\.identifier) == ["badge.2027-02-01", "2027-02-22"].map { CardPerkPlanner.identifierPrefix + $0 })
    #expect(!CardPerkPlanner.alerts(used, badges: false, asOf: day("2027-01-03")).contains { $0.isBadgeOnly })
    // Ten o'clock has gone: nothing for today.
    let late = day("2027-01-25").addingTimeInterval(11 * 3_600)
    #expect(CardPerkPlanner.alerts(CardPerkBook(perks: [perk(.monthly)]), asOf: late).first?.identifier.hasSuffix("2027-01-29") == true)
}

@Test func thePerksBackOnTheFirstGoOnTheIconWithoutASound() throws {
    let used = CardPerkBook(perks: [perk(.monthly, uses: [("2027-01-02", 10)])])
    // Even with the reminders off: the number is a setting of its own.
    let alerts = CardPerkPlanner.alerts(used, reminds: false, asOf: day("2027-01-03"))
    #expect(alerts.count == 1, "Once it's back the number stays, so one is enough")
    let first = try #require(alerts.first)
    #expect(first.isBadgeOnly && first.date == day("2027-02-01") && first.badge == 1)
    let content = CardPerkReminders.request(for: first, showsBadge: true).content
    #expect(content.badge == 1 && content.sound == nil && content.title.isEmpty && content.body.isEmpty)
}

@Test func theWidgetSaysWhatIsDueThatDay() {
    let book = CardPerkBook(perks: [perk(.monthly)])
    #expect(book.widgetDetail(asOf: day("2027-01-20")).count == 1)
    let due = book.widgetDetail(asOf: day("2027-01-31"))
    #expect(due.headline == "1 to use")
    #expect(due.lines == [WidgetLine("Dining credit", value: "Today")])
    #expect(CardPerkBook().widgetDetail(asOf: day("2027-01-20")).headline == "No perks yet")
}

// MARK: - The store

@MainActor
private func card(_ name: String, in household: SharedFinanceHousehold, owner: SharedFinanceOwner? = nil) -> SharedFinanceAccount {
    SharedFinanceAccount(institution: "Bank", name: name, category: .card, household: household, owner: owner)
}

@Test @MainActor func usingAPerkCanBeTakenBack() throws {
    let household = Fixture.household()
    let card = card("Travel", in: household)
    #expect(card.usesPerYear == 2)
    let saved = SharedFinanceCardPerk(name: "Dining credit", card: card)
    saved.value = 10
    saved.frequency = .monthly
    let now = day("2027-01-20")
    saved.use(4, asOf: now)
    #expect(saved.plain.status(asOf: now).isOpen)
    saved.use(asOf: now)
    #expect(saved.plain.status(asOf: now).used == 10)
    saved.undoUse(asOf: now)
    #expect(saved.plain.status(asOf: now).used == 4, "The part used earlier stays")
}

@Test @MainActor func aCardsTransactionsCountAsUses() {
    let household = Fixture.household()
    let card = card("Travel", in: household)
    _ = SharedFinanceTransaction(date: day("2027-02-03"), cost: -5, merchant: "Refund", household: household, card: card)
    #expect(card.cardUse(asOf: day("2027-03-01"))?.status(asOf: day("2027-03-01"))?.count == 0)
    _ = SharedFinanceTransaction(date: day("2027-02-03"), cost: 5, merchant: "Bakery", household: household, card: card)
    #expect(card.cardUse(asOf: day("2027-03-01"))?.status(asOf: day("2027-03-01"))?.isDone == true)
    card.isArchived = true
    #expect(card.cardUse() == nil)
}

@Test @MainActor func aDeviceCanAskForOnePersonsCardsAndTheJointOnes() {
    let household = Fixture.household()
    let owners = household.sortedOwners
    for (name, owner) in [("A", owners[0]), ("B", owners[1]), ("C", nil)] {
        _ = SharedFinanceCardPerk(name: name, card: card(name, in: household, owner: owner))
    }
    #expect(CardPerkBook(household: household).perks.count == 3)
    #expect(Set(CardPerkBook(household: household, owner: owners[0].name).perks.map(\.name)) == ["A", "C"])
    #expect(CardPerkBook(household: household, owner: "Nobody").perks.count == 3, "Someone renamed isn't nobody's cards")
}

@Test @MainActor func foldingACardTwiceKeepsItsPerksAndUses() throws {
    let household = Fixture.household()
    let first = card("Travel", in: household)
    let second = card("Travel", in: household)
    first.createdAt = day("2027-01-01")
    second.createdAt = day("2027-01-02")
    second.renewsOn = "03-15"
    let kept = SharedFinanceCardPerk(name: "Dining credit", card: first)
    let copy = SharedFinanceCardPerk(name: "Dining credit", card: second)
    _ = SharedFinanceCardPerk(name: "Ride credit", card: second)
    _ = SharedFinancePerkUse(perk: copy, day: "2027-01-03", amount: 4)
    FinanceFold.foldDuplicateEntities(in: household)
    household.managedObjectContext?.processPendingChanges()
    #expect(household.accounts?.filter { !$0.isDeleted }.count == 1)
    #expect(first.sortedPerks.map(\.name) == ["Dining credit", "Ride credit"])
    #expect(kept.sortedUses.map(\.amount) == [4])
    #expect(first.renewsOn == "03-15")
}

@Test @MainActor func aPartnerHearsWhichPerkAndNeverHowMuch() throws {
    let saved = SharedFinanceCardPerk(name: "Dining credit", card: card("Travel", in: Fixture.household()))
    let use = SharedFinancePerkUse(perk: saved, day: "2027-01-03", amount: 42)
    let change = try #require(FinanceTrackerModule.describeSharedChange(use, SharedObjectChange(kind: .inserted, updatedProperties: [])))
    #expect(change.action == "used Dining credit")
}

@Test func thePerksTileTicksPerksButNotCards() {
    let book = CardPerkBook(perks: [perk(.monthly)], cards: [CardUse(id: "c", card: "Cash Back", goal: 2, days: [])])
    let tile = FinanceTile.perks(book, asOf: day("2027-06-30"))
    #expect(tile.top.title == "2 to use")
    guard case .checks(let checks, _) = tile.top.detail else { Issue.record("No ticks"); return }
    #expect(checks.map(\.title) == ["Dining credit"])
    #expect(FinanceTile.perks(CardPerkBook(), asOf: day("2027-06-30")).state == .unused)
}
