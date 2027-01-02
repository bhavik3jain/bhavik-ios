import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// Starts a season or edits one. Everything typed is a draft until Save, new
/// people included.
struct SeasonEditorView: View {
    /// nil for a new one.
    let season: SharedFantasySeason?
    var saved: (SharedFantasySeason) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.fantasyPersistentContainer) private var container

    private var fetch = FantasyFetch()
    @State private var draft: SeasonDraft
    @State private var original: SeasonDraft
    @State private var isNamingSomeone = false
    @State private var newName = ""
    @State private var isConfirmingDelete = false
    /// Those who won something this season, who can't be taken out of it.
    private let winners: Set<String>
    private let lastWeekWon: Int

    init(season: SharedFantasySeason?, last: SeasonLedger?, saved: @escaping (SharedFantasySeason) -> Void = { _ in }) {
        self.season = season
        self.saved = saved
        let ledger = season.flatMap { $0.isGone ? nil : SeasonLedger($0) }
        let draft = ledger.map { SeasonDraft.editing($0) } ?? SeasonDraft.new(after: last)
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
        winners = Set(ledger?.awards.map(\.personID) ?? [])
        lastWeekWon = ledger?.awards.compactMap(\.slot.week).max() ?? 1
    }

    private var desk: FantasyDesk { FantasyDesk(context: context, container: container) }

    private var takenYears: Set<Int> {
        Set(fetch.seasons.filter { $0 != season }.map { Int($0.year) })
    }

    /// Everyone in the league, to pick from. For a new season that's every
    /// league: whoever isn't in the one it goes into is added to it by name.
    private var people: [(id: String, name: String)] {
        fetch.managers.filter { season == nil || $0.league == season?.league }.map { ($0.uri, SeasonLedger.name($0)) }
    }

    var body: some View {
        let problem = draft.problem(takenYears: takenYears)
        SheetStack {
            ModuleForm {
                Section {
                    Stepper("Year: \(String(draft.year))", value: $draft.year, in: SeasonDraft.years)
                    Stepper("Weeks: \(draft.weekCount)", value: $draft.weekCount, in: max(lastWeekWon, 1)...max(lastWeekWon, SeasonDraft.weekCounts.upperBound))
                } footer: {
                    if case .yearTaken = problem { MoneyNote(text: problem?.message ?? "") }
                }

                Section {
                    amountField("Buy-in", $draft.buyIn, prompt: "Not known")
                    amountField("Weekly prize", $draft.weeklyPrize, prompt: "Not known")
                    amountField("Runner-up", $draft.runnerUpPrize, prompt: "None")
                } header: {
                    Text("Money")
                } footer: {
                    if case .unreadableAmount = problem {
                        MoneyNote(text: problem?.message ?? "")
                    } else {
                        moneyFooter
                    }
                }

                membersSection

                Section("Draft") {
                    Toggle("Draft date", isOn: $draft.hasDraft.animation())
                    if draft.hasDraft {
                        DatePicker("Date", selection: $draft.draftDate)
                    }
                    TextField("How the order is decided", text: $draft.orderNote, axis: .vertical)
                        .lineLimit(1...4)
                    TextField("League link", text: $draft.link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("Notes") {
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(3...10)
                }

                if season != nil {
                    Section {
                        Button("Delete Season", role: .destructive) { isConfirmingDelete = true }
                    }
                }
            }
            .navigationTitle(season == nil ? "New Season" : "Edit Season")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(season == nil ? "Add" : "Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(problem != nil)
                }
            }
            .textPrompt("New Person", isPresented: $isNamingSomeone, text: $newName, prompt: "Name") {
                draft.add(newName, among: people)
            }
            .confirmationDialog("Delete the \(String(original.year)) season?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete Season", role: .destructive, action: delete)
            } message: {
                Text("Its winners and payments go too. The people stay.")
            }
            // A swipe down would throw away what was typed without a word.
            .interactiveDismissDisabled(draft != original)
        }
        .moduleTint()
    }

    private func amountField(_ title: String, _ text: Binding<String>, prompt: String) -> some View {
        LabeledContent(title) {
            TextField(title, text: text, prompt: Text(prompt))
                .labelsHidden()
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder
    private var moneyFooter: some View {
        let preview = draft.preview()
        if let share = preview.championShare, share < 0, let note = preview.moneyNote {
            MoneyNote(text: note)
        } else if let share = preview.championShare, let pot = preview.pot {
            Text("The pot is \(FantasyMoney.text(pot)) and the champion gets \(FantasyMoney.text(share)).")
        } else {
            Text("Leave an amount blank if nobody knows it.")
        }
    }

    // MARK: - Members

    private var membersSection: some View {
        Section {
            ForEach(draft.members) { member in
                HStack {
                    Text(member.name)
                    Spacer()
                    Picker("Draft position for \(member.name)", selection: position(of: member)) {
                        Text("No pick").tag(Int?.none)
                        ForEach(1...max(draft.members.count, member.position ?? 1), id: \.self) { number in
                            Text("Pick \(number)").tag(Int?.some(number))
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Button {
                        withAnimation { draft.remove(member.id) }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(winners.contains(member.id) ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.moduleBad))
                    }
                    .buttonStyle(.borderless)
                    .disabled(winners.contains(member.id))
                    .accessibilityLabel("Remove \(member.name)")
                    .help(winners.contains(member.id) ? "Won something this season" : "Remove")
                }
            }
            Menu("Add Someone") {
                ForEach(people.filter { person in !draft.members.contains { $0.id == person.id } }, id: \.id) { person in
                    Button(person.name) { withAnimation { draft.add(person.name, among: people) } }
                }
                Divider()
                Button("New Person…") {
                    newName = ""
                    isNamingSomeone = true
                }
            }
        } header: {
            HStack {
                Text("Members")
                Spacer()
                Text("\(draft.members.count)")
                    .headerDetail()
                    .monospacedDigit()
            }
        } footer: {
            if !winners.isEmpty { Text("Anyone who's won something this season stays in it.") }
        }
    }

    private func position(of member: SeasonDraft.Member) -> Binding<Int?> {
        Binding { draft.members.first { $0.id == member.id }?.position } set: { draft.setPosition($0, for: member.id) }
    }

    // MARK: - Saving

    private func save() {
        withAnimation {
            if let season {
                desk.apply(draft, over: original, to: season)
            } else {
                saved(desk.addSeason(draft))
            }
        }
        dismiss()
    }

    private func delete() {
        dismiss()
        if let season { withAnimation { desk.delete(season) } }
    }
}
