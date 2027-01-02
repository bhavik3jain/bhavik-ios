import Charts
import Core
import CoreData
import SwiftUI

/// The phone's Summary: what's left to spend this month and how it's going,
/// then what there is to finish, the household's net worth and what makes it
/// up, the month in brief, and points. The Mac's is `MacFinanceDashboard`.
struct PhoneSummary: View {
    let snapshot: FinanceSnapshot
    /// The open month, which the spending is about. Net worth and the brief are
    /// the reported month's: see `FinanceHome.reportedMonth`.
    let latest: SharedFinanceMonth
    @Binding var filter: OwnerFilter
    let brief: MonthBriefCard?
    /// For when there's no brief, whose card has the report's button.
    let openReport: () -> Void
    let openBudget: () -> Void
    let setBudget: () -> Void
    let openPoints: () -> Void
    let open: (BalanceTile) -> Void

    private var reported: SharedFinanceMonth { FinanceHome.reportedMonth(for: latest, live: snapshot.live) }

    var body: some View {
        let status = BudgetStatus(month: latest)
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                toUse
                spending(SpendLead(status), status)
                if !latest.isClosed { finish }
                worth
                if let brief { card { brief } }
                perks
                points
            }
            .padding(.horizontal, Look.margin)
            .padding(.vertical, 12)
            // The open Duo and a phone on its side: a column, not a stretched one.
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Spending

    private func spending(_ lead: SpendLead, _ status: BudgetStatus) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(lead.title)
                    .lookFont(15, .medium, relativeTo: .subheadline)
                    .foregroundStyle(Look.secondary)
                Text(lead.figure)
                    .lookFont(52, .semibold, tracking: -1.6, relativeTo: .largeTitle)
                    .foregroundStyle(lead.meaning == .bad ? Look.red : Look.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .padding(.leading, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if lead.hasBudget {
                VStack(spacing: 14) {
                    PaceChart(pace: FinanceTile.pace(
                        period: latest.period ?? YearMonth(containing: .now),
                        status: status,
                        transactions: latest.transactionsInMonth
                    ))
                    .frame(height: 130)
                    SpendLeadWords(lead: lead)
                }
                .padding(18)
                .lookCard()
                Button(action: openBudget) {
                    RowCard {
                        ForEach(status.closest(4)) { BudgetLineRow(line: $0, state: status.state(of: $0), pace: status.pace).padding(.vertical, 6) }
                        LookRow("All Budgets", value: status.lines.count > 4 ? "\(status.lines.count)" : "")
                    }
                }
                .buttonStyle(.pressable)
                .accessibilityHint("Opens the month's budgets")
            } else if snapshot.canEdit {
                SoftButton("Set a Budget", action: setBudget)
            }
        }
    }

    private var finish: some View {
        NavigationLink {
            MonthEntryView(month: latest)
        } label: {
            MonthProgressRow(month: latest, checklist: snapshot.checklist(of: latest))
                .foregroundStyle(Look.ink)
                .padding(18)
                .lookCard()
        }
        .buttonStyle(.pressable)
    }

    // MARK: - Net worth

    private var worth: some View {
        let history = snapshot.history(filter: filter)
        let summary = snapshot.summary(for: reported, filter: filter)
        let period = reported.period ?? YearMonth(containing: .now)
        return VStack(alignment: .leading, spacing: Look.gap) {
            heading("Net worth") {
                if snapshot.owners.count > 1 { whose }
            }
            NetWorthCard(
                title: reported.title,
                netWorth: summary.netWorth,
                delta: history.delta(.netWorth, at: period),
                series: history.series(.netWorth, through: period, last: 12)
            )
            .padding(18)
            .lookCard()
            RowCard {
                // Health only for a household with an FSA/HSA, so nobody else
                // gets an empty row.
                ForEach(BalanceTile.allCases.filter { $0 != .health || summary.health != 0 }) { tile in
                    Button { open(tile) } label: {
                        LookRow(tile.title, value: FinanceFormat.money(tile.value(in: summary)))
                            .monospacedDigit()
                    }
                    .buttonStyle(.pressable)
                    .accessibilityHint("Shows what makes it up")
                }
                if brief == nil {
                    Button(action: openReport) { LookRow("\(reported.monthName) Report") }
                        .buttonStyle(.pressable)
                }
            }
            Text("Owed is this month's card spend plus what's left on the loans.")
                .lookFont(13, relativeTo: .footnote)
                .foregroundStyle(Look.secondary)
                .padding(.horizontal, 18)
        }
    }

    /// Whose net worth it is. Budgets are the household's whoever is picked, so
    /// this sits down here and not over the spending.
    private var whose: some View {
        Menu {
            Picker("Whose", selection: $filter) {
                Text("Everyone").tag(OwnerFilter.all)
                ForEach(snapshot.owners) { owner in
                    Text(owner.name).tag(OwnerFilter.owner(owner))
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(filter.reportOwnerName ?? "Everyone")
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .lookFont(15, .medium, relativeTo: .subheadline)
            .foregroundStyle(Look.blue)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel("Whose: \(filter.reportOwnerName ?? "Everyone")")
    }

    // MARK: - Card perks

    /// What the app icon's number is for, first thing on opening Finance: it
    /// was most of a page down, and nobody could tell where the number came
    /// from. This device's cards, like the number, whoever's net worth is shown.
    @ViewBuilder
    private var toUse: some View {
        let due = CardPerkBook(household: snapshot.household, owner: CardPerkReminders.owner).due()
        if let first = due.first {
            Button(action: openPerks) {
                HStack(spacing: 12) {
                    CountBadge(due.count)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(due.count == 1 ? "Card perk to use" : "Card perks to use")
                            .lookFont(17, .semibold, tracking: -0.2)
                            .foregroundStyle(Look.ink)
                        Text("\(first.title) by \(first.dayText())" + (due.count > 1 ? ", and \(due.count - 1) more" : ""))
                            .lookFont(14, relativeTo: .footnote)
                            .foregroundStyle(Look.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Look.secondary)
                        .accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .padding(18)
                .lookCard()
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
        }
    }

    /// Only once there's a perk, or a card that's been idle: a household with
    /// neither has nothing here to read.
    @ViewBuilder
    private var perks: some View {
        let book = CardPerkBook(household: snapshot.household, owner: filter.reportOwnerName ?? "")
        let due = book.due()
        if !book.perks.isEmpty || !due.isEmpty {
            VStack(alignment: .leading, spacing: Look.gap) {
                heading("Card perks") { EmptyView() }
                RowCard {
                    ForEach(due.prefix(3)) { task in
                        Button(action: openPerks) { LookRow(task.title, value: task.dayText()) }
                            .buttonStyle(.pressable)
                    }
                    Button(action: openPerks) { LookRow("All Card Perks", value: due.isEmpty ? "None to use now" : "") }
                        .buttonStyle(.pressable)
                }
            }
        }
    }

    private func openPerks() { CardPerksRouter.shared.isPending = true }

    // MARK: - Points

    @ViewBuilder
    private var points: some View {
        let accounts = snapshot.openPointsAccounts(filter: filter)
        if !accounts.isEmpty {
            VStack(alignment: .leading, spacing: Look.gap) {
                heading("Points") { EmptyView() }
                RowCard {
                    PointsSummaryRows(accounts: accounts)
                        .foregroundStyle(Look.ink)
                        .frame(minHeight: 48)
                    Button(action: openPoints) { LookRow("All Points Accounts") }
                        .buttonStyle(.pressable)
                }
            }
        }
    }

    // MARK: - Pieces

    private func heading(_ title: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack {
            Text(title)
                .lookFont(19, .semibold, tracking: -0.4, relativeTo: .title3)
                .foregroundStyle(Look.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 4)
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lookCard()
    }
}

/// "$1,284 of $2,000 spent" and "$342 under an even pace", under the chart.
struct SpendLeadWords: View {
    let lead: SpendLead

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                words.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 4) { words }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .lookFont(14, relativeTo: .subheadline)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var words: some View {
        Text(lead.spent)
            .foregroundStyle(Look.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        if !lead.pace.isEmpty {
            Text(lead.pace)
                .fontWeight(.medium)
                .foregroundStyle(lead.meaning == .good ? Look.green : Look.ink)
        }
    }
}

/// The big number, its change on last month, and a year's line.
private struct NetWorthCard: View {
    let title: String
    let netWorth: Double
    let delta: Double?
    let series: [FinanceHistory.Value]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .lookFont(15, relativeTo: .subheadline)
                .foregroundStyle(Look.secondary)
            Text(FinanceFormat.money(netWorth))
                .foregroundStyle(Look.ink)
                .financeFigure()
                .contentTransition(.numericText())
            if let delta {
                HStack(spacing: 4) {
                    DeltaText(delta: delta)
                    Text(delta.rounded() == 0 ? "No change on last month" : "on last month")
                        .foregroundStyle(Look.secondary)
                }
                .lookFont(15, relativeTo: .subheadline)
            }
            if series.count > 1 {
                Chart(series) { point in
                    LineMark(
                        x: .value("Month", point.period.start, unit: .month),
                        y: .value("Net worth", point.value)
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .foregroundStyle(Look.blue)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month)) { _ in
                        AxisValueLabel(format: .dateTime.month(.narrow))
                    }
                }
                .frame(height: 110)
                .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
