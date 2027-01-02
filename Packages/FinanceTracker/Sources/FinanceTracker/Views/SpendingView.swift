import Charts
import Core
import CoreData
import SwiftUI

/// Spending's three views. The Summary's budgets open on the last.
enum SpendingMode: String, CaseIterable, Identifiable {
    case transactions = "Transactions"
    case categories = "Categories"
    case budget = "Budget"
    var id: String { rawValue }
}

/// A month's transactions — on cards and from cash accounts — and how they
/// sit against its budgets.
struct SpendingView: View {
    @Environment(\.moduleLayout) private var layout
    @Environment(\.managedObjectContext) private var context
    @Environment(\.financePersistentContainer) private var container
    var data = FinanceFetches()

    private typealias Mode = SpendingMode

    /// Remembered, so Spending reopens on the view last used.
    @AppStorage("finance.spendingMode") private var mode = Mode.transactions
    /// nil follows the latest month.
    @State private var chosenPeriod: YearMonth?
    @State private var cardFilter: SharedFinanceAccount?
    @State private var editing: SharedFinanceTransaction?
    @State private var adding = false
    @State private var categoryEditor: CategoryBudgetEditorView.Target?
    @State private var isVerifying = false

    /// The Mac verifies in place, in this window; the phone in a sheet.
    private var isVerifyingOnMac: Bool { layout == .sidebar && isVerifying }

    var body: some View {
        let snapshot = data.snapshot
        let isEditable = snapshot.canEdit
        let period = chosenPeriod ?? snapshot.latestMonth?.period ?? YearMonth(containing: .now)
        NavigationStack {
            Group {
                if isVerifyingOnMac {
                    MacStatementVerifyView(period: period, isEditable: isEditable, edit: { editing = $0 }) {
                        isVerifying = false
                    }
                } else if layout == .sidebar, mode == .transactions, !snapshot.paymentAccounts.isEmpty {
                    macTransactions(snapshot, period: period, isEditable: isEditable)
                } else {
                    list(snapshot, period: period, isEditable: isEditable)
                }
            }
            .navigationTitle(isVerifyingOnMac ? "Verify Statement" : layout == .sidebar ? "Spending" : period.title)
            .moduleScreen()
            .toolbar {
                if layout == .sidebar, !isVerifyingOnMac {
                    BarItem {
                        Picker("View", selection: $mode) {
                            ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                }
                // On the phone the month is the title, and a tap on it picks another.
                if layout == .sidebar {
                    ToolbarItem(placement: .navigation) {
                        monthMenu(snapshot, selected: period)
                    }
                } else {
                    ToolbarItem(placement: .principal) {
                        monthMenu(snapshot, selected: period)
                    }
                }
                if isEditable, mode == .transactions, !isVerifyingOnMac {
                    BarItem {
                        Button {
                            isVerifying = true
                        } label: {
                            Label("Verify a Statement", systemImage: "checkmark.seal").labelStyle(.iconOnly)
                        }
                        .disabled(snapshot.cards.isEmpty)
                    }
                }
                if isEditable, !isVerifyingOnMac {
                    BarItem {
                        addButton(snapshot, month: snapshot.household?.month(for: period))
                    }
                }
            }
            .sheet(isPresented: Binding(
                get: { isVerifying && layout != .sidebar },
                set: { isVerifying = $0 }
            )) {
                StatementVerifySheet(startingPeriod: period)
            }
            .sheet(isPresented: $adding) {
                TransactionEditorView(transaction: nil, defaultDate: TransactionMonthRule.defaultDate(
                    viewing: period,
                    isPicked: chosenPeriod != nil,
                    closedByPeriod: snapshot.closedByPeriod
                ))
            }
            .sheet(item: $editing) { transaction in
                TransactionEditorView(transaction: transaction, defaultDate: transaction.date)
            }
            .sheet(item: $categoryEditor) { target in
                CategoryBudgetEditorView(target: target)
            }
            .onChange(of: snapshot.paymentAccounts) { _, accounts in
                if let cardFilter, !accounts.contains(cardFilter) { self.cardFilter = nil }
            }
        }
    }

    /// Transactions adds a transaction, Budget a category, and Categories
    /// offers both.
    @ViewBuilder
    private func addButton(_ snapshot: FinanceSnapshot, month: SharedFinanceMonth?) -> some View {
        let addTransaction = Button("Add Transaction", systemImage: "creditcard") { adding = true }
            .disabled(snapshot.paymentAccounts.isEmpty)
        let addCategory = Button("Add Category", systemImage: "tag") {
            if let month { categoryEditor = .init(month: month, category: nil) }
        }
        .disabled(month == nil)
        switch mode {
        case .transactions:
            Button {
                adding = true
            } label: {
                Label("Add Transaction", systemImage: "plus").labelStyle(.iconOnly)
            }
            .disabled(snapshot.paymentAccounts.isEmpty)
        case .categories:
            Menu {
                addTransaction
                addCategory
            } label: {
                Label("Add", systemImage: "plus").labelStyle(.iconOnly)
            }
        case .budget:
            Button {
                if let month { categoryEditor = .init(month: month, category: nil) }
            } label: {
                Label("Add Category", systemImage: "plus").labelStyle(.iconOnly)
            }
            .disabled(month == nil)
        }
    }

    // MARK: - Transactions

    private func list(_ snapshot: FinanceSnapshot, period: YearMonth, isEditable: Bool) -> some View {
        ModuleList {
            // On the Mac this switch is in the toolbar, not a list row.
            if layout == .tabs {
                Section {
                    Picker("View", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }

            switch mode {
            case .transactions:
                transactionSections(snapshot, period: period, isEditable: isEditable)
            case .categories:
                categorySections(snapshot, period: period, isEditable: isEditable)
            case .budget:
                budgetSections(snapshot, period: period, isEditable: isEditable)
            }
        }
        // Categories on the Mac: a donut and a bar per category read better
        // held to a width than stretched across the window.
        .frame(maxWidth: layout == .sidebar && mode == .categories ? 900 : .infinity)
        .frame(maxWidth: .infinity)
    }

    /// A chip per card, and per cash account paid from this month, filtering
    /// Transactions and Categories alike.
    private func cardChips(_ snapshot: FinanceSnapshot, period: YearMonth, monthTransactions: [SharedFinanceTransaction]) -> some View {
        ChipRow {
            FinanceChip(
                title: "All",
                detail: FinanceFormat.money(SpendingSummary.total(monthTransactions)),
                isSelected: cardFilter == nil
            ) { cardFilter = nil }
            ForEach(Self.filterAccounts(snapshot, period: period)) { card in
                FinanceChip(
                    title: card.name.isEmpty ? card.displayName : card.name,
                    detail: FinanceFormat.money(card.spend(in: period)),
                    isSelected: cardFilter == card
                ) { cardFilter = card }
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    /// What the filter offers: every card still open, and any account —
    /// cash ones included — with spending in `period`. A checking account
    /// nobody paid from this month would only be a chip reading $0.
    static func filterAccounts(_ snapshot: FinanceSnapshot, period: YearMonth) -> [SharedFinanceAccount] {
        snapshot.paymentAccounts.filter { account in
            account.spend(in: period) != 0 || (account.category == .card && !account.isArchived)
        }
    }

    // MARK: - Categories

    @ViewBuilder
    private func categorySections(_ snapshot: FinanceSnapshot, period: YearMonth, isEditable: Bool) -> some View {
        let monthTransactions = SpendingSummary.transactions(snapshot.transactions, in: period)
        let shown = cardFilter.map { card in monthTransactions.filter { $0.card == card } } ?? monthTransactions
        if Self.filterAccounts(snapshot, period: period).count > 1 {
            Section {
                cardChips(snapshot, period: period, monthTransactions: monthTransactions)
            }
        }
        CategoryBreakdownSections(transactions: shown, periodTitle: period.title)

        // The month's own categories with nothing spent yet: otherwise one
        // just added here would appear nowhere on this screen.
        if cardFilter == nil, let month = snapshot.household?.month(for: period) {
            let spentKeys = Set(monthTransactions.map { SpendingSummary.key($0.category) })
            let unspent = month.sortedBudgets.filter { !spentKeys.contains(SpendingSummary.key($0.category)) }
            if !unspent.isEmpty {
                Section("Nothing spent yet") {
                    ForEach(unspent) { budget in
                        Button {
                            if isEditable { categoryEditor = .init(month: month, category: budget.category) }
                        } label: {
                            LabeledContent(budget.category) {
                                Text(budget.hasLimit ? "\(FinanceFormat.money(budget.limit)) budget" : "No budget")
                                    .monospacedDigit()
                            }
                            .contentShape(Rectangle())
                        }
                        .tint(.primary)
                    }
                }
            }
        }
    }

    /// The Mac's transactions: a table, with the card filter in the toolbar
    /// rather than a row of chips above it.
    private func macTransactions(_ snapshot: FinanceSnapshot, period: YearMonth, isEditable: Bool) -> some View {
        let monthTransactions = SpendingSummary.transactions(snapshot.transactions, in: period)
        let shown = cardFilter.map { card in monthTransactions.filter { $0.card == card } } ?? monthTransactions
        return MacTransactionsView(
            transactions: shown,
            isEditable: isEditable,
            edit: { editing = $0 },
            delete: { transaction in
                context.delete(transaction)
                try? context.saveIfNeeded()
            },
            filter: { cardMenu(snapshot, period: period) }
        )
        .overlay {
            if shown.isEmpty {
                ContentUnavailableView("Nothing in \(period.title) yet", systemImage: "creditcard")
            }
        }
    }

    private func cardMenu(_ snapshot: FinanceSnapshot, period: YearMonth) -> some View {
        Picker(selection: $cardFilter) {
            Text("All Accounts").tag(SharedFinanceAccount?.none)
            Divider()
            ForEach(Self.filterAccounts(snapshot, period: period)) { card in
                Text(card.name.isEmpty ? card.displayName : card.name).tag(Optional(card))
            }
        } label: {
            Label("Card", systemImage: "creditcard")
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder
    private func transactionSections(_ snapshot: FinanceSnapshot, period: YearMonth, isEditable: Bool) -> some View {
        let monthTransactions = SpendingSummary.transactions(snapshot.transactions, in: period)
        let shown = cardFilter.map { card in monthTransactions.filter { $0.card == card } } ?? monthTransactions

        if snapshot.paymentAccounts.isEmpty {
            Section {
                Text("Add a card or a cash account under Holdings → Accounts first; every transaction is paid with one.")
                    .foregroundStyle(.secondary)
            }
        } else {
            Section {
                cardChips(snapshot, period: period, monthTransactions: monthTransactions)

                // A colour a category is the Mac's: on the phone, Categories
                // has them by size.
                let categories = SpendingSummary.byCategory(shown)
                if layout == .sidebar, !categories.isEmpty {
                    CategoryBar(totals: categories)
                }
            }
        }

        if shown.isEmpty, !snapshot.paymentAccounts.isEmpty {
            Section {
                Text("Nothing in \(period.title) yet.")
                    .foregroundStyle(.secondary)
            }
        }

        ForEach(SpendingSummary.byDay(shown)) { day in
            Section {
                ForEach(day.transactions) { transaction in
                    Button {
                        if isEditable { editing = transaction }
                    } label: {
                        TransactionRow(transaction: transaction)
                    }
                    .tint(.primary)
                    .swipeActions(edge: .trailing) {
                        if isEditable {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                context.delete(transaction)
                                try? context.saveIfNeeded()
                            }
                        }
                    }
                }
            } header: {
                AcrossRow {
                    Text(day.day, format: .dateTime.weekday(.wide).day().month(.abbreviated))
                    Spacer()
                    Text(FinanceFormat.cents(day.total))
                        .headerDetail()
                        .monospacedDigit()
                }
            }
        }
    }

    // MARK: - Budget

    @ViewBuilder
    private func budgetSections(_ snapshot: FinanceSnapshot, period: YearMonth, isEditable: Bool) -> some View {
        if let month = snapshot.household?.month(for: period) {
            let status = BudgetStatus(month: month)
            if layout == .sidebar {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Left this month")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(FinanceFormat.money(status.left))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(status.left < 0 ? Color.orange : Color.primary)
                        Text("\(FinanceFormat.money(status.totalSpent)) spent of \(FinanceFormat.money(status.totalLimit))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        BudgetBar(fraction: status.totalLimit > 0 ? status.totalSpent / status.totalLimit : 0,
                                  pace: status.pace,
                                  state: status.overallState)
                        if status.unbudgeted != 0 {
                            Text("\(FinanceFormat.money(status.unbudgeted)) more in categories with no budget.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } else {
                phoneBudgetLead(month, period: period, status: status)
            }

            if status.lines.isEmpty, status.unbudgetedLines.isEmpty {
                Section {
                    Text(isEditable
                         ? "No categories in \(period.monthName) yet. Tap + to add one, or add a transaction."
                         : "No categories in \(period.monthName) yet.")
                        .foregroundStyle(.secondary)
                }
            }

            if !status.lines.isEmpty {
                Section {
                    ForEach(status.lines) { line in
                        budgetRow(month: month, category: line.category, isEditable: isEditable) {
                            BudgetLineRow(line: line, state: status.state(of: line), pace: status.pace)
                        }
                    }
                } header: {
                    Text("Budgeted")
                } footer: {
                    Text(layout == .sidebar
                        ? "The line on each bar is how far through \(period.monthName) we are. Budgets carry into the next month when it's started."
                        : "Budgets carry into the next month when it's started.")
                }
            }

            if !status.unbudgetedLines.isEmpty {
                Section {
                    ForEach(status.unbudgetedLines) { line in
                        budgetRow(month: month, category: line.isUncategorised ? nil : line.category, isEditable: isEditable) {
                            UnbudgetedLineRow(line: line)
                        }
                    }
                } header: {
                    Text("No budget")
                } footer: {
                    if isEditable {
                        Text("Tap a category to give it a budget.")
                    }
                }
            }
        } else {
            Section {
                Text("Start \(period.title) under Months to give it a budget.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The phone's: what's left, the month so far against an even pace, and
    /// what's gone on things with no budget.
    private func phoneBudgetLead(_ month: SharedFinanceMonth, period: YearMonth, status: BudgetStatus) -> some View {
        let lead = SpendLead(status)
        return Section {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lead.title)
                        .lookFont(15, relativeTo: .subheadline)
                        .foregroundStyle(Look.secondary)
                    Text(lead.figure)
                        .foregroundStyle(lead.meaning == .bad ? Look.red : Look.ink)
                        .financeFigure()
                }
                .accessibilityElement(children: .combine)
                if lead.hasBudget {
                    PaceChart(pace: FinanceTile.pace(period: period, status: status, transactions: month.transactionsInMonth))
                        .frame(height: 110)
                    SpendLeadWords(lead: lead)
                }
            }
            .padding(.vertical, 8)
        } footer: {
            if lead.hasBudget, status.unbudgeted != 0 {
                Text("\(FinanceFormat.money(status.unbudgeted)) more in categories with no budget.")
            }
        }
    }

    /// A Budget line that opens its category's editor, with a swipe to take
    /// the category off the month. `category` is nil for "Other", which no
    /// budget can match.
    @ViewBuilder
    private func budgetRow(
        month: SharedFinanceMonth,
        category: String?,
        isEditable: Bool,
        @ViewBuilder label: () -> some View
    ) -> some View {
        let budget = category.flatMap { month.budget(for: $0) }
        Button {
            if isEditable, let category { categoryEditor = .init(month: month, category: category) }
        } label: {
            label()
                .contentShape(Rectangle())
        }
        .tint(.primary)
        .swipeActions(edge: .trailing) {
            if isEditable, let budget {
                Button("Remove", systemImage: "trash", role: .destructive) {
                    context.delete(budget)
                    try? context.saveIfNeeded()
                }
            }
        }
    }

    // MARK: - Month

    private func monthMenu(_ snapshot: FinanceSnapshot, selected: YearMonth) -> some View {
        Menu {
            ForEach(Self.periods(snapshot)) { period in
                Button {
                    chosenPeriod = period
                } label: {
                    if period == selected {
                        Label(period.title, systemImage: "checkmark")
                    } else {
                        Text(period.title)
                    }
                }
            }
        } label: {
            if layout == .sidebar {
                Label(selected.shortName, systemImage: "calendar")
                    .labelStyle(.titleAndIcon)
            } else {
                HStack(spacing: 5) {
                    Text(selected.title)
                        .font(.headline)
                    Image(systemName: "chevron.down.circle.fill")
                        .imageScale(.small)
                        .foregroundStyle(Look.secondary)
                }
                .foregroundStyle(Look.ink)
                .frame(minHeight: 44)
                .contentShape(.rect)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Month, \(selected.title)")
            }
        }
    }

    /// Every started month, plus any month with transactions, plus this one —
    /// newest first.
    private static func periods(_ snapshot: FinanceSnapshot) -> [YearMonth] {
        var periods = Set(snapshot.months.compactMap(\.period))
        periods.formUnion(snapshot.transactions.map(\.countedPeriod))
        periods.insert(YearMonth(containing: .now))
        return periods.sorted(by: >)
    }
}

struct TransactionRow: View {
    @ObservedObject var transaction: SharedFinanceTransaction

    var body: some View {
        // Redrawn on its own delete, before the list drops the row: see `isGone`.
        if !transaction.isGone { row }
    }

    private var row: some View {
        AcrossRow(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(transaction.merchant.isEmpty ? "Untitled" : transaction.merchant)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    if transaction.isVerified {
                        VerifiedSeal()
                            .font(.caption)
                    }
                }
                if !transaction.detailLine.isEmpty {
                    Text(transaction.detailLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if transaction.isCountedOutsideItsDate {
                    Text("Counts toward \(transaction.countedPeriod.monthName)")
                        .font(.caption)
                        .foregroundStyle(.moduleAccent)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(FinanceFormat.cents(transaction.actualCost))
                    .monospacedDigit()
                    .foregroundStyle(transaction.isRefund ? .moduleGood : .modulePlain)
                if transaction.isSplit {
                    Text("of \(FinanceFormat.cents(transaction.cost))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .contentShape(Rectangle())
    }
}

/// Where the month's money went, as one stacked bar.
struct CategoryBar: View {
    let totals: [SpendingTotal]

    var body: some View {
        let positive = totals.filter { $0.total > 0 }
        let domain = CategoryPalette.domain(totals.map(\.name))
        Chart(positive) { total in
            BarMark(x: .value("Spent", total.total))
                .foregroundStyle(by: .value("Category", total.name))
        }
        .chartForegroundStyleScale(domain: domain, range: CategoryPalette.range(for: domain))
        .chartXAxis(.hidden)
        .chartLegend(position: .bottom, alignment: .leading)
        .frame(height: positive.count > 4 ? 90 : 64)
    }
}

/// A budget bar: the fill, coloured by state, and a tick at the pace.
private struct BudgetBar: View {
    let fraction: Double
    let pace: Double
    let state: BudgetState

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.15))
                Capsule()
                    .fill(state.color)
                    .frame(width: width * min(max(fraction, 0), 1))
                Rectangle()
                    .fill(Color.primary.opacity(0.6))
                    .frame(width: 2, height: 12)
                    .offset(x: width * min(max(pace, 0), 1) - 1)
            }
        }
        .frame(height: 8)
        .padding(.vertical, 2)
        .accessibilityElement()
        .accessibilityLabel("\(Int((fraction * 100).rounded())) percent spent, \(Int((pace * 100).rounded())) percent of the month gone")
    }
}

struct BudgetLineRow: View {
    let line: BudgetLine
    let state: BudgetState
    let pace: Double

    @Environment(\.moduleLayout) private var layout
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if layout == .sidebar { mac } else { phone }
    }

    /// What's gone in ink, and red only once it's over.
    private var phone: some View {
        let across = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return VStack(alignment: .leading, spacing: 9) {
            across {
                Text(line.category)
                    .lookFont(16, .medium, tracking: -0.2)
                    .foregroundStyle(Look.ink)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text("\(Text(FinanceFormat.money(line.spent)).fontWeight(.semibold).foregroundStyle(line.isOver ? Look.red : Look.ink)) of \(FinanceFormat.money(line.limit))")
                    .lookFont(15, relativeTo: .subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Look.secondary)
                    .layoutPriority(1)
            }
            LookBar(line.fractionSpent, color: line.isOver ? Look.red : Look.ink)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityValue(caption)
    }

    private var mac: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(line.category)
                    .fontWeight(.semibold)
                Spacer()
                Text("\(FinanceFormat.money(line.spent)) of \(FinanceFormat.money(line.limit))")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            BudgetBar(fraction: line.fractionSpent, pace: pace, state: state)
            Text(caption)
                .font(.caption)
                .foregroundStyle(state == .onTrack ? Color.secondary : state.color)
        }
        .padding(.vertical, 2)
    }

    private var caption: String {
        switch state {
        case .onTrack: "\(FinanceFormat.money(line.remaining)) left"
        case .aheadOfPace: "\(FinanceFormat.money(line.remaining)) left · ahead of pace"
        case .over: "\(FinanceFormat.money(-line.remaining)) over"
        }
    }
}

/// A category with no budget: what's gone on it, in grey — never a bar
/// that can turn orange.
private struct UnbudgetedLineRow: View {
    let line: UnbudgetedLine

    var body: some View {
        AcrossRow(alignment: .firstTextBaseline) {
            Text(line.category)
                .fontWeight(.semibold)
            Spacer()
            Text(line.spent == 0 ? "Nothing spent" : "\(FinanceFormat.money(line.spent)) spent")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

extension BudgetState {
    /// Green on track, amber ahead of pace, orange over.
    var color: Color {
        switch self {
        case .onTrack: .green
        case .aheadOfPace: Color(red: 0.95, green: 0.70, blue: 0.10)
        case .over: .orange
        }
    }
}
