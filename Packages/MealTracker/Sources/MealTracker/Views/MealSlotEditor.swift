import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// Edits one meal of a day: what everyone's having, who's having something
/// else, what to get ready for it, and when and where in the week it is. Everything typed is a draft until Done, anyone added to the
/// household on the way included.
struct MealSlotEditor: View {
    let plan: MealSlotPlan
    @Environment(\.moduleLayout) private var layout

    /// An extra with no name yet: "Extra Meal" didn't fit between the phone's buttons.
    private var title: String {
        layout == .tabs && plan.title == MealSlot.extra.title ? "Extra" : plan.title
    }
    let times: MealTimes
    let today: MealDay

    @Environment(\.recipeCatalogue) private var catalogue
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
    /// Read once: it goes through the store.
    @State private var recipes: [RecipeCatalogueItem] = []

    private struct BrowsedLine: Identifiable { let id: UUID }

    init(plan: MealSlotPlan, times: MealTimes, today: MealDay) {
        self.plan = plan
        self.times = times
        self.today = today
        let draft = MealSlotDraft(plan)
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
    }

    var body: some View {
        let shelf = fetch.shelf
        let canAdd = shelf.canAdd
        let isEditable = shelf.canEdit(plan, in: container)
        let people = shelf.choosable.map(\.eater)
        // Not the slot itself, or what's in it would be "planned for" today.
        let uses = MealUses(shelf.meals.filter { $0.ref != plan.ref }, today: today)
        let minute = draft.time ?? times.minute(of: draft.move.slot)
        let canMove = draft.canMove && shelf.canEditAll(plan, in: container)
        let there = shelf.plan(draft.move.to)
        let canSwap = !draft.move.isMove || shelf.canEditAll(there, in: container)
        SheetStack {
            ModuleForm {
                if plan.slot == .extra {
                    Section {
                        TextField("Name", text: $draft.name, prompt: Text("Name, like Snack"))
                    }
                    .disabled(!isEditable)
                }
                ForEach($draft.lines) { $line in
                    // A line that's there can be changed by whoever may change
                    // the meal; a new one by whoever can add one.
                    let isLineEditable = line.mealID.map { shelf.canEdit($0, in: container) } ?? canAdd
                    if isLineEditable || line.mealID != nil {
                        MealLineSection(
                            line: $line,
                            title: heading(for: line),
                            prompt: plan.slot == .extra ? "What is it?" : "What's for \(plan.slot.title.lowercased())?",
                            mealMinute: minute,
                            isEditable: isLineEditable,
                            recipes: recipes,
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
                MealTimeSection(time: $draft.time, usual: times.minute(of: plan.slot))
                    .disabled(!isEditable)
                if canMove {
                    MealMoveFields(move: $draft.move, there: there, canSwap: canSwap)
                }
                if isEditable, draft.canMove {
                    Section {
                        Button("Remove from the Plan", role: .destructive) {
                            dismiss()
                            withAnimation { MealDesk(context: context, container: container).clear(plan.ref) }
                        }
                    }
                }
                if !isEditable {
                    Section {} footer: { Text("Shared with you · View only") }
                }
            }
            .navigationTitle("\(MealDayText.short(plan.day)) · \(title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isEditable ? "Cancel" : "Close", role: .cancel) { dismiss() }
                }
                if isEditable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: save)
                            .fontWeight(.semibold)
                            .disabled(draft.problem != nil || !canSwap || (plan.slot == .extra && draft.isBlank))
                    }
                }
            }
            .textPrompt("Add Person", isPresented: $asksForName, text: $name, prompt: "Name") {
                guard let naming else { return }
                draft.addPerson(name, to: naming, among: people)
            }
            .sheet(item: $browsing) { browsed in
                MealIdeaPicker(ideas: shelf.ideas, recipes: recipes, uses: uses) { title in
                    guard let index = draft.lines.firstIndex(where: { $0.id == browsed.id }) else { return }
                    draft.lines[index].pick(title, prep: MealPrepOffer(for: title, ideas: shelf.ideas, recipes: recipes)?.steps ?? [])
                }
            }
            // A swipe down would throw away what was typed without a word.
            .interactiveDismissDisabled(draft != original)
        }
        .moduleTint()
        .onAppear { recipes = catalogue?.recipes() ?? [] }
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
        // Now, when it's plain what for.
        if draft.lines.contains(where: { !$0.savedPrep.isEmpty }) { Task { await MealPrepReminders.askForPermission() } }
        dismiss()
    }
}

/// When this one is, if that isn't when the household usually has it.
private struct MealTimeSection: View {
    @Binding var time: Int?
    /// Nil for an extra, which has no usual time.
    let usual: Int?

    var body: some View {
        Section {
            Toggle(usual == nil ? "Set a Time" : "Different Time", isOn: Binding { time != nil } set: { time = $0 ? usual ?? 15 * 60 : nil })
            if let time {
                MealClockPicker(title: "Time", minute: Binding { time } set: { self.time = $0 })
            }
        } header: {
            Text("Time")
        } footer: {
            if time == nil {
                Text(usual.map { "Usually at \(ClockTime.text($0))." } ?? "Prep that counts back from the meal needs one.")
            }
        }
    }
}

/// One line of the slot: who it's for, unless it's for the rest, and what
/// they're having.
private struct MealLineSection: View {
    @Binding var line: MealSlotDraft.Line
    let title: String
    let prompt: String
    /// When the meal is, for what its steps count back from.
    let mealMinute: Int?
    let isEditable: Bool
    let recipes: [RecipeCatalogueItem]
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
                TextField(prompt, text: typed, axis: .vertical)
                    .foregroundStyle(line.state == .planned ? .primary : .secondary)
                if !ideas.isEmpty || !recipes.isEmpty {
                    Button("Browse Ideas", systemImage: "lightbulb", action: browse)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Browse Ideas")
                }
            }

            if line.state == .planned {
                if let leftovers, line.trimmedTitle == nil {
                    Button { line.pick(leftovers, prep: []) } label: {
                        MealChoiceLabel(title: leftovers, detail: "Last night's dinner", symbol: "takeoutbag.and.cup.and.straw")
                    }
                }
                ForEach(idea == nil ? MealSuggestion.matching(line.title, in: ideas) : []) { suggestion in
                    Button { line.pick(suggestion.text, prep: offer(for: suggestion.text)?.steps ?? []) } label: {
                        MealChoiceLabel(title: suggestion.title, detail: uses.caption(for: suggestion.ideaTitle), symbol: "lightbulb")
                    }
                }
                if let idea {
                    variants(of: idea)
                } else if canAdd, let title = line.trimmedTitle {
                    Toggle("Add “\(title)” to Ideas", isOn: $line.addsIdea)
                }
            }

            if line.state == .planned, line.trimmedTitle != nil || !line.prep.isEmpty { prep }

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
            if let problem = line.problem { Text(problem).foregroundStyle(.moduleWarning) }
        }
    }

    private func offer(for title: String) -> MealPrepOffer? {
        MealPrepOffer(for: title, ideas: ideas, recipes: recipes)
    }

    @ViewBuilder
    private var prep: some View {
        PrepStepList(steps: $line.prep, isEditable: isEditable) { $0.problem(mealMinute: mealMinute) }
        // Typed and not picked, so nothing came along with it.
        if isEditable, let offer = offer(for: line.title), let missing = offer.missing(from: line.prep) {
            Button { withAnimation { line.prep = line.prep.adding(missing) } } label: {
                MealChoiceLabel(title: "Add Prep from \(offer.source)", detail: missing.map(\.title).joined(separator: ", "), symbol: "text.badge.plus")
            }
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
    /// The saved recipes, those that aren't ideas already after the ideas.
    var recipes: [RecipeCatalogueItem] = []
    let uses: MealUses
    let pick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let book = MealIdeaBook(ideas, matching: query)
        let wanted = MealText.folded(query)
        let recipes = recipes.filter { recipe in
            (wanted.isEmpty || MealText.folded(recipe.name).contains(wanted)) && !recipe.name.isEmpty && ideas.idea(for: recipe.name) == nil
        }
        SheetStack {
            ModuleList {
                ForEach(book.categories) { category in
                    Section(category.title.isEmpty ? "No Category" : category.title) {
                        ForEach(category.groups) { group in
                            if !group.title.isEmpty { MealGroupLabel(title: group.title) }
                            ForEach(group.ideas) { idea in row(idea) }
                        }
                    }
                }
                if !recipes.isEmpty {
                    Section("From Recipes") {
                        ForEach(recipes) { recipe in
                            Button { choose(recipe.name) } label: {
                                Text(recipe.name)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .overlay {
                if book.isEmpty, recipes.isEmpty { ContentUnavailableView.search(text: query) }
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
        .moduleTint()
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
            .foregroundStyle(.moduleMark)
            .accessibilityAddTraits(.isHeader)
    }
}
