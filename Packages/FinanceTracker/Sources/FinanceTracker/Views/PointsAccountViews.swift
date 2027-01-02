import Combine
import Core
import CoreData
import SwiftUI

/// One points account: its balance, member number, and every month it was
/// entered in.
struct PointsAccountDetailView: View {
    @ObservedObject var account: SharedFinancePointsAccount

    @Environment(\.managedObjectContext) private var context
    @Environment(\.financePersistentContainer) private var container
    @Environment(\.dismiss) private var dismiss

    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var copied = false
    /// Bumped on every change in the store: a month's balance is another
    /// object, and changing one redraws nothing that observes the account.
    @State private var changes = 0

    var body: some View {
        let _ = changes
        if account.isGone {
            ContentUnavailableView("This account was deleted", systemImage: "star.slash")
        } else {
            content
        }
    }

    private var content: some View {
        let isEditable = canEdit(account, in: container)
        let history = account.history
        let unit = account.kind.unit
        return ModuleList {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        OwnerBadge(owner: account.owner)
                        Text([account.owner?.name ?? "No one", account.kind.displayName].joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(history.first.map { unit.text($0.amount) } ?? "No balance yet")
                        .financeFigure()
                    if let latest = history.first {
                        HStack(spacing: 4) {
                            Text(latest.period.title)
                                .foregroundStyle(.secondary)
                            if let change = latest.change {
                                Text("·").foregroundStyle(.secondary)
                                PointsChangeText(change: change)
                            }
                        }
                        .font(.subheadline)
                    }
                }
                .padding(.vertical, 4)
            } footer: {
                Text("Balances are entered with the month, under Months.")
            }

            details

            if !history.isEmpty {
                Section("By month") {
                    ForEach(history) { figure in
                        HStack {
                            Text(figure.period.title)
                            Spacer()
                            if let change = figure.change {
                                PointsChangeText(change: change)
                                    .font(.caption)
                            }
                            Text(unit.text(figure.amount))
                                .monospacedDigit()
                                .frame(minWidth: 96, alignment: .trailing)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            if !account.notes.isEmpty {
                Section("Notes") {
                    Text(account.notes)
                        .textSelection(.enabled)
                }
            }

            if isEditable {
                Section {
                    Button(account.isArchived ? "Unarchive" : "Archive", systemImage: "archivebox") {
                        account.isArchived.toggle()
                        save()
                    }
                    Button("Delete Account", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                        .foregroundStyle(.moduleBad)
                } footer: {
                    Text("An archived account keeps its history and is left out of new months.")
                }
            }
        }
        .readableWidthInSidebar()
        .navigationTitle(account.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isEditable {
                BarItem {
                    Button("Edit") { editing = true }
                }
            }
        }
        .sheet(isPresented: $editing) { PointsAccountEditorView(account: account) }
        .confirmationDialog("Delete \(account.displayName)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Account", role: .destructive) {
                dismiss()
                context.delete(account)
                save()
            }
        } message: {
            Text(SharedFinancePointsAccount.deleteMessage)
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: .NSManagedObjectContextObjectsDidChange, object: context)
                .throttle(for: .milliseconds(250), scheduler: DispatchQueue.main, latest: true)
        ) { _ in
            changes &+= 1
        }
    }

    @ViewBuilder
    private var details: some View {
        let hasStatus = account.kind != .creditCard && !account.status.isEmpty
        if !account.memberNumber.isEmpty || !account.program.isEmpty || hasStatus || account.expiresAt != nil || account.isArchived {
            Section {
                if !account.program.isEmpty, account.program != account.displayName {
                    LabeledContent("Programme", value: account.program)
                }
                if !account.memberNumber.isEmpty {
                    Button(action: copyMemberNumber) {
                        LabeledContent("Member number") {
                            HStack(spacing: 6) {
                                Text(copied ? "Copied" : account.memberNumber)
                                    .monospaced()
                                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                    .imageScale(.small)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Copies the number")
                }
                if hasStatus {
                    LabeledContent("Status", value: account.status)
                }
                if let expiresAt = account.expiresAt {
                    LabeledContent("Expires") {
                        Text(expiresAt.formatted(.dateTime.month(.abbreviated).day().year()))
                            .foregroundStyle(account.expiresSoon() ? .moduleWarning : .moduleQuiet)
                    }
                }
                if account.isArchived {
                    Label("Archived", systemImage: "archivebox")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func copyMemberNumber() {
        UIPasteboard.general.string = account.memberNumber
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }

    private func save() {
        try? context.saveIfNeeded()
    }
}

extension SharedFinancePointsAccount {
    static let deleteMessage = "Its balance in every month will be deleted too. Archive it instead to keep them."
}

/// Adds a points account, or edits one when handed it.
struct PointsAccountEditorView: View {
    let account: SharedFinancePointsAccount?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.financePersistentContainer) private var container
    var data = FinanceFetches()

    @State private var name = ""
    @State private var program = ""
    @State private var kind = FinancePointsKind.creditCard
    @State private var owner: SharedFinanceOwner?
    @State private var balanceText = ""
    @State private var memberNumber = ""
    @State private var status = ""
    @State private var hasExpiry = false
    @State private var expiresAt = Date.now
    @State private var notes = ""
    @State private var isArchived = false
    @State private var loaded = false

    private var isNew: Bool { account == nil }

    private var canSave: Bool {
        !(name + program).trimmingCharacters(in: .whitespaces).isEmpty && canEdit(account, in: container)
    }

    var body: some View {
        let snapshot = data.snapshot
        let latest = snapshot.latestMonth
        SheetStack {
            ModuleForm {
                Section {
                    TextField("Name", text: $name, prompt: Text("Name, like Travel Card"))
                        .textInputAutocapitalization(.words)
                    TextField("Programme", text: $program, prompt: Text("Programme (optional)"))
                        .textInputAutocapitalization(.words)
                    Picker("Type", selection: $kind) {
                        ForEach(FinancePointsKind.allCases) { Text($0.displayName).tag($0) }
                    }
                    Picker("Whose", selection: $owner) {
                        Text("No one").tag(SharedFinanceOwner?.none)
                        ForEach(snapshot.owners) { person in
                            Text(person.name).tag(SharedFinanceOwner?.some(person))
                        }
                    }
                }

                Section {
                    LabeledContent(kind.unit == .miles ? "Miles" : "Points") {
                        TextField("Balance", text: $balanceText, prompt: Text("Not entered"))
                            .labelsHidden()
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text(latest.map { "\($0.title) balance" } ?? "Balance")
                } footer: {
                    if latest == nil {
                        Text("Starts \(YearMonth(containing: .now).title).")
                    } else if isNew {
                        Text(latest?.isClosed == true
                            ? "Leave it empty and the next month asks for it."
                            : "Leave it empty to enter it with the month.")
                    }
                }

                Section {
                    TextField("Member number", text: $memberNumber, prompt: Text("Member number (optional)"))
                        .autocorrectionDisabled()
                    if kind != .creditCard {
                        TextField("Status", text: $status, prompt: Text("Status, like Gold"))
                            .textInputAutocapitalization(.words)
                    }
                    Toggle("Points expire", isOn: $hasExpiry)
                    if hasExpiry {
                        DatePicker("Expires", selection: $expiresAt, displayedComponents: .date)
                    }
                }

                Section("Notes") {
                    TextField("Notes", text: $notes, prompt: Text("Optional"), axis: .vertical)
                        .labelsHidden()
                        .lineLimit(2...6)
                }

                if !isNew {
                    Section {
                        Toggle("Archived", isOn: $isArchived)
                    } footer: {
                        Text("Keeps its history; left out of new months.")
                    }
                }
            }
            .navigationTitle(isNew ? "New Points Account" : "Edit Points Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear { load(latest: latest) }
        }
        // A swipe down mid-form threw everything typed away.
        .interactiveDismissDisabled()
    }

    private func load(latest: SharedFinanceMonth?) {
        guard !loaded else { return }
        loaded = true
        guard let account else { return }
        name = account.name
        program = account.program
        kind = account.kind
        owner = account.owner
        balanceText = latest?.points(for: account)?.formatted() ?? ""
        memberNumber = account.memberNumber
        status = account.status
        hasExpiry = account.expiresAt != nil
        expiresAt = account.expiresAt ?? .now
        notes = account.notes
        isArchived = account.isArchived
    }

    private func save() {
        // Deleted by a partner while this was open: there's nothing to save to.
        if let account, account.isGone { return dismiss() }
        let household = account?.household ?? FinanceHouseholdResolver.forWriting(in: context, container: container)
        let target = account ?? SharedFinancePointsAccount(name: "", kind: kind, household: household)
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.program = program.trimmingCharacters(in: .whitespaces)
        target.kind = kind
        // Never across stores; see `AccountEditorView.save`.
        target.owner = owner?.household == household ? owner : nil
        target.memberNumber = memberNumber.trimmingCharacters(in: .whitespaces)
        target.status = kind == .creditCard ? "" : status.trimmingCharacters(in: .whitespaces)
        target.expiresAt = hasExpiry ? expiresAt : nil
        target.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        target.isArchived = isArchived
        // Only a changed figure counts as updated, as for any account.
        let typed = FinancePointsInput.parse(balanceText)
        let current = household.latestMonth?.points(for: target)
        MonthRollover.recordPoints(typed == current ? nil : typed, for: target, in: household)
        try? context.saveIfNeeded()
        dismiss()
    }
}
