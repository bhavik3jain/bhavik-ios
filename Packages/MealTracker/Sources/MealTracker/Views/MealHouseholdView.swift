import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// The household: what it's called, the people meals are planned for, and who
/// can see it. Until someone's invited it's also the way to set one up.
struct MealHouseholdView: View {
    let today: MealDay
    /// Closes this and opens the sharing sheet; see `mealHousehold`.
    let invite: (SharedMealPlanner) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container
    @Environment(CloudSyncMonitor.self) private var monitor: CloudSyncMonitor?

    private var fetch = MealFetch()
    @State private var naming = Naming.person
    @State private var asksForName = false
    @State private var name = ""
    @State private var removing: MealPerson?
    @State private var isRemoving = false
    @State private var leaving: SharedMealPlanner?
    @State private var isAskingToLeave = false
    /// Being left, which iCloud can take a moment over.
    @State private var departing: NSManagedObjectID?
    @State private var failure: String?
    @State private var isAskingToMove = false

    private enum Naming: Equatable {
        case household
        case person
        case rename(MealPerson)

        var title: String {
            switch self {
            case .household: "Household Name"
            case .person: "Add Person"
            case .rename: "Rename"
            }
        }
    }

    init(today: MealDay, invite: @escaping (SharedMealPlanner) -> Void) {
        self.today = today
        self.invite = invite
    }

    private var desk: MealDesk { MealDesk(context: context, container: container) }

    var body: some View {
        let shelf = fetch.shelf
        let household = shelf.household
        let main = household.main
        let title = main.map { household.title(of: $0, in: container) } ?? MealHouseholdTitle("")
        let members = main.map { household.members(of: $0, in: container) } ?? []
        SheetStack {
            // A form, since a list in a Mac sheet sets its footers in bold
            // between rules, like more rows.
            Form {
                if let setup = setup(shelf, title: title, members: members) { setupSection(setup) }
                nameSection(shelf, title: title)
                peopleSections(shelf)
                if let main, household.isTheirs(main) {
                    theirSection(main, title: title, members: members)
                } else {
                    ownSection(shelf, main: main, title: title, members: members)
                }
                bringInSection(household, title: title)
                otherHouseholds(household, main: main)
            }
            .navigationTitle("Household")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                if shelf.canAdd, shelf.choosable.count > 1 {
                    ToolbarItem(placement: .primaryAction) { EditButton() }
                }
            }
            .textPrompt(
                naming.title,
                isPresented: $asksForName,
                text: $name,
                prompt: "Name",
                actionTitle: naming == .person ? "Add" : "Save"
            ) {
                withAnimation {
                    switch naming {
                    case .household: desk.renameHousehold(to: name)
                    case .person: desk.addPerson(name)
                    case .rename(let person): shelf.person(person).map { desk.rename($0, to: name) }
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
        .confirmationDialog(
            "Leave This Household?",
            isPresented: $isAskingToLeave,
            titleVisibility: .visible,
            presenting: leaving
        ) { planner in
            Button("Leave Household", role: .destructive) { leave(planner) }
        } message: { _ in
            Text("Its meals, people and ideas come off your devices, including any you added. Whoever shared it keeps them, and can invite you again.")
        }
        .confirmationDialog("Move Your Second Plan In?", isPresented: $isAskingToMove, titleVisibility: .visible) {
            Button("Move and Delete Originals", role: .destructive) { bringIn() }
        } message: {
            Text("Its meals, people and ideas move into \(title.name.isEmpty ? "your household" : title.name), and the originals are deleted from the second plan on all your devices. This can't be undone.")
        }
        .alert("Couldn't Leave the Household", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        .tint(MealTrackerModule.accent.color)
    }

    // MARK: - Setting it up

    /// Nil once someone's invited, and in someone else's household.
    private func setup(_ shelf: MealShelf, title: MealHouseholdTitle, members: [MealMember]) -> MealHouseholdSetup? {
        guard !title.isTheirs, members.isEmpty else { return nil }
        return MealHouseholdSetup(
            hasName: !title.name.isEmpty,
            hasPeople: !shelf.choosable.isEmpty,
            isEmpty: shelf.meals.isEmpty && shelf.roster.people.isEmpty && shelf.ideas.isEmpty
        )
    }

    private func setupSection(_ setup: MealHouseholdSetup) -> some View {
        Section("Plan Meals Together") {
            ForEach(setup.steps) { step in
                Label {
                    Text(step.title)
                        .foregroundStyle(step.isDone ? .secondary : .primary)
                } icon: {
                    Image(systemName: step.isDone ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(MealTrackerModule.accent.color)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(step.title)
                .accessibilityValue(step.isDone ? "Done" : "Not done")
            }
        }
    }

    // MARK: - Its name

    private func nameSection(_ shelf: MealShelf, title: MealHouseholdTitle) -> some View {
        Section {
            Button { ask(.household, title.name) } label: {
                HStack {
                    Text("Name")
                    Spacer(minLength: 12)
                    Text(title.name.isEmpty && shelf.canAdd ? "Add a name" : title.text)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!shelf.canAdd)
            .accessibilityHint(shelf.canAdd ? "Changes the household's name" : "")
        } footer: {
            if title.isTheirs {
                Text(shelf.canAdd
                    ? "\(title.sharedBy). New meals, people and ideas go here, for everyone in it."
                    : "\(title.sharedBy). You can look at it but not change it.")
            }
        }
    }

    // MARK: - People

    @ViewBuilder
    private func peopleSections(_ shelf: MealShelf) -> some View {
        let people = shelf.choosable
        let others = shelf.fromElsewhere
        Section {
            ForEach(people) { row($0, isEditable: shelf.canEdit($0.id, in: container), among: people, in: shelf) }
                .onMove { source, destination in
                    desk.reorder(people.compactMap(shelf.person), from: source, to: destination)
                }
                .moveDisabled(!people.allSatisfy { shelf.canEdit($0.id, in: container) })
            if shelf.canAdd {
                Button("Add Person", systemImage: "person.badge.plus") { ask(.person) }
            } else if people.isEmpty, others.isEmpty {
                Text("Nobody yet")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Who You Plan For")
        } footer: {
            Text(people.isEmpty
                ? "Add everyone you plan for, then anyone can have something different. They don't need the app."
                : "Anyone who isn't having what the others are can be picked by name in a meal.")
        }
        if !others.isEmpty {
            Section("From Another Household") {
                ForEach(others) { row($0, isEditable: shelf.canEdit($0.id, in: container), among: [], in: shelf) }
            }
        }
    }

    /// - Parameter people: the ones it can be moved among.
    private func row(_ person: MealPerson, isEditable: Bool, among people: [MealPerson], in shelf: MealShelf) -> some View {
        Button { ask(.rename(person), person.name) } label: {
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
                Button("Rename", systemImage: "pencil") { ask(.rename(person), person.name) }
                // A form's rows can't be dragged on the Mac.
                if let index = people.firstIndex(of: person) {
                    if index > 0 {
                        Button("Move Up", systemImage: "arrow.up") { move(index, to: index - 1, among: people, in: shelf) }
                    }
                    if index < people.count - 1 {
                        Button("Move Down", systemImage: "arrow.down") { move(index, to: index + 2, among: people, in: shelf) }
                    }
                }
                Button("Remove", systemImage: "trash", role: .destructive) { startRemoving(person) }
            } else {
                Text("Shared with you · View only")
            }
        }
    }

    // MARK: - Who can see it

    private func ownSection(_ shelf: MealShelf, main: SharedMealPlanner?, title: MealHouseholdTitle, members: [MealMember]) -> some View {
        let canInvite = self.setup(shelf, title: title, members: []).map(\.canInvite) ?? false
        let isShared = !members.isEmpty
        return Section {
            if isShared {
                memberRows(members)
            } else {
                Text("Only you")
                    .foregroundStyle(.secondary)
            }
            Button(isShared ? "Invite or Manage People" : "Invite", systemImage: "person.crop.circle.badge.plus") {
                if let main { invite(main) }
            }
            .disabled(main == nil || container == nil || !canInvite)
        } header: {
            Text("Who Can See This")
        } footer: {
            if canInvite {
                Text(MealSharingNote.explanation)
            } else {
                Text("Add a person or a meal first. If you already plan meals on another device, wait for them to arrive here.")
            }
        }
    }

    private func theirSection(_ planner: SharedMealPlanner, title: MealHouseholdTitle, members: [MealMember]) -> some View {
        Section {
            if members.isEmpty {
                Label(title.sharedBy, systemImage: "person.2.fill")
            } else {
                memberRows(members)
            }
            leaveButton(planner)
        } header: {
            Text("Who Can See This")
        } footer: {
            Text("To add someone else, ask \(title.owner ?? "whoever shared it") to invite them.")
        }
    }

    private func memberRows(_ members: [MealMember]) -> some View {
        ForEach(Array(members.enumerated()), id: \.offset) { _, member in
            HStack {
                Text(member.title)
                Spacer(minLength: 12)
                if let detail = member.detail {
                    Text(detail).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// Someone else's households besides the one up top: a second they
    /// joined, or one they may only look at.
    @ViewBuilder
    private func otherHouseholds(_ household: MealHousehold, main: SharedMealPlanner?) -> some View {
        ForEach(household.planners.filter { household.isTheirs($0) && $0 != main }) { planner in
            let title = household.title(of: planner, in: container)
            Section("Also Shared with You") {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.text)
                    Text(title.sharedBy)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                leaveButton(planner)
            }
        }
    }

    // MARK: - A plan outside it

    @ViewBuilder
    private func bringInSection(_ household: MealHousehold, title: MealHouseholdTitle) -> some View {
        if let bringIn = household.bringIn {
            let isMoving = household.bringsInByMoving
            Section {
                if bringIn.isEmpty, !isMoving {
                    Text("Everything in it is here already.")
                        .foregroundStyle(.secondary)
                } else {
                    Button(
                        bringIn.isEmpty ? "Combine Them" : "Bring In \(bringIn.summary)",
                        systemImage: "square.and.arrow.down"
                    ) {
                        // Moving deletes the originals. Copying changes
                        // nothing of theirs, so there's nothing to ask.
                        if isMoving { isAskingToMove = true } else { self.bringIn() }
                    }
                    // What's arriving may be the same meals.
                    .disabled(!household.canBringIn || (monitor?.isDownloading(container) ?? false))
                }
            } header: {
                Text(isMoving ? "Your Second Plan" : "Your Own Plan")
            } footer: {
                Text(!household.canBringIn
                    ? "Nothing from \(title.text) has arrived yet. You can bring your own plan in once something has, so nothing is added twice."
                    : isMoving
                    ? "Two of your devices each started a plan. This one isn't part of the household, so nobody you invite sees it. Bringing it in moves it, and what's the same in both is kept once."
                    : "This one isn't part of \(title.text). Nobody else sees it, and it's left out of the week. Bringing it in copies it, without adding anything twice. Yours is kept, and shows again if you leave.")
            }
        }
    }

    // MARK: - Doing it

    private func ask(_ what: Naming, _ current: String = "") {
        naming = what
        name = current
        asksForName = true
    }

    private func move(_ index: Int, to destination: Int, among people: [MealPerson], in shelf: MealShelf) {
        withAnimation { desk.reorder(people.compactMap(shelf.person), from: [index], to: destination) }
    }

    private func bringIn() {
        withAnimation { _ = desk.bringInOtherPlans() }
    }

    private func startRemoving(_ person: MealPerson) {
        removing = person
        isRemoving = true
    }

    private func leaveButton(_ planner: SharedMealPlanner) -> some View {
        Button(departing == planner.objectID ? "Leaving…" : "Leave Household", role: .destructive) {
            leaving = planner
            isAskingToLeave = true
        }
        .disabled(departing != nil || container == nil)
    }

    /// Never a delete: of something shared with them that asks CloudKit to
    /// delete the owner's own. See `leaveShareInBackground`.
    private func leave(_ planner: SharedMealPlanner) {
        guard let container, !planner.isGone else { return }
        let id = planner.objectID
        departing = id
        Task {
            let message = await withCheckedContinuation { (finished: CheckedContinuation<String?, Never>) in
                container.leaveShareInBackground(of: id) { error in
                    finished.resume(returning: error?.localizedDescription)
                }
            }
            SharingStatusCache.shared.invalidateAll()
            departing = nil
            failure = message
        }
    }
}
