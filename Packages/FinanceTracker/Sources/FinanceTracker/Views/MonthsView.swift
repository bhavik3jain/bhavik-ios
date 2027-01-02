import Charts
import Core
import CoreData
import SwiftUI

/// Every month, newest first, with one figure charted across them. + starts
/// the next month, every balance at zero.
struct MonthsView: View {
    @Environment(\.moduleLayout) private var layout
    @Environment(\.managedObjectContext) private var context
    @Environment(\.financePersistentContainer) private var container
    @Environment(\.financeReportPreferences) private var reportPreferences
    @Environment(\.financeAdvisor) private var advisor
    @Environment(\.financeAdvisorEnabled) private var isAdvisorEnabled
    var data = FinanceFetches()

    @AppStorage("finance.monthsMetric") private var metricRaw = FinanceMetric.netWorth.rawValue
    @State private var pendingDelete: SharedFinanceMonth?
    /// The month the Mac's table opened by double-click.
    @State private var opened: SharedFinanceMonth?
    /// A month's report or a year in review: the viewer on the phone, a
    /// window of its own on the Mac.
    @State private var reportRequest: FinanceReportWindowValue?

    private var metric: FinanceMetric { FinanceMetric(rawValue: metricRaw) ?? .netWorth }

    var body: some View {
        let snapshot = data.snapshot
        let isEditable = snapshot.canEdit
        NavigationStack {
            Group {
                if snapshot.months.isEmpty {
                    ModuleEmpty("No months yet", systemImage: "calendar", message: "Each month is a snapshot of every balance. Start one to begin.") {
                        if isEditable {
                            Button("Start \(YearMonth(containing: .now).title)") { startNextMonth() }
                                .modulePrimaryAction()
                        } else if snapshot.isWaitingForICloud {
                            ProgressView("Checking iCloud…")
                        }
                    }
                    .scrollsForRefresh()
                } else {
                    list(snapshot, isEditable: isEditable)
                }
            }
            .refreshesFromCloud()
            .navigationTitle("Months")
            .moduleScreen()
            .toolbar {
                if layout == .sidebar {
                    BarItem {
                        Picker(selection: $metricRaw) {
                            ForEach(FinanceMetric.allCases) { option in
                                Text(option.displayName).tag(option.rawValue)
                            }
                        } label: {
                            Label("Show", systemImage: "chart.bar")
                        }
                        .pickerStyle(.menu)
                        .help("What the chart shows")
                    }
                    let years = FinanceReportData.reportYears(in: snapshot.months)
                    if !years.isEmpty {
                        BarItem {
                            Menu {
                                ForEach(years, id: \.self) { year in
                                    Button("\(String(year)) in Review") { viewReport(.year(year)) }
                                }
                                if canWriteReviews {
                                    Divider()
                                    Menu("Write Review Again") {
                                        ForEach(years, id: \.self) { year in
                                            Button("\(String(year)) in Review") { writeReviewAgain(.year(year)) }
                                        }
                                    }
                                }
                            } label: {
                                Label("Year in Review", systemImage: "calendar.badge.clock")
                            }
                            .help("A year's report: net worth, spending and budgets month by month")
                        }
                    }
                }
            }
            .toolbar {
                if isEditable {
                    BarItem {
                        Button {
                            startNextMonth()
                        } label: {
                            Label(nextMonthLabel(snapshot), systemImage: "plus")
                                .labelStyle(.iconOnly)
                        }
                    }
                }
            }
            .presentsReport($reportRequest)
            .confirmationDialog(
                "Delete \(pendingDelete?.title ?? "month")?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete Month", role: .destructive) {
                    if let pendingDelete { context.delete(pendingDelete) }
                    pendingDelete = nil
                    try? context.saveIfNeeded()
                }
            } message: {
                Text("Its balances, points, prices and budgets go with it. Transactions stay — they belong to their cards.")
            }
        }
    }

    @ViewBuilder
    private func list(_ snapshot: FinanceSnapshot, isEditable: Bool) -> some View {
        if layout == .sidebar {
            MacMonthsView(
                history: snapshot.history(),
                metric: metric,
                isEditable: isEditable,
                open: { opened = $0 },
                viewReport: { month in month.period.map { viewReport(.month($0)) } },
                writeReviewAgain: canWriteReviews ? { month in month.period.map { writeReviewAgain(.month($0)) } } : nil,
                delete: { pendingDelete = $0 }
            )
            .navigationDestination(item: $opened) { MonthEntryView(month: $0) }
            .debugOpensFirstItem { opened = data.snapshot.latestMonth }
        } else {
            phoneList(snapshot, isEditable: isEditable)
        }
    }

    private func phoneList(_ snapshot: FinanceSnapshot, isEditable: Bool) -> some View {
        let history = snapshot.history()
        let series = history.series(metric)
        return ModuleList {
            Section {
                // On the Mac this is a toolbar menu, not a list row.
                if layout == .tabs {
                    Picker("Show", selection: $metricRaw) {
                        ForEach(FinanceMetric.allCases) { option in
                            Text(option.displayName).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                }

                if !series.isEmpty {
                    MonthsChart(series: series, metric: metric)
                        .frame(height: 160)
                        .padding(.vertical, 6)
                }
            }

            Section {
                ForEach(Array(history.points.reversed())) { point in
                    NavigationLink {
                        MonthEntryView(month: point.month)
                    } label: {
                        MonthRow(
                            month: point.month,
                            value: point.summary.value(for: metric),
                            delta: history.delta(metric, at: point.period),
                            upIsGood: metric != .cardSpend,
                            showsDelta: layout == .sidebar || point.month.isClosed || snapshot.checklist(of: point.month).fraction >= 1
                        )
                    }
                    .swipeActions(edge: .trailing) {
                        if isEditable {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                pendingDelete = point.month
                            }
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button("Report", systemImage: "doc.text") { viewReport(.month(point.period)) }
                            .moduleTint()
                    }
                    .contextMenu {
                        Button("View Report", systemImage: "doc.text") { viewReport(.month(point.period)) }
                        if canWriteReviews {
                            Button("Write Review Again", systemImage: "arrow.clockwise") { writeReviewAgain(.month(point.period)) }
                        }
                    }
                }
            }

            let years = FinanceReportData.reportYears(in: snapshot.months)
            if !years.isEmpty {
                Section("Year in Review") {
                    ForEach(years, id: \.self) { year in
                        Button {
                            viewReport(.year(year))
                        } label: {
                            HStack {
                                Label("\(String(year)) in Review", systemImage: "calendar.badge.clock")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("View Report", systemImage: "doc.text") { viewReport(.year(year)) }
                            if canWriteReviews {
                                Button("Write Review Again", systemImage: "arrow.clockwise") { writeReviewAgain(.year(year)) }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Opens `scope`'s report on Settings' "Whose by default".
    private func viewReport(_ scope: ReportScope) {
        reportRequest = FinanceReportWindowValue(scope: scope, ownerName: reportPreferences.defaultOwnerName)
    }

    /// Whether "Write Review Again" is offered: only where Apple
    /// Intelligence can write one. The plain check has nothing to write
    /// again — it's worked out from the store each time it's shown.
    private var canWriteReviews: Bool {
        advisor.availability(isEnabled: isAdvisorEnabled) == .available
    }

    /// "Write Review Again" on a month or a year: after changing a month,
    /// a review that still reads as before can be thrown away. Forgets the
    /// cached review for every person — it's the month that changed, not
    /// whose figures were last looked at — rewrites any on screen, and opens
    /// the report, which writes its own fresh.
    private func writeReviewAgain(_ scope: ReportScope) {
        ReportReviewModel.writeReviewsAgain(of: scope, advisor: advisor, enabled: isAdvisorEnabled)
        viewReport(scope)
    }

    private func nextMonthLabel(_ snapshot: FinanceSnapshot) -> String {
        guard let latest = snapshot.latestMonth?.period else { return "Start \(YearMonth(containing: .now).title)" }
        return "Start \(latest.next.title)"
    }

    private func startNextMonth() {
        let household = FinanceHouseholdResolver.forWriting(in: context, container: container)
        MonthRollover.startNextMonth(in: household)
        try? context.saveIfNeeded()
    }
}

private struct MonthRow: View {
    @ObservedObject var month: SharedFinanceMonth
    let value: Double
    let delta: Double?
    let upIsGood: Bool
    /// Off on the phone for a month still being filled in: its balances start
    /// at zero, and January read as $311,159 lost, in red.
    var showsDelta = true

    var body: some View {
        AcrossRow(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(month.title)
                    .fontWeight(.semibold)
                if !month.isClosed {
                    Text("IN PROGRESS")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.moduleAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.moduleAccent.opacity(0.15), in: Capsule())
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(FinanceFormat.money(value))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                if showsDelta {
                    DeltaText(delta: delta, upIsGood: upIsGood)
                        .font(.caption)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
