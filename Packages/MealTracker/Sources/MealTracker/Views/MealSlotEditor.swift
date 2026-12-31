import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// Edits one lunch or dinner: what everyone's having, and who's having
/// something else. Everything typed is a draft until Done, anyone added to the
/// household on the way included.
struct MealSlotEditor: View {
    let plan: MealSlotPlan
    let today: MealDay

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container

    private var fetch = MealFetch()
    @State private var draft: MealSlotDraft
    @State private var original: MealSlotDraft
    /// The line whose ideas are being browsed.
    @State private var browsing: BrowsedLine?
    /// The line someone's being added to.
    @State private var naming: UUID?
    @State private var asksForName = false
    @State private var name = ""

    private struct BrowsedLine: Identifiable { let id: UUID }

    init(plan: MealSlotPlan, today: MealDay) {
        self.plan = plan
        self.today = today
        let draft = MealSlotDraft(plan)
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
    }

    var body: some View {
        let shelf = fetch.shelf
        let canAdd = shelf.canAdd(in: container)
        let isEditable = shelf.canEdit(plan, in: container)
        let people = shelf.choosable(in: container).map(\.eater)
        // Not the slot itself, or what's in it would be "planned for" today.
        let uses = MealUses(shelf.meals.filter { $0.day != plan.day || $0.slot != plan.slot }, today: today)
        SheetStack {
            Form {
                ForEach($draft.lines) { $line in
                    // A line that's there can be changed by whoever may change
                    // the meal; a new one by whoever can add one.
                    let isLineEditable = line.mealID.map { shelf.canEdit($0, in: container) } ?? canAdd
                    if isLineEditable || line.mealID != nil {
                        MealLineSection(
                            line: $line,
                            title: heading(for: line),
                            slot: plan.slot,
                            people: people + draft.newPeople,
                            ideas: shelf.ideas,
                            uses: uses,
                            leftovers: MealLeftovers.title(for: plan.ref, eaters: line.eaters, meals: shelf.meals, roster: shelf.roster),
                            canAdd: canAdd,
                            canRemove: !line.isForTheRest || draft.rest.count > 1,
                            toggle: { draft.toggle($0, on: line.id) },
                            addPerson: { startNaming(line.id) },
                            browse: { browsing = BrowsedLine(id: line.id) },
                            remove: { withAnimation { draft.remove(line.id) } }
                        )
                        .disabled(!isLineEditable)
                    }
                }
                if canAdd {
                    Section {
                        Button("Someone's Having Something Different", systemImage: "person.badge.plus") {
                            withAnimation { draft.addException() }
                        }
                    }
                }
                if !isEditable {
                    Section {} footer: { Text("Shared with you · View only") }
                }
            }
            .navigationTitle("\(MealDayText.short(plan.day)) · \(plan.slot.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isEditable ? "Cancel" : "Close", role: .cancel) { dismiss() }
                }
                if isEditable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: save)
                            .fontWeight(.semibold)
                            .disabled(draft.problem != nil)
                    }
                }
            }
            .textPrompt("Add Person", isPresented: $asksForName, text: $name, prompt: "Name") {
                guard let naming else { return }
                draft.addPerson(name, to: naming, among: people)
            }
            .sheet(item: $browsing) { browsed in
                MealIdeaPicker(ideas: shelf.ideas, uses: uses) { title in
                    guard let index = draft.lines.firstIndex(where: { $0.id == browsed.id }) else { return }
                    draft.lines[index].type(title)
                }
            }
            // A swipe down would throw away what was typed without a word.
            .interactiveDismissDisabled(draft != original)
        }
        .tint(MealTrackerModule.accent.color)
    }

    private func heading(for line: MealSlotDraft.Line) -> String {
        if !line.isForTheRest { return "Something Different" }
        return draft.exceptions.isEmpty ? "Everyone" : "Everyone Else"
    }

    private func startNaming(_ line: UUID) {
        naming = line
        name = ""
        asksForName = true
    }

    private func save() {
        withAnimation { MealDesk(context: context, container: container).apply(draft, over: original) }
        dismiss()
    }
}

/// One line of the slot: who it's for, unless it's for the rest, and what
/// they're having.
private struct MealLineSection: View {
    @Binding var line: MealSlotDraft.Line
    let title: String
    let slot: MealSlot
    let people: [MealEater]
    let ideas: [MealIdea]
    let uses: MealUses
    let leftovers: String?
    let canAdd: Bool
    let canRemove: Bool
    let toggle: (MealEater) -> Void
    let addPerson: () -> Void
    let browse: () -> Void
    let remove: () -> Void

    var body: some View {
        let idea = ideas.idea(for: line.title)
        Section {
            if !line.isForTheRest { who }

            HStack {
                TextField(slot == .lunch ? "What's for lunch?" : "What's for dinner?", text: typed, axis: .vertical)
                    .foregroundStyle(line.state == .planned ? .primary : .secondary)
                if !ideas.isEmpty {
                    Button("Browse Ideas", systemImage: "lightbulb", action: browse)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Browse Ideas")
                }
            }

            if line.state == .planned {
                if let leftovers, line.trimmedTitle == nil {
                    Button { line.type(leftovers) } label: {
                        MealChoiceLabel(title: leftovers, detail: "Last night's dinner", symbol: "takeoutbag.and.cup.and.straw")
                    }
                }
                ForEach(idea == nil ? MealSuggestion.matching(line.title, in: ideas) : []) { suggestion in
                    Button { line.type(suggestion.text) } label: {
                        MealChoiceLabel(title: suggestion.title, detail: uses.caption(for: suggestion.ideaTitle), symbol: "lightbulb")
                    }
                }
                if let idea {
                    variants(of: idea)
                } else if canAdd, let title = line.trimmedTitle {
                    Toggle("Add “\(title)” to Ideas", isOn: $line.addsIdea)
                }
            }

            MealFlowLayout {
                MealChip(title: "Not at home", symbol: "house.slash", isOn: line.state == .notNeeded) { line.toggle(.notNeeded) }
                MealChip(title: "Not decided", symbol: "questionmark", isOn: line.state == .undecided) { line.toggle(.undecided) }
            }
            // It started at the first chip's words, after its symbol.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }

            TextField("Notes", text: $line.notes, axis: .vertical)
                .lineLimit(1...5)

            if canRemove {
                Button("Remove", role: .destructive, action: remove)
            }
        } header: {
            Text(title)
        } footer: {
            // Done waits for it.
            if let problem = line.problem { Text(problem).foregroundStyle(.orange) }
        }
    }

    private var typed: Binding<String> {
        Binding { line.title } set: { line.type($0) }
    }

    private var who: some View {
        MealFlowLayout {
            ForEach(choices, id: \.key) { person in
                MealChip(title: person.name.isEmpty ? "Someone" : person.name, isOn: line.eaters.contains { $0.key == person.key }) {
                    toggle(person)
                }
            }
            if canAdd { MealChip(title: "Add Person", symbol: "plus", action: addPerson) }
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    /// The household, and anyone on the line who has left it.
    private var choices: [MealEater] {
        people + line.eaters.filter { eater in !people.contains { $0.key == eater.key } }
    }

    @ViewBuilder
    private func variants(of idea: MealIdea) -> some View {
        let picked = MealTitle(line.title).variant
        VStack(alignment: .leading, spacing: 8) {
            Text(uses.caption(for: idea.title))
                .font(.caption)
                .foregroundStyle(.secondary)
            if !idea.variants.isEmpty {
                MealFlowLayout {
                    ForEach(idea.variants, id: \.self) { variant in
                        let isOn = picked.map(MealText.folded) == MealText.folded(variant)
                        MealChip(title: variant, isOn: isOn) {
                            line.type(MealTitle.joined(idea.title, isOn ? nil : variant))
                        }
                    }
                }
            }
        }
    }
}

private struct MealChoiceLabel: View {
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(Color.primary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
        } icon: {
            Image(systemName: symbol)
        }
    }
}

/// Every idea, to pick one from.
struct MealIdeaPicker: View {
    let ideas: [MealIdea]
    let uses: MealUses
    let pick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let book = MealIdeaBook(ideas, matching: query)
        SheetStack {
            List {
                ForEach(book.categories) { category in
                    Section(category.title.isEmpty ? "No Category" : category.title) {
                        ForEach(category.groups) { group in
                            if !group.title.isEmpty { MealGroupLabel(title: group.title) }
                            ForEach(group.ideas) { idea in row(idea) }
                        }
                    }
                }
            }
            .overlay {
                if book.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .searchableUnderTitle(text: $query, prompt: "Search ideas")
            .navigationTitle("Ideas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
        .tint(MealTrackerModule.accent.color)
    }

    private func row(_ idea: MealIdea) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { choose(idea.title) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(idea.title)
                    Text(uses.caption(for: idea.title))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if !idea.variants.isEmpty {
                MealFlowLayout {
                    ForEach(idea.variants, id: \.self) { variant in
                        MealChip(title: variant) { choose(MealTitle.joined(idea.title, variant)) }
                            .accessibilityLabel(MealTitle.joined(idea.title, variant))
                    }
                }
            }
        }
    }

    private func choose(_ title: String) {
        pick(title)
        dismiss()
    }
}

/// "Weeknight", over the ideas in it.
struct MealGroupLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.subheadline)
            .fontWeight(.semibold)
            .foregroundStyle(MealTrackerModule.accent.color)
            .accessibilityAddTraits(.isHeader)
    }
}
