import Core
import CoreData
import SwiftUI

/// One person's record, season by season, and where they're renamed or folded
/// in with somebody who turns out to be the same person.
struct PersonView: View {
    let personID: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.fantasyPersistentContainer) private var container

    private var fetch = FantasyFetch()
    @State private var isRenaming = false
    @State private var name = ""
    @State private var isMerging = false

    init(personID: String) { self.personID = personID }

    private var desk: FantasyDesk { FantasyDesk(context: context, container: container) }

    var body: some View {
        if let manager = fetch.managers.first(where: { $0.uri == personID }), let person = fetch.records.person(personID) {
            page(person, manager)
        } else {
            ContentUnavailableView("Not in the League", systemImage: "person")
        }
    }

    private func page(_ person: FantasyRecords.Person, _ manager: SharedFantasyManager) -> some View {
        List {
            Section {
                LabeledContent("Titles", value: person.titles.formatted())
                LabeledContent("Runner-up", value: person.runnerUps.formatted())
                LabeledContent("Weekly wins", value: person.weeklyWins.formatted())
                if let net = person.net {
                    LabeledContent("Won", value: FantasyMoney.text(person.winnings))
                    LabeledContent("Buy-ins", value: FantasyMoney.text(person.buyIns))
                    LabeledContent("Net", value: FantasyMoney.signed(net))
                }
            } footer: {
                if person.years.contains(where: { $0.won == nil }) {
                    Text("Seasons without known amounts aren't in the money.")
                }
            }
            Section("Seasons") {
                if person.years.isEmpty {
                    Text("No seasons yet")
                        .foregroundStyle(.secondary)
                }
                ForEach(person.years) { YearRow(year: $0) }
            }
            if !manager.aliases.isEmpty {
                Section {
                    Text(manager.aliases.formatted(.list(type: .and)))
                } header: {
                    Text("Also written as")
                } footer: {
                    Text("Import from Notes matches these to \(person.name).")
                }
            }
        }
        .readableWidthInSidebar()
        .navigationTitle(person.name)
        .toolbar {
            if desk.isEditable(manager) {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Rename", systemImage: "pencil") {
                            name = manager.name
                            isRenaming = true
                        }
                        if !others(than: manager).isEmpty {
                            Button("Same Person As…", systemImage: "person.2") { isMerging = true }
                        }
                        // Not for anyone who's played: they're part of those
                        // years' results.
                        if !manager.hasPlayed {
                            Button("Delete Person", systemImage: "trash", role: .destructive) {
                                dismiss()
                                desk.delete(manager)
                            }
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                    .help("More")
                }
            }
        }
        .textPrompt("Rename", isPresented: $isRenaming, text: $name, prompt: "Name", actionTitle: "Save") {
            desk.rename(manager, to: name)
        }
        .sheet(isPresented: $isMerging) {
            MergeView(manager: manager, others: others(than: manager))
        }
    }

    private func others(than manager: SharedFantasyManager) -> [SharedFantasyManager] {
        fetch.managers.filter { $0 != manager && $0.league == manager.league }
    }
}

private struct YearRow: View {
    let year: FantasyRecords.Year

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(String(year.year))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                    if year.isChampion {
                        Image(systemName: "trophy.fill")
                            .imageScale(.small)
                            .foregroundStyle(FantasyTrackerModule.accent.color)
                            .accessibilityHidden(true)
                    }
                }
                Text(year.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let won = year.won, let net = year.net {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(FantasyMoney.signed(net))
                        .fontWeight(.semibold)
                    Text("Won \(FantasyMoney.text(won))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .monospacedDigit()
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Same Person As…: picks who else this is, and says what that does first.
private struct MergeView: View {
    let manager: SharedFantasyManager
    let others: [SharedFantasyManager]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.fantasyPersistentContainer) private var container
    @State private var picked: SharedFantasyManager?

    var body: some View {
        let name = SeasonLedger.name(manager)
        let pickedName = SeasonLedger.name(picked)
        SheetStack {
            Form {
                Section {
                    ForEach(others.filter { !$0.isGone }) { other in
                        Button {
                            picked = other
                        } label: {
                            Text(SeasonLedger.name(other))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                } footer: {
                    Text("Pick who else \(name) is written as. Their seasons and wins move to \(name).")
                }
            }
            .navigationTitle("Same Person As")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .confirmationDialog(
                "Is \(pickedName) the same person as \(name)?",
                isPresented: Binding { picked != nil } set: { if !$0 { picked = nil } },
                titleVisibility: .visible,
                presenting: picked
            ) { other in
                Button("Merge into \(name)") {
                    FantasyDesk(context: context, container: container).merge(other, into: manager)
                    dismiss()
                }
            } message: { other in
                Text(message(other))
            }
        }
        .tint(FantasyTrackerModule.accent.color)
    }

    private func message(_ other: SharedFantasyManager) -> String {
        let both = FantasyDesk(context: context, container: container).sharedYears(manager, other)
        let warning = both.isEmpty ? "" : "They're both in \(both.map(String.init).formatted(.list(type: .and))). "
        return "\(warning)This can't be undone."
    }
}
