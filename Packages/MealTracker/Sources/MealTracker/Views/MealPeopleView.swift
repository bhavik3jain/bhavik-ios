import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// The household: who can be picked when someone's having something different.
struct MealPeopleView: View {
    let today: MealDay

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container

    private var fetch = MealFetch()
    @State private var renaming: MealPerson?
    @State private var asksForName = false
    @State private var name = ""
    @State private var removing: MealPerson?
    @State private var isRemoving = false

    init(today: MealDay) {
        self.today = today
    }

    private var desk: MealDesk { MealDesk(context: context, container: container) }

    var body: some View {
        let shelf = fetch.shelf
        let canAdd = shelf.canAdd(in: container)
        // Usually one: the planner new meals go into. Someone shared with who
        // had a plan of their own has that one's people as well.
        let household = shelf.choosable(in: container)
        let others = shelf.roster.people.filter { person in !household.contains { $0.id == person.id } }
        SheetStack {
            List {
                if !household.isEmpty {
                    Section {
                        ForEach(household) { row($0, isEditable: shelf.canEdit($0.id, in: container)) }
                            .onMove { source, destination in
                                desk.reorder(household.compactMap(shelf.person), from: source, to: destination)
                            }
                            .moveDisabled(!household.allSatisfy { shelf.canEdit($0.id, in: container) })
                    } footer: {
                        Text("Anyone who isn't having what the others are can be picked by name in a meal.")
                    }
                }
                if !others.isEmpty {
                    Section(household.isEmpty ? "" : "From Another Plan") {
                        ForEach(others) { row($0, isEditable: shelf.canEdit($0.id, in: container)) }
                    }
                }
            }
            .overlay {
                if shelf.roster.people.isEmpty {
                    ContentUnavailableView {
                        Label("No people", systemImage: "person.2")
                    } description: {
                        Text("Add everyone you plan for, then anyone can have something different.")
                    } actions: {
                        if canAdd {
                            Button("Add Person") { startNaming(nil) }
                                .primaryActionStyle(tint: MealTrackerModule.accent.color)
                        }
                    }
                }
            }
            .navigationTitle("People")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                if canAdd {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if household.count > 1 { EditButton() }
                        Button("Add Person", systemImage: "person.badge.plus") { startNaming(nil) }
                    }
                }
            }
            .textPrompt(
                renaming == nil ? "Add Person" : "Rename",
                isPresented: $asksForName,
                text: $name,
                prompt: "Name",
                actionTitle: renaming == nil ? "Add" : "Save"
            ) {
                withAnimation {
                    if let renaming {
                        shelf.person(renaming).map { desk.rename($0, to: name) }
                    } else {
                        desk.addPerson(name)
                    }
                }
            }
            .confirmationDialog(
                "Remove \(removing?.name ?? "")?",
                isPresented: $isRemoving,
                titleVisibility: .visible,
                presenting: removing
            ) { person in
                Button("Remove", role: .destructive) {
                    withAnimation { shelf.person(person).map { desk.remove($0, today: today) } }
                }
            } message: { _ in
                Text("What they had stays in Past Weeks. Meals planned only for them from today on are taken off.")
            }
        }
        .tint(MealTrackerModule.accent.color)
    }

    private func row(_ person: MealPerson, isEditable: Bool) -> some View {
        Button { startNaming(person) } label: {
            Text(person.name)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isEditable)
        .accessibilityHint(isEditable ? "Renames them" : "")
        // Tinted by hand: `role: .destructive` takes the row out before
        // anyone has confirmed.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if isEditable {
                Button("Remove", systemImage: "trash") { startRemoving(person) }
                    .tint(.red)
            }
        }
        .contextMenu {
            if isEditable {
                Button("Rename", systemImage: "pencil") { startNaming(person) }
                Button("Remove", systemImage: "trash", role: .destructive) { startRemoving(person) }
            } else {
                Text("Shared with you · View only")
            }
        }
    }

    private func startNaming(_ person: MealPerson?) {
        renaming = person
        name = person?.name ?? ""
        asksForName = true
    }

    private func startRemoving(_ person: MealPerson) {
        removing = person
        isRemoving = true
    }
}
