import Core
import CoreData
import SwiftUI

/// Who won a week, or a final. A second person is a tie.
struct WinnerPicker: View {
    let season: SharedFantasySeason
    let slot: FantasySlot

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.fantasyPersistentContainer) private var container
    @State private var picked: Set<String>
    private let original: Set<String>
    private let people: [(id: String, name: String)]

    init(season: SharedFantasySeason, slot: FantasySlot) {
        self.season = season
        self.slot = slot
        let ledger = season.isGone ? SeasonLedger(year: 0, members: []) : SeasonLedger(season)
        let awards = ledger.awards(for: slot)
        original = Set(awards.map(\.personID))
        _picked = State(initialValue: original)
        let members = ledger.members.map { (id: $0.id, name: $0.name) }
        // Somebody can have won without being down as a member, and has to be
        // here to be taken off again.
        people = members + awards.filter { award in !members.contains { $0.id == award.personID } }.map { ($0.personID, $0.name) }
    }

    var body: some View {
        SheetStack {
            Form {
                Section {
                    ForEach(people, id: \.id) { person in
                        let isPicked = picked.contains(person.id)
                        Button {
                            if isPicked { picked.remove(person.id) } else { picked.insert(person.id) }
                        } label: {
                            HStack {
                                Text(person.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if isPicked {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(FantasyTrackerModule.accent.color)
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isPicked ? .isSelected : [])
                    }
                    if people.isEmpty {
                        Text("Add members in Edit Season first.")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text(footer)
                }
            }
            .navigationTitle(slot.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .fontWeight(.semibold)
                }
            }
            .interactiveDismissDisabled(picked != original)
        }
        .tint(FantasyTrackerModule.accent.color)
        .presentationDetents([.medium, .large])
    }

    private var footer: String {
        picked.count > 1 ? "A tie: they split the prize." : "Pick more than one for a tie."
    }

    private func save() {
        if picked != original {
            withAnimation { FantasyDesk(context: context, container: container).setWinners(picked, of: slot, in: season) }
        }
        dismiss()
    }
}
