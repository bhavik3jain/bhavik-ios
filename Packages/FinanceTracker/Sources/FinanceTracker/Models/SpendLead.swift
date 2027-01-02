import Foundation

/// What a month's spending says first, on the phone: what's left, and whether
/// that's ahead of an even pace. Only good news is ever `good`: a line over
/// the even pace was green, on the second day of a month already half spent.
struct SpendLead: Equatable {
    enum Meaning: Equatable { case good, plain, bad }

    /// "Left to spend", "Over budget", or "Spent" when nothing has a budget.
    let title: String
    let figure: String
    /// "$1,284 spent", or "$1,284 of $2,000 spent" for a month gone by.
    let spent: String
    /// "$342 under an even pace". Empty once the month is over, or over budget:
    /// the figure says it all then.
    let pace: String
    let meaning: Meaning
    let hasBudget: Bool

    init(_ status: BudgetStatus) {
        hasBudget = status.totalLimit > 0
        guard hasBudget else {
            title = "Spent"
            figure = FinanceFormat.money(status.unbudgeted + status.totalSpent)
            spent = ""
            pace = ""
            meaning = .plain
            return
        }
        let isOver = status.left < 0
        let limit = FinanceFormat.money(status.totalLimit)
        let isPast = status.pace >= 1
        title = isOver ? "Over budget" : isPast ? "Left of the budget" : "Left to spend"
        figure = FinanceFormat.money(abs(status.left))
        spent = "\(FinanceFormat.money(status.totalSpent)) of \(limit) spent"
        let under = status.totalLimit * status.pace - status.totalSpent
        if isOver {
            pace = ""
            meaning = .bad
        } else if isPast {
            pace = ""
            meaning = .good
        } else if under.rounded() == 0 {
            pace = "On an even pace"
            meaning = .good
        } else {
            pace = "\(FinanceFormat.money(abs(under))) \(under > 0 ? "under" : "ahead of") an even pace"
            meaning = under > 0 ? .good : .plain
        }
    }
}

extension BudgetStatus {
    /// The budgets to show where there's room for a few: those gone over
    /// first, then the nearest to it.
    func closest(_ count: Int) -> [BudgetLine] {
        Array(lines.sorted {
            $0.fractionSpent != $1.fractionSpent
                ? $0.fractionSpent > $1.fractionSpent
                : $0.category.localizedStandardCompare($1.category) == .orderedAscending
        }.prefix(count))
    }
}
