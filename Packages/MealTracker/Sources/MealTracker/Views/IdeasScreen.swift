import Core
import CoreData
import SwiftUI

/// What the household likes to have, by category.
struct IdeasScreen: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout

    private var fetch = MealFetch()
    @State private var today = MealDay(.now)
    @State private var query = ""
    @State private var editing: MealIdea?
    @State private var isAdding = false
    @State private var isPasting = false
    @State private var page: WebPage?
    @State private var showsHousehold = false

    var body: some View {
        let shelf = fetch.shelf
        let canAdd = shelf.canAdd
        let book = MealIdeaBook(shelf.ideas, matching: query)
        let uses = MealUses(shelf.meals, today: today)
        NavigationStack {
            ModuleList {
                ForEach(book.categories) { category in
                    // With no categories at all a heading that says so is noise.
                    Section(category.title.isEmpty ? (book.categories.count > 1 ? "No Category" : "") : category.title) {
                        ForEach(category.groups) { group in
                            if !group.title.isEmpty { MealGroupLabel(title: group.title) }
                            ForEach(group.ideas) { idea in
                                row(idea, uses: uses, isEditable: shelf.canEdit(idea.id, in: container), delete: { delete(shelf.idea(idea)) })
                            }
                        }
                    }
                }
            }
            .overlay {
                if shelf.ideas.isEmpty {
                    empty(canAdd: canAdd)
                } else if book.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .refreshesFromCloud()
            .searchable(text: $query, prompt: "Search ideas")
            .navigationTitle("Ideas")
            .moduleScreen()
            .toolbar {
                if canAdd {
                    BarItem {
                        Menu {
                            Button("Add Idea", systemImage: "lightbulb") { isAdding = true }
                            Button("Paste a List", systemImage: "list.bullet.clipboard") { isPasting = true }
                        } label: {
                            Label("Add", systemImage: "plus")
                        }
                        .help("Add ideas")
                    }
                }
                BarItem(layout.secondaryToolbarPlacement) {
                    Button("Household", systemImage: "person.2") { showsHousehold = true }
                        .help("Who you plan with, and who can see this")
                }
            }
        }
        .sheet(item: $editing) { MealIdeaEditor(idea: $0, object: shelf.idea($0), today: today) }
        .sheet(isPresented: $isAdding) { MealIdeaEditor(idea: nil, object: nil, today: today) }
        .sheet(isPresented: $isPasting) { MealPasteView() }
        .mealHousehold(isPresented: $showsHousehold, today: today)
        .webSheet($page, tint: layout.accent)
        .keepsCurrent($today)
        .keepsMealsBusy("ideas", while: editing != nil || isAdding || isPasting || showsHousehold || page != nil)
    }

    private func row(_ idea: MealIdea, uses: MealUses, isEditable: Bool, delete: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Button { editing = idea } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(idea.title)
                    if !idea.variants.isEmpty {
                        Text(idea.variants.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Text(uses.caption(for: idea.title))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !idea.prep.isEmpty {
                        MealPrepCaption(text: idea.prep.map(\.title).joined(separator: ", "))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if let url = MealLink.url(idea.link) {
                Button("Open Link", systemImage: "link") { page = WebPage(url: url) }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: layout == .sidebar ? nil : 44, minHeight: layout == .sidebar ? nil : 44)
                    .buttonStyle(.borderless)
                    .help(url.absoluteString)
                    .accessibilityLabel("Open the link for \(idea.title)")
            }
        }
        // A delete is final and isn't asked about, so a long swipe alone
        // doesn't do it.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if isEditable {
                Button("Delete", systemImage: "trash", action: delete)
                    .tint(.red)
            }
        }
        .contextMenu {
            if let url = MealLink.url(idea.link) {
                Button("Open Link", systemImage: "link") { page = WebPage(url: url) }
            }
            if isEditable {
                Button("Edit", systemImage: "pencil") { editing = idea }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
            } else {
                Text("Shared with you · View only")
            }
        }
    }

    private func empty(canAdd: Bool) -> some View {
        ModuleEmpty("No ideas yet", systemImage: "lightbulb", message: "Keep the meals you like to have here, to pick from when you plan. A list from Notes can be pasted in.") {
            if canAdd {
                Button("Paste a List") { isPasting = true }
                    .modulePrimaryAction()
                Button("Add Idea") { isAdding = true }
            }
        }
    }

    private func delete(_ idea: SharedMealIdea?) {
        guard let idea else { return }
        withAnimation { MealDesk(context: context, container: container).delete(idea) }
    }
}

/// Adds an idea, or edits one when handed it.
struct MealIdeaEditor: View {
    let object: SharedMealIdea?
    let isNew: Bool
    let today: MealDay

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container
    @Environment(\.recipeCatalogue) private var catalogue
    @Environment(\.moduleLayout) private var layout

    private var fetch = MealFetch()
    /// Read once: it goes through the store.
    @State private var recipes: [RecipeCatalogueItem] = []
    @State private var draft: MealIdeaDraft
    @State private var original: MealIdeaDraft
    @State private var page: WebPage?

    init(idea: MealIdea?, object: SharedMealIdea?, today: MealDay) {
        self.object = object
        self.today = today
        isNew = idea == nil
        let draft = idea.map(MealIdeaDraft.init) ?? MealIdeaDraft()
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
    }

    private var desk: MealDesk { MealDesk(context: context, container: container) }

    var body: some View {
        let shelf = fetch.shelf
        let isEditable = isNew || object.map(desk.isEditable) ?? false
        // The store wouldn't take a second one, and Add would have looked as
        // if it had worked.
        let isThere = isNew && shelf.ideas.contains { MealText.squeezed($0.title) == MealText.squeezed(draft.title) }
        SheetStack {
            ModuleForm {
                Section {
                    TextField("Meal", text: $draft.title)
                    heading("Category", text: $draft.category, choices: shelf.ideas.categoryTitles)
                    heading("Group (optional)", text: $draft.group, choices: shelf.ideas.groupTitles(in: draft.category))
                } footer: {
                    if isThere { Text("That's already in Ideas.").foregroundStyle(.moduleWarning) }
                }
                Section {
                    TextField("Variations", text: $draft.variantsText, axis: .vertical)
                        .lineLimit(2...10)
                } header: {
                    Text("Variations")
                } footer: {
                    Text("What it can be made with, one on each line.")
                }
                Section {
                    PrepStepList(steps: $draft.prep, isEditable: isEditable)
                } header: {
                    Text("Prep")
                } footer: {
                    Text("Copied onto the meal when you plan it, where each one can still be changed or left out.")
                }
                if isEditable ? draft.isLinked || !recipes.isEmpty : draft.isLinked {
                    recipeSection(isEditable: isEditable)
                }
                Section {
                    TextField("Link", text: $draft.link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if let url = MealLink.url(draft.link) {
                        Button("Open Link", systemImage: "link") { page = WebPage(url: url) }
                    }
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(2...8)
                }
                if !isNew {
                    Section {
                        Text(MealUses(shelf.meals, today: today).caption(for: original.title))
                            .foregroundStyle(.secondary)
                    }
                    if isEditable, let object {
                        Section {
                            Button("Delete Idea", role: .destructive) {
                                dismiss()
                                withAnimation { desk.delete(object) }
                            }
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "Add Idea" : isEditable ? "Edit Idea" : "Idea")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isEditable ? "Cancel" : "Close", role: .cancel) { dismiss() }
                }
                if isEditable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(isNew ? "Add" : "Done", action: save)
                            .fontWeight(.semibold)
                            .disabled(!draft.canSave || isThere)
                    }
                }
            }
            .interactiveDismissDisabled(draft != original)
        }
        .moduleTint()
        .onAppear { recipes = catalogue?.recipes() ?? [] }
        .webSheet($page, tint: layout.accent)
    }

    private func recipeSection(isEditable: Bool) -> some View {
        let linked = recipes.linked(key: draft.recipeKey, name: draft.recipeName)
        return Section {
            if draft.isLinked {
                LabeledContent("Recipe", value: linked?.name ?? draft.recipeName)
                if isEditable {
                    if let linked, !draft.prep.missing(from: linked.prep).isEmpty {
                        Button("Take Its Prep Steps", systemImage: "text.badge.plus") {
                            withAnimation { draft.prep = draft.prep.adding(linked.prep) }
                        }
                    }
                    Button("Unlink", role: .destructive) { withAnimation { draft.unlink() } }
                }
            } else {
                Menu {
                    ForEach(recipes) { recipe in
                        Button(recipe.name) {
                            withAnimation { draft.link(to: recipe, key: catalogue?.linkKey(for: recipe.id) ?? recipe.linkKey) }
                        }
                    }
                } label: {
                    Label("Link a Recipe", systemImage: "book.closed")
                }
            }
        } footer: {
            if !draft.isLinked { Text("Takes the prep steps saved with it.") }
        }
    }

    /// Typed, or picked from the ones in use.
    private func heading(_ prompt: String, text: Binding<String>, choices: [String]) -> some View {
        HStack {
            TextField(prompt, text: text)
            if !choices.isEmpty {
                Menu {
                    ForEach(choices, id: \.self) { choice in
                        Button(choice) { text.wrappedValue = choice }
                    }
                } label: {
                    Label("Choose", systemImage: "chevron.up.chevron.down")
                        .labelStyle(.iconOnly)
                }
                .fixedSize()
            }
        }
    }

    private func save() {
        withAnimation {
            if let object {
                desk.apply(draft, over: original, to: object)
            } else if isNew {
                desk.addIdeas([draft])
            }
        }
        dismiss()
    }
}
