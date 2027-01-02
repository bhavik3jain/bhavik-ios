import Core
import CoreData
import SwiftUI

/// The phone's Points section in a month's entry: every account with last
/// month's figure, a field for this month's, and No Change in one tap.
struct PointsEntrySection: View {
    @ObservedObject var month: SharedFinanceMonth
    let isEditable: Bool
    let save: () -> Void

    var body: some View {
        let accounts = MonthRollover.pointsAccounts(in: month)
        if !accounts.isEmpty {
            let unchangeable = MonthRollover.unchangeablePoints(in: month).count
            let groups = FinancePointsGrouping.byOwner(accounts)
            Section {
                if isEditable, unchangeable > 1 {
                    Button("No Change for the Rest", systemImage: "checkmark.circle") {
                        MonthRollover.confirmUnchangedPoints(in: month)
                        save()
                    }
                }
                ForEach(groups) { group in
                    if group.owner != nil || groups.count > 1 {
                        OwnerGroupHeader(owner: group.owner, title: group.title, detail: PointsEntry.total(of: group.accounts, in: month).summary)
                            .listRowSeparator(.hidden, edges: .bottom)
                    }
                    ForEach(group.accounts) { account in
                        PointsEntryRow(entry: PointsEntry(account: account, month: month), isEditable: isEditable, save: save)
                    }
                }
            } header: {
                HStack {
                    Text("Points")
                    Spacer()
                    Text(MonthRollover.pointsProgress(of: month).label)
                        .headerDetail()
                        .monospacedDigit()
                }
            } footer: {
                if !month.isClosed {
                    Text("Points and miles aren't money, so they stay out of net worth.")
                }
            }
        }
    }
}

/// One account in one month, read once for a row: figures, not objects, so
/// the row redraws when they change.
struct PointsEntry {
    let account: SharedFinancePointsAccount
    let month: SharedFinanceMonth
    let amount: Int?
    let previous: FinancePointsFigure?

    init(account: SharedFinancePointsAccount, month: SharedFinanceMonth) {
        self.account = account
        self.month = month
        amount = month.points(for: account)
        previous = MonthRollover.previousPoints(for: account, in: month)
    }

    /// "August 41,200 pts": the last figure entered, by its own month.
    var previousText: String? {
        previous.map { "\($0.period.monthName) \(account.kind.unit.text($0.amount))" }
    }

    /// nil until both figures are in.
    var change: Int? {
        guard let amount, let previous else { return nil }
        return amount - previous.amount
    }

    /// What's been entered this month, for a person's heading.
    static func total(of accounts: [SharedFinancePointsAccount], in month: SharedFinanceMonth) -> FinancePointsTotal {
        var total = FinancePointsTotal()
        for account in accounts { total.add(month.points(for: account) ?? 0, in: account.kind.unit) }
        return total
    }
}

private struct PointsEntryRow: View {
    let entry: PointsEntry
    let isEditable: Bool
    let save: () -> Void

    @FocusState private var focused: Bool

    private var month: SharedFinanceMonth { entry.month }
    private var account: SharedFinancePointsAccount { entry.account }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            AcrossRow(spacing: 10) {
                PointsNameLabel(account: account)
                    // Ahead of the field, which takes all it's offered: names
                    // were cut short beside an empty one.
                    .layoutPriority(1)
                Spacer(minLength: 8)
                if isEditable {
                    PointsTextField(
                        amount: entry.amount,
                        isFocused: focused,
                        commit: { month.setPoints($0, for: account) },
                        clear: {
                            month.clearPoints(for: account)
                            return month.points(for: account)
                        },
                        endEditing: save
                    )
                    .focused($focused)
                    .frame(minWidth: 96, maxWidth: 130)
                    .accessibilityLabel("\(account.displayName) balance")
                } else {
                    Text(entry.amount.map(account.kind.unit.text) ?? "—")
                        .monospacedDigit()
                }
            }
            AcrossRow(spacing: 8) {
                Text(entry.previousText ?? (entry.amount == nil ? "No balance yet" : "First balance"))
                    .foregroundStyle(entry.previous == nil && entry.amount == nil ? .moduleWarning : .moduleQuiet)
                Spacer(minLength: 8)
                if let change = entry.change {
                    PointsChangeText(change: change)
                } else if isEditable, entry.amount == nil, let previous = entry.previous {
                    Button("No Change") {
                        month.setPoints(previous.amount, for: account)
                        save()
                    }
                    .moduleSecondaryAction()
                    .controlSize(.small)
                    .moduleTint()
                    .accessibilityLabel("No change for \(account.displayName)")
                }
            }
            .font(.caption)
            .padding(.leading, 34)
        }
    }
}

/// The Mac's points in a month's grid, in the columns the categories' cards
/// use. Return moves on through the fields, as it does from the balances above.
struct MacPointsEntryCard: View {
    @ObservedObject var month: SharedFinanceMonth
    let accounts: [SharedFinancePointsAccount]
    let isEditable: Bool
    var focus: FocusState<NSManagedObjectID?>.Binding
    let advance: (NSManagedObjectID) -> Void
    let save: () -> Void

    var body: some View {
        let unchangeable = MonthRollover.unchangeablePoints(in: month).count
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Label("Points", systemImage: "star.circle")
                    .font(.headline)
                Text(MonthRollover.pointsProgress(of: month).label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                if isEditable, unchangeable > 1 {
                    Button("No Change for the Rest") {
                        MonthRollover.confirmUnchangedPoints(in: month)
                        save()
                    }
                    .help("Keep the last balance of the \(counted(unchangeable, "account")) not updated yet")
                }
            }
            .padding(.bottom, 10)

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 0) {
                GridRow {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    Text("Last").frame(width: 110, alignment: .trailing)
                    Text(month.period?.shortName ?? "").frame(width: 130, alignment: .trailing)
                    Text("Change").frame(width: 90, alignment: .trailing)
                    Color.clear.frame(width: 20, height: 1)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.bottom, 4)

                ForEach(FinancePointsGrouping.byOwner(accounts)) { group in
                    Divider()
                    OwnerGroupHeader(owner: group.owner, title: group.title, detail: PointsEntry.total(of: group.accounts, in: month).summary)
                        .padding(.top, 10)
                        .padding(.bottom, 4)
                    ForEach(group.accounts) { account in
                        row(PointsEntry(account: account, month: month))
                    }
                }
            }

            if let missing = MonthRollover.missingPointsText(in: month) {
                Text(missing)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)
            }
        }
        .padding(18)
        .background(.background.secondary, in: .rect(cornerRadius: 16))
    }

    private func row(_ entry: PointsEntry) -> some View {
        let account = entry.account
        let unit = account.kind.unit
        return GridRow {
            HStack(spacing: 6) {
                PointsNameLabel(account: account)
                if entry.amount == nil, !month.isClosed {
                    Circle()
                        .fill(.moduleWarning)
                        .frame(width: 6, height: 6)
                        .help("Not updated yet")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(entry.previous.map { unit.text($0.amount) } ?? "—")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .trailing)
                .help(entry.previous.map { "Entered in \($0.period.title)" } ?? "No balance before this month")

            Group {
                if isEditable {
                    PointsTextField(
                        amount: entry.amount,
                        isFocused: focus.wrappedValue == account.objectID,
                        commit: { month.setPoints($0, for: account) },
                        clear: {
                            month.clearPoints(for: account)
                            return month.points(for: account)
                        },
                        endEditing: save
                    )
                    .textFieldStyle(.roundedBorder)
                    .focused(focus, equals: account.objectID)
                    .onSubmit { advance(account.objectID) }
                } else {
                    Text(entry.amount.map(unit.text) ?? "—")
                        .monospacedDigit()
                }
            }
            .frame(width: 130)

            Group {
                if let change = entry.change { PointsChangeText(change: change) } else { Text("") }
            }
            .frame(width: 90, alignment: .trailing)

            Group {
                if isEditable, entry.amount == nil, let previous = entry.previous {
                    Button {
                        month.setPoints(previous.amount, for: account)
                        save()
                    } label: {
                        Image(systemName: "checkmark.circle")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.moduleAccent)
                    .help("No change: still \(unit.text(previous.amount))")
                    .accessibilityLabel("No change for \(account.displayName)")
                } else {
                    Color.clear
                }
            }
            .frame(width: 20)
        }
        .padding(.vertical, 5)
    }
}
