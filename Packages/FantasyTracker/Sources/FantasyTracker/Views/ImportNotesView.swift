import Core
import CoreData
import SwiftUI

/// Import from Notes: paste the note, check what was read, then save it.
struct ImportNotesView: View {
    var imported: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.fantasyPersistentContainer) private var container

    @State private var text = ""
    @State private var notes: [FantasyNote.Season] = []
    @State private var plan: FantasyImportPlan?
    @State private var choices: [FantasyImportPlan.NameKey: FantasyImportPlan.Choice] = [:]
    @State private var selected: Set<Int> = []
    @State private var isChecking = false
    @State private var foundNothing = false

    private var desk: FantasyDesk { FantasyDesk(context: context, container: container) }

    var body: some View {
        SheetStack {
            Form {
                Section {
                    PlainTextEditor(text: $text, prompt: "Paste your league note", minHeight: 220, maxHeight: 420, accessibilityLabel: "League note")
                    PasteButton(payloadType: String.self) { pasted in
                        // Called off the main thread.
                        Task { @MainActor in text = pasted.joined(separator: "\n") }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if foundNothing { MoneyNote(text: "No seasons found. Each one needs a heading like \"Fantasy Football 2021\".") }
                        Text("Start each season with a heading like \"Fantasy Football 2021\", then its members as checkboxes and a table of weekly winners. You can check everything before it's saved.")
                    }
                }
            }
            .navigationTitle("Import from Notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Next", action: read)
                        .fontWeight(.semibold)
                        .disabled(SeasonDraft.name(text) == nil)
                }
            }
            .onChange(of: text) { foundNothing = false }
            .navigationDestination(isPresented: $isChecking) {
                if let plan { preview(plan) }
            }
            .interactiveDismissDisabled(!text.isEmpty)
        }
        .tint(FantasyTrackerModule.accent.color)
    }

    private func read() {
        notes = FantasyNote.parse(text)
        choices = [:]
        let plan = desk.plan(for: notes)
        self.plan = plan
        selected = plan.defaultSelection
        foundNothing = notes.isEmpty
        isChecking = !notes.isEmpty
    }

    // MARK: - Checking it

    private func preview(_ plan: FantasyImportPlan) -> some View {
        let years = Set(plan.seasons.filter { selected.contains($0.id) }.map(\.year))
        let links = plan.links.filter { !years.isDisjoint(with: $0.years) }
        return Form {
            Section("Seasons") {
                ForEach(plan.seasons) { season in
                    Toggle(isOn: isSelected(season)) { SeasonPreview(season: season) }
                }
            }
            if !links.isEmpty {
                Section {
                    ForEach(links) { LinkRow(link: $0, plan: plan, choose: choose) }
                } header: {
                    Text("Check these names")
                } footer: {
                    Text("These aren't written the same way everywhere. Change any that went to the wrong person.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Check It Over")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(selected.isEmpty ? "Import" : "Import \(counted(selected.count, "Season"))") {
                    withAnimation { _ = desk.importSeasons(plan, selected: selected) }
                    dismiss()
                    imported()
                }
                .fontWeight(.semibold)
                .disabled(selected.isEmpty)
            }
        }
    }

    private func isSelected(_ season: FantasyImportPlan.Season) -> Binding<Bool> {
        Binding { selected.contains(season.id) } set: {
            if $0 { selected.insert(season.id) } else { selected.remove(season.id) }
        }
    }

    private func choose(_ choice: FantasyImportPlan.Choice, for link: FantasyImportPlan.Link) {
        for key in link.keys { choices[key] = choice }
        plan = desk.plan(for: notes, choices: choices)
    }
}

private struct SeasonPreview: View {
    let season: FantasyImportPlan.Season

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(String(season.year))
                .fontWeight(.semibold)
                .monospacedDigit()
            Text(season.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let money {
                Text(money)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if season.isInApp {
                Text("Already here. Importing it again only adds what's missing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(season.notices, id: \.self) { MoneyNote(text: $0).font(.caption) }
        }
    }

    private var money: String? {
        let ledger = season.ledger
        let parts = [
            ledger.buyIn.map { "\(FantasyMoney.text($0)) buy-in" },
            ledger.weeklyPrize.map { "\(FantasyMoney.text($0)) a week" },
            ledger.draftDate.map { "Draft \($0.formatted(.dateTime.month(.abbreviated).day().hour().minute()))" },
        ].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private struct LinkRow: View {
    let link: FantasyImportPlan.Link
    let plan: FantasyImportPlan
    let choose: (FantasyImportPlan.Choice, FantasyImportPlan.Link) -> Void

    var body: some View {
        Picker(selection: selection) {
            ForEach(plan.people) { Text($0.isNew ? "\($0.name) (new)" : $0.name).tag($0.id) }
            Divider()
            Text("Someone New").tag(Self.someoneNew)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("\"\(link.written)\"")
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(link.isMissingFromMembers ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            }
        }
    }

    private static let someoneNew = "someone new"

    private var detail: String {
        let years = link.years.map(String.init).formatted(.list(type: .and))
        return link.isMissingFromMembers ? "\(years) · Won, but isn't in the member list" : years
    }

    private var selection: Binding<String> {
        Binding { link.personID } set: { id in
            guard id != link.personID else { return }
            choose(plan.person(id).map { .person(id: $0.id, name: $0.name) } ?? .someoneNew, link)
        }
    }
}
