import Combine
import Core
import CoreData
import SwiftUI

/// Holdings' Perks: what to use now, which is what the app icon's number
/// counts, then each card with its own, and what
/// this device says about them.
struct CardPerkSections: View {
    let snapshot: FinanceSnapshot
    let isEditable: Bool
    /// Holdings' count of changes in the store: what's used is another object,
    /// and nothing here observes it.
    let changes: Int
    let editCard: (SharedFinanceAccount) -> Void
    let addPerk: (SharedFinanceAccount) -> Void
    let addCard: () -> Void

    @AppStorage(CardPerkReminders.enabledKey) private var reminds = true
    @AppStorage(CardPerkReminders.badgeKey) private var showsBadge = true
    @AppStorage(CardPerkReminders.ownerKey) private var owner = ""

    var body: some View {
        let cards = snapshot.cards.filter { !$0.isArchived }
        let perks = cards.flatMap(\.sortedPerks)
        let due = CardPerkBook(household: snapshot.household, owner: owner).due()

        if cards.isEmpty {
            Section {
                Text("Perks belong to your credit cards. Add a card, then its credits and benefits, and how often each one resets.")
                    .foregroundStyle(.secondary)
                if isEditable { Button("Add a Card", systemImage: "plus", action: addCard) }
            }
        } else if perks.isEmpty {
            Section {
                Text("Add each card's credits and benefits with how often they reset. Each is on the app icon from the day it starts until you use it.")
                    .foregroundStyle(.secondary)
            }
        } else {
            total(perks, cards: cards)
        }

        if !due.isEmpty {
            Section {
                ForEach(due) { task in
                    if let perk = perks.first(where: { $0.plain.id == task.id }) {
                        CardPerkRow(perk: perk, isEditable: isEditable, showsCard: true, changes: changes)
                    } else {
                        LabeledContent {
                            Text("By \(task.dayText())")
                        } label: {
                            Text(task.title)
                            Text("One purchase on it, added to Spending")
                        }
                    }
                }
            } header: {
                HStack(spacing: 8) {
                    Text("Use now")
                    CountBadge(due.count)
                }
            } footer: {
                Text(showsBadge
                    ? "This is the number on the app icon. Each one leaves it once it’s used, or its time is up."
                    : "Each one leaves this list once it’s used, or its time is up.")
            }
        }

        ForEach(cards) { card in
            Section {
                if let use = card.cardUse(), let status = use.status() {
                    CardUseRow(goal: use.goal, status: status)
                }
                ForEach(card.sortedPerks) {
                    CardPerkRow(perk: $0, isEditable: isEditable, showsCard: false, changes: changes)
                }
                if isEditable {
                    Button("Add a Perk", systemImage: "plus") { addPerk(card) }
                }
            } header: {
                HStack {
                    OwnerBadge(owner: card.owner)
                    Text(card.displayName)
                    Spacer()
                    if isEditable {
                        Button("Edit Card") { editCard(card) }
                            .font(.subheadline)
                    }
                }
                .textCase(nil)
            }
        }

        if !cards.isEmpty {
            Section {
                Toggle("Remind me", isOn: $reminds)
                Toggle("Number on the app icon", isOn: $showsBadge)
                Picker("Whose cards", selection: $owner) {
                    Text("Everyone's").tag("")
                    ForEach(snapshot.owners.filter { $0.kind != .joint }) { Text($0.name).tag($0.name) }
                }
            } header: {
                Text("On this device")
            } footer: {
                Text("A perk counts on the app icon from the day it starts until it’s used. Reminders come shortly before one is lost. Joint cards always count.")
            }
            .onChange(of: [reminds.description, showsBadge.description, owner]) { CardPerkReminders.shared.changed() }
        }
    }

    private func total(_ perks: [SharedFinanceCardPerk], cards: [SharedFinanceAccount]) -> some View {
        let year = YearMonth(containing: .now).year
        let used = perks.reduce(0) { $0 + $1.plain.used(in: year) }
        let fees = cards.reduce(0) { $0 + $1.annualFee }
        return Section {
            LabeledContent("Used in \(String(year))", value: FinanceFormat.money(used))
            if fees > 0 { LabeledContent("Annual fees", value: FinanceFormat.money(fees)) }
        }
        .monospacedDigit()
    }
}

/// "Use the card", ticked by its own transactions.
private struct CardUseRow: View {
    let goal: Int
    let status: CardUse.Status

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: status.isDone ? "checkmark.circle.fill" : "creditcard")
                .foregroundStyle(status.isDone ? .moduleGood : .moduleQuiet)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Use the card")
                Text(status.isDone ? "Done for now" : "One purchase by \(status.lastDay.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text("\(status.count) of \(goal) this year")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// A perk with its tick, which uses all that's left of it. Tapping the rest
/// opens it.
private struct CardPerkRow: View {
    @ObservedObject var perk: SharedFinanceCardPerk
    let isEditable: Bool
    let showsCard: Bool
    let changes: Int

    @Environment(\.managedObjectContext) private var context

    var body: some View {
        if !perk.isGone {
            let plain = perk.plain
            let status = plain.status()
            NavigationLink {
                CardPerkDetailView(perk: perk)
            } label: {
                HStack(spacing: 12) {
                    Button {
                        if status.isDone { perk.undoUse() } else { perk.use() }
                        try? context.saveIfNeeded()
                    } label: {
                        Image(systemName: status.isDone ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(status.isDone ? .moduleGood : .moduleQuiet)
                            .frame(width: 28, height: 36)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .disabled(!isEditable || status.hasEnded)
                    .accessibilityLabel(status.isDone ? "\(plain.name), used" : "Mark \(plain.name) used")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plain.name).lineLimit(2)
                        Text(showsCard ? plain.card : plain.terms)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        if plain.value > 0, !status.isDone {
                            Text("\(FinanceFormat.editableMoney(plain.value - status.used)) left").monospacedDigit()
                        }
                        Text(plain.timing(status))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

extension CardPerk {
    /// "$10 · Every month".
    var terms: String {
        (value > 0 ? [FinanceFormat.editableMoney(value)] : []).appending(frequency.displayName).joined(separator: " · ")
    }

    /// "By Jan 31", "Back Feb 1", "Used", "Ended".
    func timing(_ status: Status) -> String {
        if status.hasEnded { return "Ended" }
        guard status.isDone else { return status.lastDay == nil ? "Any time" : "By \(status.lastDayText())" }
        guard let returns = status.returns else { return "Used" }
        let isFar = YearMonth(containing: returns).year > YearMonth(containing: .now).year
        return "Back \(returns.formatted(isFar ? .dateTime.month(.abbreviated).year() : .dateTime.month(.abbreviated).day()))"
    }
}

private extension [String] {
    func appending(_ text: String) -> [String] { self + [text] }
}

extension FinanceFormat {
    /// "$10", "$12.95": a credit is often an odd amount, and never rounded.
    static func editableMoney(_ value: Double) -> String {
        value == value.rounded() ? money(value) : cents(value)
    }
}

/// One perk: what's left of it, using part of it, and every time it was used.
struct CardPerkDetailView: View {
    @ObservedObject var perk: SharedFinanceCardPerk

    @Environment(\.managedObjectContext) private var context
    @Environment(\.financePersistentContainer) private var container
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var partText = ""
    @State private var changes = 0

    var body: some View {
        let _ = changes
        if perk.isGone {
            ContentUnavailableView("This perk was deleted", systemImage: "creditcard")
        } else {
            content
        }
    }

    private var content: some View {
        let isEditable = canEdit(perk, in: container)
        let plain = perk.plain
        let status = plain.status()
        let part = FinanceInput.parse(partText) ?? 0
        return ModuleList {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(perk.card?.displayName ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(status.isDone ? "Used" : plain.value > 0 ? "\(FinanceFormat.editableMoney(plain.value - status.used)) left" : "Not used yet")
                        .financeFigure()
                    Text([plain.terms, plain.timing(status)].joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            if isEditable, !status.hasEnded {
                Section {
                    Button(status.isDone ? "Mark as Not Used" : "Mark as Used", systemImage: status.isDone ? "arrow.uturn.backward" : "checkmark") {
                        if status.isDone { perk.undoUse() } else { perk.use() }
                        save()
                    }
                    if plain.value > 0, !status.isDone {
                        HStack {
                            TextField("Used part of it", text: $partText, prompt: Text("Used part of it"))
                                .labelsHidden()
                                .keyboardType(.decimalPad)
                            Button("Add") {
                                perk.use(min(part, plain.value - status.used))
                                partText = ""
                                save()
                            }
                            .buttonStyle(.borderless)
                            .disabled(part <= 0)
                        }
                    }
                }
            }
            if !perk.notes.isEmpty {
                Section("Notes") { Text(perk.notes).textSelection(.enabled) }
            }
            if !perk.sortedUses.isEmpty {
                Section("Used") {
                    ForEach(perk.sortedUses) { use in
                        LabeledContent(
                            FinanceCalendar.date(fromDayString: use.usedOn)?.formatted(.dateTime.month(.abbreviated).day().year()) ?? use.usedOn,
                            value: use.amount > 0 ? FinanceFormat.editableMoney(use.amount) : "Used"
                        )
                        .monospacedDigit()
                        .swipeActions { if isEditable { delete(use).tint(.red) } }
                        .contextMenu { if isEditable { delete(use) } }
                    }
                }
            }
            if isEditable {
                Section {
                    Button("Delete Perk", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                        .foregroundStyle(.moduleBad)
                }
            }
        }
        .readableWidthInSidebar()
        .navigationTitle(plain.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isEditable {
                BarItem { Button("Edit") { editing = true } }
            }
        }
        .sheet(isPresented: $editing) { CardPerkEditorView(perk: perk, card: perk.card) }
        .confirmationDialog("Delete \(plain.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Perk", role: .destructive) {
                dismiss()
                context.delete(perk)
                save()
            }
        } message: {
            Text("Its history will be deleted too.")
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: .NSManagedObjectContextObjectsDidChange, object: context)
                .throttle(for: .milliseconds(250), scheduler: DispatchQueue.main, latest: true)
        ) { _ in
            changes &+= 1
        }
    }

    private func delete(_ use: SharedFinancePerkUse) -> some View {
        Button("Delete", systemImage: "trash") {
            context.delete(use)
            save()
        }
    }

    private func save() { try? context.saveIfNeeded() }
}

/// Adds a perk to a card, or edits one when handed it.
struct CardPerkEditorView: View {
    let perk: SharedFinanceCardPerk?
    /// Already picked, from a card's own page.
    let card: SharedFinanceAccount?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.financePersistentContainer) private var container
    var data = FinanceFetches()

    @State private var name = ""
    @State private var picked: SharedFinanceAccount?
    @State private var valueText = ""
    @State private var frequency = PerkFrequency.monthly
    @State private var reset = PerkReset.calendar
    @State private var ends = false
    @State private var endsOn = Date.now
    @State private var notes = ""
    @State private var loaded = false

    /// What these cards usually come with, and how often. No bank's own names
    /// or amounts, which change every year.
    private static let common: [(name: String, frequency: PerkFrequency)] = [
        ("Dining credit", .monthly), ("Ride credit", .monthly), ("Streaming credit", .monthly),
        ("Hotel credit", .twiceAYear), ("Travel credit", .yearly), ("Airline fee credit", .yearly),
        ("Free night", .yearly), ("Airport security", .everyFourYears),
    ]

    private var target: SharedFinanceAccount? { perk?.card ?? picked }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && target.map { !$0.isDeleted && canEdit($0, in: container) } ?? false
    }

    var body: some View {
        let cards = data.snapshot.cards.filter { !$0.isArchived }
        SheetStack {
            ModuleForm {
                Section {
                    TextField("Name", text: $name, prompt: Text("Name, like Dining credit"))
                        .textInputAutocapitalization(.sentences)
                    if perk == nil {
                        Picker("Card", selection: $picked) {
                            ForEach(cards) { Text($0.displayName).tag(SharedFinanceAccount?.some($0)) }
                        }
                    }
                    LabeledContent("Worth each time") {
                        TextField("Worth each time", text: $valueText, prompt: Text("Optional"))
                            .labelsHidden()
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
                if perk == nil, name.isEmpty {
                    Section("Common ones") {
                        ChipRow {
                            ForEach(Self.common, id: \.name) { option in
                                FinanceChip(title: option.name, detail: "", isSelected: false) {
                                    name = option.name
                                    frequency = option.frequency
                                }
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
                Section {
                    Picker("How often", selection: $frequency) {
                        ForEach(PerkFrequency.allCases) { Text($0.displayName).tag($0) }
                    }
                    if frequency.months != nil {
                        Picker("Resets by", selection: $reset) {
                            ForEach(PerkReset.allCases) { Text($0.displayName).tag($0) }
                        }
                    }
                    Toggle("Has a last day", isOn: $ends)
                    if ends { DatePicker("Last day", selection: $endsOn, displayedComponents: .date) }
                } footer: {
                    Text(footer)
                }
                Section("Notes") {
                    TextField("Notes", text: $notes, prompt: Text("Optional"), axis: .vertical)
                        .labelsHidden()
                        .lineLimit(2...6)
                }
            }
            .navigationTitle(perk == nil ? "New Perk" : "Edit Perk")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(perk == nil ? "Add" : "Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear { load(cards) }
        }
        .interactiveDismissDisabled()
    }

    private var footer: String {
        switch frequency {
        case .everyFourYears: return "Four years from the day you use it."
        case .once: return "Once used, it's done."
        default: break
        }
        let renewal = target.flatMap { CardRenewal($0.renewsOn) }
        if reset == .cardYear, renewal == nil {
            return "This card has no renewal date yet, so it resets by the calendar. Set one with Edit Card."
        }
        let period = PerkPeriod.containing(.now, months: frequency.months ?? 12, reset: reset, renewal: renewal)
        return "Resets next on \(period.end.formatted(.dateTime.month(.wide).day().year()))."
    }

    private func load(_ cards: [SharedFinanceAccount]) {
        guard !loaded else { return }
        loaded = true
        picked = card ?? cards.first
        guard let perk else { return }
        name = perk.name
        valueText = perk.value > 0 ? FinanceFormat.editable(perk.value) : ""
        frequency = perk.frequency
        reset = perk.reset
        ends = !perk.endsOn.isEmpty
        endsOn = FinanceCalendar.date(fromDayString: perk.endsOn) ?? .now
        notes = perk.notes
    }

    private func save() {
        // Deleted by a partner while this was open: there's nothing to save to.
        if let perk, perk.isGone { return dismiss() }
        guard let target else { return }
        let saved = perk ?? SharedFinanceCardPerk(name: "", card: target)
        saved.name = name.trimmingCharacters(in: .whitespaces)
        saved.value = max(FinanceInput.parse(valueText) ?? 0, 0)
        saved.frequency = frequency
        saved.reset = reset
        saved.endsOn = ends ? FinanceCalendar.dayString(endsOn) : ""
        saved.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        try? context.saveIfNeeded()
        dismiss()
        Task { await CardPerkReminders.shared.askForPermission() }
    }
}
