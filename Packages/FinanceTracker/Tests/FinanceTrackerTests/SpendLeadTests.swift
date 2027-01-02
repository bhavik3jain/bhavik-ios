import Core
import CoreData
import Foundation
import Testing
@testable import FinanceTracker

@MainActor private let spendLeadContainer = CloudSharedStore.makeContainer(
    name: "SpendLeadTests",
    model: FinanceModel.make(),
    containerID: "iCloud.com.bhavikjain.trackers.tests",
    inMemory: true
)

@MainActor
private func lead(limit: Double, spent: Double, day: Int = 16, month: Int = 9) -> SpendLead {
    SpendLead(status([("Food", limit, spent)], day: day, month: month))
}

@MainActor
private func status(_ lines: [(String, Double, Double)], day: Int = 16, month: Int = 9) -> BudgetStatus {
    let household = FinanceHouseholdResolver.forWriting(in: spendLeadContainer.viewContext, container: spendLeadContainer)
    return BudgetStatus(
        period: YearMonth(year: 2026, month: 9),
        budgets: lines.map { (category: $0.0, limit: $0.1) },
        transactions: lines.map { line in
            let transaction = SharedFinanceTransaction(date: FinanceCalendar.date(2026, 9, 2), cost: line.2, merchant: "Shop", household: household, card: nil)
            transaction.category = line.0
            return transaction
        },
        asOf: FinanceCalendar.date(2026, month, day)
    )
}

@MainActor
@Test func onlyAtOrUnderAnEvenPaceIsGood() {
    let under = lead(limit: 1000, spent: 200)
    #expect(under.title == "Left to spend")
    #expect(under.figure == FinanceFormat.money(800))
    #expect(under.pace.hasSuffix("under an even pace"))
    #expect(under.meaning == .good)
    let ahead = lead(limit: 1000, spent: 800)
    #expect(ahead.pace.hasSuffix("ahead of an even pace"))
    #expect(ahead.meaning == .plain)
    #expect(ahead.title == "Left to spend")
}

@MainActor
@Test func overBudgetIsBadAndAMonthGoneByHasNoPace() {
    let over = lead(limit: 1000, spent: 1200)
    #expect(over.title == "Over budget")
    #expect(over.figure == FinanceFormat.money(200))
    #expect(over.pace.isEmpty)
    #expect(over.meaning == .bad)
    let past = lead(limit: 1000, spent: 800, day: 5, month: 11)
    #expect(past.title == "Left of the budget")
    #expect(past.pace.isEmpty)
    #expect(past.meaning == .good)
}

@MainActor
@Test func withNoBudgetItSaysWhatWasSpent() {
    let none = lead(limit: -1, spent: 60)
    #expect(none.title == "Spent")
    #expect(none.figure == FinanceFormat.money(60))
    #expect(!none.hasBudget)
}

@MainActor
@Test func theBudgetsNearestTheirLimitComeFirst() {
    let status = status([("Food", 100, 20), ("Fun", 100, 130), ("Home", 100, 60), ("Travel", -1, 900)])
    #expect(status.closest(2).map(\.category) == ["Fun", "Home"])
}
