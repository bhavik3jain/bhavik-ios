import Core
import CoreData
import Foundation
import ObjectiveC
import Testing
@testable import FinanceTracker

private nonisolated(unsafe) var associatedContainerKey: UInt8 = 0
private let september = YearMonth(year: 2026, month: 9)
/// Half of the month gone.
private let now = FinanceCalendar.date(2026, 9, 16)

@MainActor
private func tile(budgets: [(category: String, limit: Double)], spending: [(day: Int, cost: Double, category: String)]) -> HomeTile {
    let container = CloudSharedStore.makeContainer(
        name: "FinanceTileTests-\(UUID().uuidString)",
        model: FinanceModel.make(),
        containerID: "iCloud.com.bhavikjain.trackers.tests",
        inMemory: true
    )
    let household = FinanceHouseholdResolver.forWriting(in: container.viewContext, container: container)
    let transactions = spending.map { spent in
        let transaction = SharedFinanceTransaction(date: FinanceCalendar.date(2026, 9, spent.day), cost: spent.cost, merchant: "Shop", household: household, card: nil)
        transaction.category = spent.category
        return transaction
    }
    return withExtendedLifetime(container) {
        FinanceTile.make(
            period: september,
            status: BudgetStatus(period: september, budgets: budgets, transactions: transactions, asOf: now),
            transactions: transactions
        )
    }
}

@MainActor
@Test func theTileShowsWhatIsLeftAgainstAnEvenPace() {
    let tile = tile(budgets: [("Food", 400), ("Travel", -1)], spending: [(4, 100, "Food"), (4, 20, "Food"), (10, 80, "Food"), (11, 500, "Travel")])
    #expect(tile.small.eyebrow == "Left to spend")
    #expect(tile.small.title == FinanceFormat.money(200))
    #expect(tile.fact == "\(FinanceFormat.money(200)) left")
    guard case .pace(let pace) = tile.small.detail else { Issue.record("No pace"); return }
    #expect(pace.points.map(\.y) == [0, 0.3, 0.5, 0.5], "A day at a time, then flat to today; a category with no budget isn't in it")
    #expect(pace.points.map(\.x) == pace.points.map(\.x).sorted())
    #expect(!pace.isOver)
}

@MainActor
@Test func overBudgetSaysByHowMuch() {
    let tile = tile(budgets: [("Food", 100)], spending: [(4, 150, "Food")])
    #expect(tile.top.eyebrow == "Over budget")
    #expect(tile.top.title == FinanceFormat.money(50))
    #expect(tile.wide.figure == .init(FinanceFormat.money(50), "over"))
}

@MainActor
@Test func noSpendingYetAndNoBudgetYet() {
    #expect(tile(budgets: [("Food", 400)], spending: []).state == .quiet)
    let none = tile(budgets: [("Food", -1)], spending: [])
    #expect(none.state == .unused)
    #expect(none.top.detail == .button("Set a budget", .add(FinanceTrackerModule.addsBudget)))
    let spent = tile(budgets: [], spending: [(4, 60, "Food")])
    #expect(spent.state == .active)
    #expect(spent.top.title == FinanceFormat.money(60))
}

@MainActor
@Test func spendingFasterThanEvenlySaysSo() {
    let ahead = tile(budgets: [("Food", 400)], spending: [(4, 350, "Food")])
    #expect(ahead.small.eyebrow == "Left to spend")
    #expect(ahead.small.subtitle == "Ahead of an even pace")
    #expect(ahead.top.subtitle == "Ahead of an even pace")
    #expect(tile(budgets: [("Food", 400)], spending: [(4, 20, "Food")]).small.subtitle.isEmpty)
}

@Test func totalSpentIsBesideTheMonthBefore() {
    let october = september.next
    let tile = FinanceTile.spent([.init(period: september, amount: 900), .init(period: october, amount: 250)])
    #expect(tile.small.title == FinanceFormat.money(250))
    #expect(tile.small.detail == .bars([900, 250]))
    #expect(tile.small.subtitle.hasPrefix(FinanceFormat.money(900)))
    #expect(tile.wide.figure == .init(FinanceFormat.money(250)))
    #expect(FinanceTile.spent([.init(period: september, amount: 250)]).top.detail == .none, "One bar compares with nothing")
    #expect(FinanceTile.spent([.init(period: september, amount: 0)]).state == .quiet)
}

@Test func categoriesSayWhatIsLeftOfEachBudget() {
    func status(_ budgets: [(category: String, limit: Double)]) -> BudgetStatus {
        BudgetStatus(period: september, budgets: budgets, transactions: [], asOf: now)
    }
    let tile = FinanceTile.categories(period: september, status: status([("Food", 400), ("Travel", 900), ("Gifts", -1), ("Home", 50), ("Fun", 20)]))
    guard case .leaders(let leaders, _) = tile.top.detail else { Issue.record("No categories"); return }
    #expect(leaders.map(\.name) == ["Travel", "Food", "Home"])
    #expect(leaders.first?.value == "\(FinanceFormat.money(900)) left")
    guard case .leaders(let used, _) = tile.small.detail else { Issue.record("No categories"); return }
    #expect(used.first?.value == 0.0.formatted(.percent.precision(.fractionLength(0))))
    #expect(FinanceTile.categories(period: september, status: status([])).state == .unused)
}

@Test func theChecklistCountsBalancesAndPoints() {
    let checklist = MonthChecklist(balances: .init(updated: 3, total: 12), points: .init(updated: 1, total: 6))
    let tile = FinanceTile.checklist(period: september, checklist, isClosed: false)
    #expect(tile.top.title == "14 left to update")
    #expect(tile.top.detail == .rows([.init("Balances and prices", "3 of 12"), .init("Points", "1 of 6")]))
    let done = MonthChecklist(balances: .init(updated: 12, total: 12), points: .init(updated: 0, total: 0))
    #expect(FinanceTile.checklist(period: september, done, isClosed: false).small.title == "Ready to close")
    #expect(FinanceTile.checklist(period: september, checklist, isClosed: true).state == .quiet)
}

@MainActor
@Test func spendingAndPointsComeFromTheHousehold() {
    let container = CloudSharedStore.makeContainer(
        name: "FinanceTileTests-\(UUID().uuidString)",
        model: FinanceModel.make(),
        containerID: "iCloud.com.bhavikjain.trackers.tests",
        inMemory: true
    )
    withExtendedLifetime(container) {
        let household = FinanceHouseholdResolver.forWriting(in: container.viewContext, container: container)
        #expect(FinanceTile.points([], asOf: now).state == .unused)
        let hotel = SharedFinancePointsAccount(context: container.viewContext)
        hotel.household = household
        hotel.name = "Harbor Hotels"
        hotel.kind = .hotel
        let first = MonthRollover.startFirstMonth(in: household, asOf: now)
        let latest = MonthRollover.startMonth(after: first)!
        first.setPoints(4_000, for: hotel)
        for (day, cost) in [(4, 100.0), (9, 50)] {
            _ = SharedFinanceTransaction(date: FinanceCalendar.date(2026, 9, day), cost: cost, merchant: "Shop", household: household, card: nil)
        }
        #expect(FinanceTile.recentSpending(through: latest).map(\.amount) == [150, 0])
        let quiet = FinanceTile.points([hotel], asOf: now)
        #expect(quiet.small.title == FinancePointsUnit.points.text(4_000))
        #expect(quiet.top.detail == .rows([.init("Harbor Hotels", FinancePointsUnit.points.text(4_000))]))
        hotel.expiresAt = FinanceCalendar.date(2026, 10, 1)
        #expect(quiet.wide.subtitle != FinanceTile.points([hotel], asOf: now).wide.subtitle)
        hotel.isArchived = true
        #expect(FinanceTile.points([hotel], asOf: now).state == .unused)
    }
}
