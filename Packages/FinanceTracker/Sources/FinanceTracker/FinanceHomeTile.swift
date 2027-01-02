import Core
import CoreData
import SwiftUI

public extension FinanceTrackerModule {
    /// What `HomeTile.Action.add` says for a new category budget, rather than
    /// a transaction.
    static let addsBudget = "budget"

    /// Finance on the home screen, showing what was picked for it. Never a
    /// balance in money or net worth, as in the widget.
    @MainActor
    static func homeTile(_ style: FinanceTileStyle = .left, months: [SharedFinanceMonth], container: NSPersistentCloudKitContainer?, asOf now: Date) -> HomeTile {
        guard let latest = FinanceHome.latestMonth(months, container: container), let period = latest.period else {
            return .prompt(.unused, name: "Finance", title: "No months yet", message: "Spending, balances and points, a month at a time", button: "Set up Finance", shortButton: "Set up", action: .open, fact: "No months yet")
        }
        switch style {
        case .left:
            return FinanceTile.make(period: period, status: BudgetStatus(month: latest, asOf: now), transactions: latest.transactionsInMonth)
        case .spent:
            return FinanceTile.spent(FinanceTile.recentSpending(through: latest))
        case .categories:
            return FinanceTile.categories(period: period, status: BudgetStatus(month: latest, asOf: now))
        case .checklist:
            return FinanceTile.checklist(period: period, MonthRollover.checklist(of: latest, live: MetalPriceFeed.shared.live), isClosed: latest.isClosed)
        case .points:
            return FinanceTile.points(latest.household?.sortedPointsAccounts ?? [], asOf: now)
        case .perks:
            return FinanceTile.perks(CardPerkBook(household: latest.household, owner: CardPerkReminders.owner, asOf: now), asOf: now)
        }
    }

    /// Ticks off a card perk from its tile. Nothing for one that's gone, or in
    /// a household this person can only look at.
    @MainActor
    static func usePerk(_ id: String, context: NSManagedObjectContext, container: NSPersistentCloudKitContainer, asOf now: Date = .now) {
        let perks = (try? context.fetch(SharedFinanceCardPerk.fetchRequest())) ?? []
        guard let perk = perks.first(where: { $0.plain.id == id }), canEdit(perk, in: container), perk.plain.status(asOf: now).isOpen else { return }
        perk.use(asOf: now)
        try? context.saveIfNeeded()
    }

    /// A budget for the latest month on its own, over whatever's on screen.
    @MainActor
    @ViewBuilder
    static func addBudgetView(months: [SharedFinanceMonth], context: NSManagedObjectContext, container: NSPersistentCloudKitContainer) -> some View {
        if let latest = FinanceHome.latestMonth(months, container: container) {
            CategoryBudgetEditorView(target: .init(month: latest, category: nil))
                .environment(\.managedObjectContext, context)
                .environment(\.financePersistentContainer, container)
        }
    }

    /// Whether there's a month to put a budget in, and it's theirs to change.
    @MainActor
    static func canAddBudget(months: [SharedFinanceMonth], container: NSPersistentCloudKitContainer) -> Bool {
        guard let latest = FinanceHome.latestMonth(months, container: container), !latest.isClosed else { return false }
        return canEdit(latest, in: container)
    }
}

/// What Finance's tile on the home screen can show, picked in Edit Home.
/// Net worth isn't one, on purpose: home is on screen for anyone looking over
/// a shoulder. The raw values are saved and synced.
public enum FinanceTileStyle: String, CaseIterable, Identifiable, Sendable {
    case left
    case spent
    case categories
    case checklist
    case points
    case perks

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .left: "Left to Spend"
        case .spent: "Total Spent"
        case .categories: "Top Categories"
        case .checklist: "Month Checklist"
        case .points: "Points"
        case .perks: "Card Perks"
        }
    }
}

enum FinanceTile {
    static func make(period: YearMonth, status: BudgetStatus, transactions: [SharedFinanceTransaction], calendar: Calendar = .current) -> HomeTile {
        let month = period.start.formatted(.dateTime.month(.wide))
        let spent = status.totalSpent + status.unbudgeted
        guard status.totalLimit > 0 else {
            let budget = HomeTile.Detail.button("Set a budget", .add(FinanceTrackerModule.addsBudget))
            guard spent != 0 else {
                return .prompt(.unused, name: "Finance", title: "No budget yet", message: "See what’s left as the month goes", button: "Set a budget", action: .add(FinanceTrackerModule.addsBudget), fact: "No budget yet")
            }
            let money = FinanceFormat.money(spent)
            return HomeTile(
                top: .init(eyebrow: "Spent in \(month)", title: money, isAmount: true, detail: budget),
                small: .init(eyebrow: "Spent in \(month)", title: money, isAmount: true, detail: budget),
                wide: .init(title: "\(money) spent", subtitle: month, detail: budget),
                fact: "\(money) spent"
            )
        }
        let limit = FinanceFormat.money(status.totalLimit)
        guard spent != 0 else {
            let add = HomeTile.Detail.button("Add spending", .add())
            return HomeTile(
                .quiet,
                top: .init(eyebrow: "To spend in \(month)", title: limit, isAmount: true, detail: add),
                small: .init(eyebrow: "To spend", title: limit, subtitle: month, isAmount: true, detail: add),
                wide: .init(title: "\(limit) to spend", subtitle: month, detail: add),
                fact: "\(limit) to spend"
            )
        }
        let isOver = status.left < 0
        let left = FinanceFormat.money(abs(status.left))
        let heading = isOver ? "Over budget" : "Left to spend"
        let line = pace(period: period, status: status, transactions: transactions, calendar: calendar)
        let pace = HomeTile.Detail.pace(line)
        let warning = line.meaning == .ahead ? "Ahead of an even pace" : ""
        let fact = isOver ? "\(left) over" : "\(left) left"
        return HomeTile(
            top: .init(eyebrow: heading, aside: month, title: left, subtitle: warning, isAmount: true, detail: pace),
            small: .init(eyebrow: heading, title: left, subtitle: warning, isAmount: true, detail: pace),
            wide: .init(title: month, subtitle: "\(FinanceFormat.money(status.totalSpent)) spent of \(limit)", figure: .init(left, isOver ? "over" : "left"), detail: pace),
            fact: fact
        )
    }

    /// The month's budgeted spending as it added up, one point a day. Only
    /// what has a budget, as in the amount left.
    static func pace(period: YearMonth, status: BudgetStatus, transactions: [SharedFinanceTransaction], calendar: Calendar = .current) -> HomeTile.Pace {
        let budgeted = Set(status.lines.map { SpendingSummary.key($0.category) })
        let length = max(period.next.start.timeIntervalSince(period.start), 1)
        // A charge can count toward a month it isn't dated in: a card's
        // statement runs past the month's end. It goes at the near edge, and
        // never past today.
        let spending = transactions
            .filter { $0.counts(in: period) && budgeted.contains(SpendingSummary.key($0.category)) }
            .map { (x: min(max(calendar.startOfDay(for: $0.date).timeIntervalSince(period.start) / length, 0), status.pace), cost: $0.actualCost) }
            .sorted { $0.x < $1.x }
        var (points, total) = ([HomeTile.Pace.Point(x: 0, y: 0)], 0.0)
        for charge in spending {
            total += charge.cost
            let point = HomeTile.Pace.Point(x: charge.x, y: total / status.totalLimit)
            if points.last?.x == charge.x { points[points.count - 1] = point } else { points.append(point) }
        }
        // Flat from the last charge to today.
        if let last = points.last, last.x < status.pace { points.append(.init(x: status.pace, y: last.y)) }
        return HomeTile.Pace(points: points, isOver: status.left < 0)
    }

    // MARK: Total spent

    struct MonthSpending: Equatable {
        let period: YearMonth
        let amount: Double
    }

    /// The latest month and up to five before it, oldest first. One pass over
    /// the household's transactions: each month would go through them all.
    static func recentSpending(through latest: SharedFinanceMonth) -> [MonthSpending] {
        let periods = (latest.household?.months ?? [])
            .filter { !$0.isDeleted && $0.yearMonth <= latest.yearMonth }
            .compactMap(\.period)
        let recent = Set(periods).sorted().suffix(6)
        var totals: [YearMonth: Double] = [:]
        for transaction in latest.household?.transactions ?? [] {
            guard let period = recent.first(where: { transaction.counts(in: $0) }) else { continue }
            totals[period, default: 0] += transaction.actualCost
        }
        return recent.map { MonthSpending(period: $0, amount: totals[$0] ?? 0) }
    }

    /// Everything spent, in a category with a budget or not, beside the months
    /// before it.
    static func spent(_ months: [MonthSpending]) -> HomeTile {
        guard let latest = months.last else {
            return .prompt(.unused, name: "Finance", title: "No months yet", button: "Set up Finance", shortButton: "Set up", action: .open, fact: "No months yet")
        }
        let month = name(latest.period)
        let money = FinanceFormat.money(latest.amount)
        guard latest.amount != 0 else {
            let add = HomeTile.Detail.button("Add spending", .add())
            return HomeTile(
                .quiet,
                top: .init(eyebrow: "Spent in \(month)", title: money, isAmount: true, detail: add),
                small: .init(eyebrow: "Spent", title: money, subtitle: month, isAmount: true, detail: add),
                wide: .init(title: "Nothing spent yet", subtitle: month, detail: add),
                fact: "Nothing spent yet"
            )
        }
        let previous = months.dropLast().last
        let before = previous.map { "\(FinanceFormat.money($0.amount)) in \(name($0.period))" } ?? ""
        let bars = months.count > 1 ? HomeTile.Detail.bars(months.map(\.amount)) : .none
        return HomeTile(
            top: .init(eyebrow: "Spent in \(month)", title: money, subtitle: before, isAmount: true, detail: bars),
            small: .init(eyebrow: "Spent in \(month)", title: money, subtitle: before, isAmount: true, detail: bars),
            wide: .init(title: "Spent in \(month)", subtitle: before, figure: .init(money)),
            fact: "\(money) spent"
        )
    }

    // MARK: Top categories

    /// The budgets most has gone on, each with how much of it is used. With no
    /// budgets, the categories most has gone on, against the biggest.
    static func categories(period: YearMonth, status: BudgetStatus) -> HomeTile {
        let month = name(period)
        let leaders: [HomeTile.Leader]
        /// "$422 left" beside it left a small tile's name as "Groc…".
        var short: HomeTile.Content?
        let heading: String
        if status.lines.contains(where: { $0.limit > 0 }) {
            heading = "Top budgets"
            let lines = status.lines.sorted { ($0.spent, $0.limit) > ($1.spent, $1.limit) }.prefix(3)
            leaders = lines.map { line in
                let amount = FinanceFormat.money(abs(line.remaining))
                return .init(id: line.id, line.category, value: "\(amount) \(line.isOver ? "over" : "left")", fraction: min(max(line.fractionSpent, 0), 1))
            }
            let used = zip(lines, leaders).map { line, leader in
                HomeTile.Leader(id: leader.id, leader.name, value: line.fractionSpent.formatted(.percent.precision(.fractionLength(0))), fraction: leader.fraction)
            }
            short = .init(eyebrow: "Budget used", detail: .leaders(used, footer: month))
        } else {
            heading = "Top categories"
            let spent = status.unbudgetedLines.filter { $0.spent > 0 }.prefix(3)
            let most = spent.first?.spent ?? 1
            leaders = spent.map { .init(id: $0.id, $0.category, value: FinanceFormat.money($0.spent), fraction: $0.spent / most) }
        }
        guard let first = leaders.first else {
            return .prompt(.unused, name: "Finance", title: "No categories yet", message: "See which budgets are running low", button: "Set a budget", action: .add(FinanceTrackerModule.addsBudget), fact: "No categories yet")
        }
        return HomeTile(
            top: .init(eyebrow: heading, aside: month, detail: .leaders(leaders)),
            small: short ?? .init(eyebrow: heading, detail: .leaders(leaders, footer: month)),
            wide: .init(detail: .rows(leaders.prefix(2).map { .init($0.name, $0.value) })),
            fact: "\(first.name): \(first.value)"
        )
    }

    // MARK: Month checklist

    /// What's still to fill in before the month can be closed.
    static func checklist(period: YearMonth, _ checklist: MonthChecklist, isClosed: Bool) -> HomeTile {
        let month = name(period)
        guard !isClosed else {
            let message = "Every balance is in"
            return HomeTile(
                .quiet,
                top: .init(eyebrow: "Month checklist", title: "\(month) is closed", subtitle: message),
                small: .init(eyebrow: "Checklist", title: "\(month) is closed"),
                wide: .init(title: "\(month) is closed", subtitle: message),
                fact: "\(month) is closed"
            )
        }
        let left = max(checklist.total - checklist.updated, 0)
        let title = left == 0 ? "Ready to close" : "\(left) left to do"
        let progress = LookProgress(done: checklist.updated, total: checklist.total)
        var rows = [HomeTile.Row("Balances and prices", "\(checklist.balances.updated) of \(checklist.balances.total)")]
        if checklist.points.total > 0 {
            rows.append(.init("Points", "\(checklist.points.updated) of \(checklist.points.total)"))
        }
        if checklist.charges.total > 0 {
            rows.append(.init("Card charges verified", "\(checklist.charges.updated) of \(checklist.charges.total)"))
        }
        let done = "\(checklist.updated) of \(checklist.total) done"
        return HomeTile(
            top: .init(eyebrow: "\(month) checklist", title: title, detail: .rows(rows)),
            small: .init(eyebrow: "\(month) checklist", title: title, subtitle: done, detail: .progress(progress)),
            wide: .init(title: "\(month) checklist", subtitle: done, figure: left == 0 ? .init("Ready") : .init("\(left)", "left"), detail: .progress(progress)),
            fact: title
        )
    }

    // MARK: Points

    /// Points and miles, each on its own, then whatever expires soon, or else
    /// the biggest balances.
    static func points(_ accounts: [SharedFinancePointsAccount], asOf now: Date) -> HomeTile {
        let open = accounts.filter { !$0.isArchived }
        guard !open.isEmpty else {
            return .prompt(.unused, name: "Points", title: "No accounts yet", message: "Cards, hotels and airlines, updated each month", button: "Open Finance", shortButton: "Open", action: .open, fact: "No points yet")
        }
        let total = FinancePointsTotal(open)
        let points = FinancePointsUnit.points.text(total.points)
        let miles = FinancePointsUnit.miles.text(total.miles)
        let isMilesOnly = total.points == 0 && total.miles != 0
        let title = isMilesOnly ? miles : points
        let second = !isMilesOnly && total.miles != 0 ? miles : ""
        let expiring = FinancePointsGrouping.expiringSoon(open, asOf: now)
        let rows: [HomeTile.Row] = if expiring.isEmpty {
            open
                .map { (account: $0, amount: $0.latestFigure?.amount ?? 0) }
                .sorted { $0.amount > $1.amount }
                .prefix(2)
                .map { .init($0.account.displayName, $0.account.kind.unit.text($0.amount)) }
        } else {
            expiring.prefix(2).map { .init($0.displayName, expiry($0, asOf: now)) }
        }
        let note = expiring.first.map { "\($0.displayName): \(expiry($0, asOf: now))" }
        return HomeTile(
            top: .init(eyebrow: "Points", title: title, subtitle: second, isAmount: true, detail: .rows(rows)),
            small: .init(eyebrow: "Points", title: title, subtitle: second, isAmount: true, detail: .rows(rows)),
            wide: .init(title: title, subtitle: note ?? counted(open.count, "account"), figure: second.isEmpty ? nil : .init(second)),
            fact: title
        )
    }

    // MARK: Card perks

    /// What to use before it's gone, ticked off right there, or else what runs
    /// out next. A card to use isn't ticked: its transactions say so.
    static func perks(_ book: CardPerkBook, asOf now: Date) -> HomeTile {
        guard !book.perks.isEmpty else {
            return .prompt(.unused, name: "Card Perks", title: "No perks yet", message: "Your cards’ credits, before they reset", button: "Open Finance", shortButton: "Open", action: .open, fact: "No perks yet")
        }
        let tasks = book.tasks(asOf: now)
        let due = tasks.filter { $0.isDue(asOf: now) }
        let shown = due.isEmpty ? tasks.filter { $0.lastDay != nil } : due
        guard let next = shown.first else {
            return HomeTile(
                .quiet,
                top: .init(eyebrow: "Card perks", title: "All used", subtitle: "Nothing to use until one resets"),
                small: .init(eyebrow: "Card perks", title: "All used"),
                wide: .init(title: "Card perks", subtitle: "All used for now"),
                fact: "All used"
            )
        }
        let title = due.isEmpty ? "Nothing due soon" : "\(due.count) to use"
        let checks = shown.filter { !$0.isCardUse }.prefix(3).map { HomeTile.Check(id: $0.id, $0.title, note: $0.dayText(asOf: now)) }
        let rows = shown.prefix(2).map { HomeTile.Row($0.title, $0.dayText(asOf: now)) }
        let detail: HomeTile.Detail = checks.isEmpty ? .rows(rows) : .checks(checks)
        return HomeTile(
            due.isEmpty ? .quiet : .active,
            top: .init(eyebrow: "Card perks", title: title, detail: detail),
            small: .init(eyebrow: title, detail: detail),
            wide: .init(title: next.title, subtitle: "\(next.card) · by \(next.dayText(asOf: now))", figure: due.isEmpty ? nil : .init("\(due.count)", "due")),
            fact: title
        )
    }

    /// "Expires Feb 11". It's always soon, and with its year a small tile cut
    /// it off.
    private static func expiry(_ account: SharedFinancePointsAccount, asOf now: Date) -> String {
        guard let date = account.expiresAt else { return "" }
        let verb = date < FinanceCalendar.startOfDay(now) ? "Expired" : "Expires"
        return "\(verb) \(date.formatted(.dateTime.month(.abbreviated).day()))"
    }

    /// "January".
    private static func name(_ period: YearMonth) -> String {
        period.start.formatted(.dateTime.month(.wide))
    }
}
