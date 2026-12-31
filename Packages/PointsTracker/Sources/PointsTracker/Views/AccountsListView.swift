import Core
import CoreData
import SwiftUI

struct AccountsListView: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.pointsPersistentContainer) private var container

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedPointsAccount.createdAt, ascending: true)])
    private var accountResults: FetchedResults<SharedPointsAccount>
    private var accounts: [SharedPointsAccount] { Array(accountResults) }

    @AppStorage("points.grouping") private var groupingRaw = PointsGrouping.owner.rawValue
    @State private var showingAdd = false
    @State private var opened: SharedPointsAccount?
    @State private var updating: SharedPointsAccount?
    @Environment(\.moduleLayout) private var layout

    private var grouping: PointsGrouping { PointsGrouping(rawValue: groupingRaw) ?? .owner }
    private var sections: [PointsSection] { PointsSummary.sections(accounts, by: grouping) }
    /// Only those this person can update; a view-only partner has nothing to do.
    private var due: [SharedPointsAccount] {
        PointsMonthCheck.due(accounts).filter { canEdit($0, in: container) }
    }
    private var expiring: [SharedPointsAccount] { PointsSummary.expiringSoon(accounts) }

    var body: some View {
        NavigationStack {
            Group {
                if accounts.isEmpty {
                    ContentUnavailableView {
                        Label("No accounts", systemImage: "star.circle")
                    } description: {
                        Text("Add a credit card, hotel or airline programme to keep its balance in one place.")
                    } actions: {
                        Button("Add Account") { showingAdd = true }
                            .primaryActionStyle(tint: PointsTrackerModule.accent.color)
                    }
                    .scrollsForRefresh()
                } else if layout == .sidebar {
                    MacAccountsView(accounts: accounts, due: Set(due.map(\.objectID)), confirm: confirm, update: { updating = $0 }) { opened = $0 }
                } else {
                    List {
                        Section {
                            Picker("Group by", selection: $groupingRaw) {
                                ForEach(PointsGrouping.allCases) { option in
                                    Text(option.displayName).tag(option.rawValue)
                                }
                            }
                            .pickerStyle(.segmented)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                        }

                        if !due.isEmpty {
                            Section {
                                ForEach(due) { account in
                                    DueAccountRow(account: account, confirm: { confirm(account) }) { updating = account }
                                }
                            } header: {
                                Text("Not updated this month")
                            } footer: {
                                Text("Tap one to enter its balance, or Same if it hasn't changed.")
                            }
                        }

                        if !expiring.isEmpty {
                            Section("Expiring soon") {
                                ForEach(expiring) { account in
                                    row(for: account, showsOwner: true)
                                }
                            }
                        }

                        ForEach(sections) { section in
                            Section {
                                ForEach(section.accounts) { account in
                                    row(for: account, showsOwner: grouping == .kind)
                                }
                                .onDelete { delete(section.accounts, at: $0) }
                            } header: {
                                HStack {
                                    PointsSectionTitle(section: section)
                                    Spacer()
                                    Text(section.total.summary)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                }
            }
            .refreshesFromCloud()
            .navigationTitle("Points")
            .navigationDestination(item: $opened) { account in
                AccountDetailView(account: account)
            }
            .debugOpensFirstItem { opened = accounts.first }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Account")
                }
                ToolbarItem(placement: layout.secondaryToolbarPlacement) {
                    ShareHouseholdButton()
                }
            }
            .sheet(isPresented: $showingAdd) {
                AccountEditorView(account: nil)
            }
            .sheet(item: $updating) { UpdateBalanceView(account: $0) }
        }
    }

    private func confirm(_ account: SharedPointsAccount) {
        withAnimation { account.confirmBalance() }
        try? context.saveIfNeeded()
    }

    private func row(for account: SharedPointsAccount, showsOwner: Bool) -> some View {
        NavigationLink {
            AccountDetailView(account: account)
        } label: {
            AccountRow(account: account, showsOwner: showsOwner)
        }
    }

    private func delete(_ source: [SharedPointsAccount], at offsets: IndexSet) {
        // A view-only participant's swipe is dropped rather than hidden —
        // `onDelete` offers the gesture to every row alike.
        for index in offsets where canEdit(source[index], in: container) {
            context.delete(source[index])
        }
        try? context.saveIfNeeded()
    }
}

/// An account not looked at yet this month: a tap enters its new balance, the
/// button says it's still the same.
struct DueAccountRow: View {
    @ObservedObject var account: SharedPointsAccount
    let confirm: () -> Void
    let update: () -> Void

    var body: some View {
        // Deleted by a partner while on screen: reading it would crash.
        if !account.isDeleted, account.managedObjectContext != nil {
            let name = account.displayName.isEmpty ? "Untitled" : account.displayName
            HStack(spacing: 12) {
                Button(action: update) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                        Text("\(account.balance.formatted()) \(account.kind.unit.abbreviation) · \(account.balanceUpdatedAt.formatted(.dateTime.day().month(.abbreviated)))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Enters a new balance")

                Button("Same", action: confirm)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(PointsTrackerModule.accent.color)
                    .accessibilityLabel("\(name) is unchanged")
            }
        }
    }
}

/// A section's title, with its kind's icon in its colour when it's one kind.
struct PointsSectionTitle: View {
    let section: PointsSection

    var body: some View {
        if let kind = section.kind {
            Label {
                Text(section.title)
            } icon: {
                Image(systemName: kind.symbolName)
                    .foregroundStyle(kind.color)
            }
        } else {
            Text(section.title)
        }
    }
}

struct AccountRow: View {
    @ObservedObject var account: SharedPointsAccount
    let showsOwner: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: account.kind.symbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(account.kind.color, in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(account.displayName.isEmpty ? "Untitled" : account.displayName)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(account.balance.formatted())
                    .fontWeight(.semibold)
                    .monospacedDigit()
                Text(account.kind.unit.abbreviation)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var detail: String {
        var parts: [String] = []
        if showsOwner { parts.append(account.owner?.name ?? PointsSummary.unassigned) }
        if !account.program.isEmpty, account.program != account.displayName { parts.append(account.program) }
        if !account.status.isEmpty { parts.append(account.status) }
        if let expiresAt = account.expiresAt, account.expiresSoon() {
            parts.append("\(expiresAt < .now ? "expired" : "expires") \(expiresAt.formatted(.dateTime.month(.abbreviated).day()))")
        }
        return parts.joined(separator: " · ")
    }
}
