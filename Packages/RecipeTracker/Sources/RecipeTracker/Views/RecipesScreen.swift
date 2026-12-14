import Core
import CoreData
import SwiftUI

/// Every recipe, and the one that's open: pushed on the phone, beside the list
/// on the Mac.
struct RecipesScreen: View {
    /// A tapped notification's recipe, cleared once it's open.
    @Binding var destination: RecipeDestination?

    @Environment(\.managedObjectContext) private var context
    @Environment(\.recipesPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedRecipe.name, ascending: true)])
    private var recipeResults: FetchedResults<SharedRecipe>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedCookbook.createdAt, ascending: true)])
    private var cookbookResults: FetchedResults<SharedCookbook>

    @State private var search = ""
    @State private var filter = RecipeFilter.all
    @State private var isAdding = false
    @State private var opened: SharedRecipe?
    /// Cooking mode. Here rather than on the recipe's page, since a tapped timer
    /// can belong to another recipe than the one on it: the page was swapped
    /// under its own cover, which stayed on the line it was at.
    @State private var cooking: CookingRequest?
    /// Something is open over the recipe's page that a tap mustn't close.
    @State private var isPageOccupied = false
    /// The Mac's selection, kept from one launch to the next.
    @AppStorage("recipes.selected") private var selected = ""

    @State private var renaming: SharedRecipe?
    @State private var newName = ""
    @State private var deleting: SharedRecipe?

    private var recipes: [SharedRecipe] { recipeResults.filter { !$0.isGone } }

    var body: some View {
        let shelf = RecipeShelf(recipes.map(RecipeListEntry.init), filter: filter, search: search)
        NavigationStack {
            Group {
                if recipes.isEmpty {
                    empty
                } else if layout == .sidebar {
                    HStack(spacing: 0) {
                        MacRecipeList(shelf: shelf, search: $search, filter: $filter, selected: $selected, sharing: sharingLabels, add: { isAdding = true }, menu: menu)
                            .frame(width: 290)
                        Divider()
                        macDetail
                    }
                    .recipePage()
                } else {
                    phoneList(shelf)
                }
            }
            .navigationTitle("Recipes")
            .moduleSubtitle(recipes.isEmpty ? nil : counted(recipes.count, "recipe"))
            .navigationDestination(item: $opened) { recipe in
                RecipeDetailView(recipe: recipe, cooking: $cooking, isOccupied: $isPageOccupied)
                    // Another recipe is another page, as on the Mac. Swapped in
                    // place by a tapped timer, the page kept the editor it had
                    // open, and Done saved one recipe's note into the other.
                    .id(recipe.objectID)
            }
            .toolbar {
                if layout == .tabs {
                    ToolbarItem(placement: .primaryAction) {
                        Button { isAdding = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel("New Recipe")
                    }
                }
                ToolbarItem(placement: layout.secondaryToolbarPlacement) {
                    ShareCookbookButton()
                }
            }
        }
        .debugOpensFirstItem { open(shelf.written.first?.id) }
        .sheet(isPresented: $isAdding) {
            RecipeEditorView(recipe: nil, way: nil, draft: RecipeDraft(.newRecipe)) { recipe in
                // The Mac has room to show what was just written.
                if layout == .sidebar { selected = recipe.uri }
            }
        }
        .fullScreenCover(item: $cooking) { cooking in
            CookingView(recipe: cooking.recipe, way: cooking.way, startLine: cooking.line)
                // Opened afresh for each request: it works out where to start
                // only once, and a timer tapped while cooking changed nothing.
                .id(cooking.id)
        }
        .textPrompt("Rename", isPresented: isRenaming, text: $newName, prompt: "Name", actionTitle: "Save", action: rename)
        .confirmsDeletion(of: $deleting)
        .onChange(of: destination, initial: true) { follow() }
        .onChange(of: isOccupied) { follow() }
        .onChange(of: recipes.count) {
            // A tap that launched the app arrives before the list has loaded.
            follow()
            // Deleted by a partner while it was open: back to the list, rather
            // than left on a page with nothing on it.
            if opened?.isGone == true { opened = nil }
        }
    }

    // MARK: - The phone's list

    private func phoneList(_ shelf: RecipeShelf) -> some View {
        List {
            if !shelf.chips.isEmpty {
                Section {
                    RecipeChips(shelf: shelf, filter: $filter)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            Section {
                ForEach(shelf.written) { row($0) }
            }
            if !shelf.unwritten.isEmpty {
                Section("Not written down yet") {
                    ForEach(shelf.unwritten) { row($0) }
                }
            }
            if !sharingLabels.isEmpty, search.isEmpty {
                Section {
                    ForEach(sharingLabels, id: \.self) { label in
                        Label(label, systemImage: "person.2.fill")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Everyone in a shared cookbook sees every recipe in it.")
                }
            }
        }
        .overlay {
            if shelf.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .searchableUnderTitle(text: $search, prompt: "Dish, or something in it")
        .refreshesFromCloud()
    }

    private func row(_ entry: RecipeListEntry) -> some View {
        Button { open(entry.id) } label: {
            HStack(spacing: 8) {
                RecipeRow(entry: entry)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            if let recipe = recipe(entry.id), canEdit(recipe, in: container) {
                // Red by hand, not `role: .destructive`: that takes the row out of
                // the list as it's tapped, before anyone has said yes, and the real
                // delete then crashed the app ("invalid number of items in
                // section") for removing it a second time.
                Button("Delete", systemImage: "trash") { deleting = recipe }
                    .tint(.red)
                Button("Rename", systemImage: "pencil") { startRenaming(recipe) }
                    .tint(.gray)
            }
        }
        .contextMenu { menu(entry.id) }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No recipes", systemImage: "frying.pan")
        } description: {
            Text("Paste or type a recipe the way you keep it. It's shown by pan, pot and bowl, word for word.")
        } actions: {
            Button("New Recipe") { isAdding = true }
                .primaryActionStyle(tint: RecipeTrackerModule.accent.color)
        }
        .scrollsForRefresh()
        .refreshesFromCloud()
    }

    // MARK: - The Mac's other half

    @ViewBuilder
    private var macDetail: some View {
        if let recipe = recipe(selected) {
            RecipeDetailView(recipe: recipe, cooking: $cooking, isOccupied: $isPageOccupied)
                // Another recipe is another page: its own way, scroll and folds.
                .id(recipe.objectID)
        } else {
            ContentUnavailableView("No Recipe Selected", systemImage: "book.closed", description: Text("Pick a recipe to see it here."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Doing things to one

    private func recipe(_ uri: String) -> SharedRecipe? { recipes.first { $0.uri == uri } }

    @ViewBuilder
    private func menu(_ uri: String) -> some View {
        if let recipe = recipe(uri) {
            if canEdit(recipe, in: container) {
                Button("Rename", systemImage: "pencil") { startRenaming(recipe) }
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = recipe }
            } else {
                // A view-only share: a menu that opened on nothing looked broken.
                Text("Shared with you · View only")
            }
        }
    }

    private var isRenaming: Binding<Bool> {
        Binding { renaming != nil } set: { if !$0 { renaming = nil } }
    }

    private func startRenaming(_ recipe: SharedRecipe) {
        newName = recipe.name
        renaming = recipe
    }

    private func rename() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let recipe = renaming, !name.isEmpty, name != recipe.name else { return }
        recipe.name = name
        recipe.updatedAt = .now
        try? context.saveIfNeeded()
        recipe.refreshReminder()
    }

    private func open(_ uri: String?) {
        guard let uri, let recipe = recipe(uri) else { return }
        if layout == .sidebar { selected = uri } else { opened = recipe }
    }

    /// Writing, naming, or being asked about a delete, here or on the page.
    private var isOccupied: Bool { isAdding || renaming != nil || deleting != nil || isPageOccupied }

    /// Goes where a tapped notification leads, once nothing is in the way. A
    /// timer is shown while a recipe is being written, and following it at once
    /// closed the editor over what had been typed, without asking; now it's
    /// followed when the editor closes.
    private func follow() {
        guard !isOccupied, let wanted = destination, let recipe = recipe(wanted.recipeURI) else { return }
        destination = nil
        if layout == .sidebar { selected = recipe.uri } else if opened != recipe { opened = recipe }
        switch wanted {
        case .recipe: cooking = nil
        case .cooking(_, let place): cooking = CookingRequest(recipe: recipe, timerPlace: place)
        }
    }

    /// One line per cookbook that's shared either way, so it's clear who else
    /// can see all this.
    private var sharingLabels: [String] {
        guard let container else { return [] }
        return cookbookResults.compactMap { SharingStatusResolver.badgeStatus(for: $0, in: container).cookbookBadgeLabel }
    }
}

/// Cooking mode, and where it opens.
struct CookingRequest: Identifiable {
    let id = UUID()
    let recipe: SharedRecipe
    let way: SharedRecipeWay
    /// The line to open on; nil for where they left off.
    let line: Int?

    init(recipe: SharedRecipe, way: SharedRecipeWay, line: Int? = nil) {
        self.recipe = recipe
        self.way = way
        self.line = line
    }

    /// A tapped timer's: its way, at its line. Nil when there's nothing left to
    /// cook from.
    @MainActor
    init?(recipe: SharedRecipe, timerPlace: String?) {
        let place = timerPlace.flatMap(CookTimerPlace.init)
        let ways = recipe.orderedWays
        let its = place.flatMap { place in ways.first { $0.uri == place.way } }
        guard let way = its ?? ways.last, way.parsed.hasText else { return nil }
        self.init(recipe: recipe, way: way, line: its == nil ? nil : place?.line)
    }
}

/// All, Night before, Two ways.
struct RecipeChips: View {
    let shelf: RecipeShelf
    @Binding var filter: RecipeFilter
    var isCompact = false

    @Environment(\.moduleLayout) private var layout

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: isCompact ? 5 : 8) {
                ForEach(shelf.chips) { chip in
                    let isOn = chip.filter == shelf.filter
                    Button { filter = chip.filter } label: {
                        HStack(spacing: isCompact ? 4 : 6) {
                            if chip.filter == .nightBefore {
                                Image(systemName: "moon.fill").imageScale(.small)
                            }
                            Text(chip.filter.title).fontWeight(.semibold)
                            Text("\(chip.count)")
                                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(RecipeColors.secondary))
                        }
                        .font(isCompact ? .callout : .subheadline)
                        .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .padding(.horizontal, isCompact ? 9 : 14)
                        .frame(minHeight: isCompact ? 28 : 44)
                        .background(isOn ? RecipeColors.accent : layout == .sidebar ? RecipeColors.cardInWindow : RecipeColors.card, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(chip.filter.title), \(counted(chip.count, "recipe"))")
                    .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }
}

/// The list column on the Mac: search and New Recipe over the recipes, one
/// click or an arrow key from each other.
private struct MacRecipeList<Menu: View>: View {
    let shelf: RecipeShelf
    @Binding var search: String
    @Binding var filter: RecipeFilter
    @Binding var selected: String
    /// Who else can see all this, as the phone says at the foot of its list.
    let sharing: [String]
    let add: () -> Void
    @ViewBuilder let menu: (String) -> Menu

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Dish, or something in it", text: $search)
                        .textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Clear Search")
                    }
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 30)
                .background(.quaternary.opacity(0.6), in: Capsule())
                Button(action: add) {
                    Image(systemName: "plus").fontWeight(.medium).frame(width: 30, height: 30).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .background(RecipeColors.cardInWindow, in: Circle())
                .overlay(Circle().strokeBorder(.separator.opacity(0.6)))
                // Not ⌘N: that's File ▸ New Window, and a menu takes its key first.
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .help("New Recipe (⇧⌘N)")
                .accessibilityLabel("New Recipe")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if !shelf.chips.isEmpty {
                RecipeChips(shelf: shelf, filter: $filter, isCompact: true)
                    .padding(.horizontal, 12)
                    .clipped()
            }

            List(selection: selection) {
                ForEach(shelf.written) { row($0) }
                if !shelf.unwritten.isEmpty {
                    Section("Not written down yet") {
                        ForEach(shelf.unwritten) { row($0) }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: String.self) { ids in
                if let id = ids.first { menu(id) }
            }
            .overlay {
                if shelf.isEmpty { ContentUnavailableView.search(text: search) }
            }

            if !sharing.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(sharing, id: \.self) { Label($0, systemImage: "person.2.fill") }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                .help("Everyone in a shared cookbook sees every recipe in it.")
            }
        }
    }

    /// Never empties: clicking the space under the last recipe left the other
    /// half of the window with nothing in it.
    private var selection: Binding<String?> {
        Binding { selected } set: { if let picked = $0 { selected = picked } }
    }

    private func row(_ entry: RecipeListEntry) -> some View {
        RecipeRow(entry: entry, isCompact: true, isSelected: entry.id == selected)
            .padding(.vertical, 3)
            .listRowBackground(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(entry.id == selected ? RecipeColors.accent : .clear)
                    .padding(.horizontal, 8)
            )
            .tag(entry.id)
    }
}

// MARK: - Deleting

private struct RecipeDeletion: ViewModifier {
    @Binding var recipe: SharedRecipe?
    let onDelete: () -> Void
    @Environment(\.managedObjectContext) private var context

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Delete “\(recipe?.displayName ?? "")”?",
            isPresented: Binding { recipe != nil } set: { if !$0 { recipe = nil } },
            titleVisibility: .visible,
            presenting: recipe
        ) { doomed in
            Button("Delete Recipe", role: .destructive) {
                // Its way off the page first: a view still showing it would read
                // a deleted object's attributes.
                onDelete()
                doomed.forgetOnThisDevice()
                context.delete(doomed)
                try? context.saveIfNeeded()
                recipe = nil
            }
        } message: { doomed in
            let notes = doomed.orderedWays.count
            Text(notes > 1 ? "Its \(notes) notes, and when it was cooked, go with it." : "Its note, and when it was cooked, go with it.")
        }
    }
}

extension View {
    /// Asks before deleting a recipe, naming it: a swipe can't be undone, and
    /// the note is the only copy there is.
    func confirmsDeletion(of recipe: Binding<SharedRecipe?>, onDelete: @escaping () -> Void = {}) -> some View {
        modifier(RecipeDeletion(recipe: recipe, onDelete: onDelete))
    }
}

@MainActor
extension SharedRecipeWay {
    /// The cook going on is over, or never was: the line they'd got to and what
    /// they'd ticked off as out.
    func forgetCookOnThisDevice() {
        CookProgress.shared.clear(way: uri)
        GatherTicks.shared.clear(way: uri)
    }
}

@MainActor
extension SharedRecipe {
    /// Its timers, reminder, place and ticks go with it. They're kept beside the store
    /// rather than in it, so nothing cascades to them.
    func forgetOnThisDevice() {
        for timer in CookTimers.shared.timers(forRecipe: uri) { CookTimers.shared.stop(timer.id) }
        NightBeforeStore.shared.cancel(recipe: uri)
        for way in ways ?? [] { way.forgetCookOnThisDevice() }
    }

    /// A reminder that's set says what the note says now.
    func refreshReminder() {
        guard let reminder = NightBeforeStore.shared.reminder(forRecipe: uri) else { return }
        NightBeforeStore.shared.update(recipe: uri, name: displayName, words: currentWords(for: reminder.words))
    }
}
