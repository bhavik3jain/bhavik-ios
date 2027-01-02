import Core
import CoreData
import SwiftUI

/// One recipe, laid out by where things happen, word for word as typed.
struct RecipeDetailView: View {
    @ObservedObject var recipe: SharedRecipe
    /// Cooking mode, which the screen this page is on presents.
    @Binding var cooking: CookingRequest?
    /// True while something is open over the page that mustn't be closed under
    /// the person: a tapped notification waits for it.
    @Binding var isOccupied: Bool

    @Environment(\.managedObjectContext) private var context
    @Environment(\.recipesPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss

    /// The way on screen. Nil opens on the last, which is how it's made now.
    @State private var wayID: NSManagedObjectID?
    @State private var editing: Editing?
    @State private var page: WebPage?
    @State private var isReminding = false
    @State private var isNaming = false
    @State private var wayName = ""
    @State private var removing: SharedRecipeWay?
    @State private var deleting: SharedRecipe?
    @State private var width: CGFloat = 0

    /// The editor, and what it starts with.
    private struct Editing: Identifiable {
        let id = UUID()
        let way: SharedRecipeWay?
        let draft: RecipeDraft
        var startsAt: RecipeEditorView.Start = .nowhere
    }

    var body: some View {
        // Redrawn on its own delete, before the list lets go: see `isGone`.
        if !recipe.isGone { content }
    }

    private var ways: [SharedRecipeWay] { recipe.orderedWays }
    private var way: SharedRecipeWay? { ways.first { $0.objectID == wayID } ?? ways.last }
    private var note: RecipeNote { way?.parsed ?? RecipeReader.note("") }
    private var isEditable: Bool { canEdit(recipe, in: container) }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if layout == .sidebar {
                    Text(verbatim: recipe.displayName)
                        .font(.largeTitle.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                } else if ways.count > 1 {
                    wayPicker
                }
                if note.startsNightBefore {
                    NightBeforeCard(recipe: recipe) { isReminding = true }
                }
                let prep = recipe.prep
                if !prep.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Prep ahead")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(RecipeColors.secondary)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(prep) { PrepStepLabel(step: $0) }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .recipeCard()
                }
                recipeBody
                if let cooked = recipe.lastCookedAt {
                    Text("Last cooked \(RecipeDay.inSentence(cooked))")
                        .font(.footnote)
                        .foregroundStyle(RecipeColors.secondary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, layout == .sidebar ? 28 : 16)
            .padding(.vertical, layout == .sidebar ? 24 : 12)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .recipePage()
        .navigationTitle(layout == .sidebar ? "Recipes" : recipe.displayName)
        .toolbar { toolbar }
        .webSheet($page, tint: layout.accent)
        .sheet(item: $editing) { editing in
            RecipeEditorView(recipe: recipe, way: editing.way, draft: editing.draft, start: editing.startsAt) { _ in
                // A way just written is the one to look at: the last.
                if editing.draft.subject == .anotherWay { wayID = nil }
            }
        }
        .sheet(isPresented: $isReminding) {
            NightBeforeSheet(recipe: recipe, words: recipe.nightBeforeWords(preferring: way))
        }
        .textPrompt("Name This Way", isPresented: $isNaming, text: $wayName, prompt: way.map(recipe.title) ?? "Name", actionTitle: "Save", action: nameWay)
        .confirmationDialog(
            "Remove “\(removing.map(recipe.title) ?? "")”?",
            isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } },
            titleVisibility: .visible,
            presenting: removing
        ) { doomed in
            Button("Remove This Way", role: .destructive) { remove(doomed) }
        } message: { _ in
            Text("Its note is deleted. \(recipe.displayName) keeps the rest.")
        }
        .confirmsDeletion(of: $deleting) {
            if layout == .tabs { dismiss() }
        }
        .onChange(of: cooking?.id, initial: true) {
            guard let cooking, cooking.recipe == recipe else { return }
            // The way being cooked is the one to come back to.
            wayID = cooking.way.objectID
            page = nil
        }
        .onChange(of: hasSomethingOpen, initial: true) { isOccupied = hasSomethingOpen }
        // Gone with it open, when a partner deletes the recipe.
        .onDisappear { isOccupied = false }
        .task(id: recipe.updatedAt) { recipe.refreshReminder() }
    }

    // MARK: - The recipe itself

    @ViewBuilder
    private var recipeBody: some View {
        if note.isEmpty {
            TitleOnlyView(isEditable: isEditable) { start, pasted in edit(pasting: pasted, startingAt: start) }
        } else if note.isOnlyLinks {
            LinkOnlyView(links: note.links, isEditable: isEditable, open: openLink) { start, pasted in
                edit(pasting: pasted, startingAt: start)
            }
        } else {
            RecipeStationsView(
                note: note,
                shared: sharedLines,
                isWide: width >= 640,
                startTimer: { line, mark in startTimer(line, mark) },
                openLink: openLink
            )
            // Folds and all start afresh with another way.
            .id(way?.objectID)
        }
    }

    private var sharedLines: (lines: Set<String>, label: String) {
        (RecipeWaysCompared.sharedLines(ways.map(\.parsed)), RecipeWaysCompared.label(wayCount: ways.count))
    }

    private var shownWay: Binding<NSManagedObjectID?> {
        Binding { way?.objectID } set: { wayID = $0 }
    }

    @ViewBuilder
    private var wayPicker: some View {
        let picker = Picker("Ways of Making It", selection: shownWay) {
            ForEach(ways) { way in
                Text(verbatim: recipe.title(of: way)).tag(Optional(way.objectID))
            }
        }
        // Segments share one width and one size of text: past three ways, or at
        // the largest sizes, every name came out as a few letters and dots.
        if ways.count <= 3, !typeSize.isAccessibilitySize {
            picker.pickerStyle(.segmented).labelsHidden()
        } else {
            picker.pickerStyle(.menu).labelsHidden()
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if layout == .sidebar, ways.count > 1 {
            ToolbarItem(placement: .principal) { wayPicker.fixedSize() }
        }
        if layout == .sidebar, let way, note.hasText {
            BarItem {
                ShareLink(item: recipe.shareText(way: way))
                    .help("Share as Text")
            }
        }
        BarItem {
            Menu("More", systemImage: "ellipsis") { menu }
        }
        if note.hasText {
            BarItem {
                Button { cook() } label: {
                    Label("Cook", systemImage: RecipeTrackerModule.symbolName)
                        .labelStyle(.titleAndIcon)
                        .fontWeight(.semibold)
                }
                .modulePrimaryAction()
                .keyboardShortcut("k")
                .help("Cook (⌘K)")
            }
        }
    }

    @ViewBuilder
    private var menu: some View {
        if isEditable {
            Button("Edit", systemImage: "pencil") { edit() }
            Button("Add Another Way", systemImage: "plus.square.on.square") {
                editing = Editing(way: nil, draft: RecipeDraft(.anotherWay, name: recipe.name))
            }
            if way != nil {
                Button("Name This Way", systemImage: "character.cursor.ibeam") {
                    wayName = way?.name ?? ""
                    isNaming = true
                }
            }
        }
        ShareLink("Share as Text", item: recipe.shareText(way: way))
        if isEditable {
            Divider()
            if ways.count > 1, let way {
                Button("Remove This Way", systemImage: "minus.square", role: .destructive) { removing = way }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = recipe }
        }
    }

    // MARK: - Doing things

    private func edit(pasting text: String? = nil, startingAt start: RecipeEditorView.Start = .nowhere) {
        var draft = RecipeDraft(.edit, name: recipe.name, note: way?.note ?? "", corrections: way?.corrections ?? RecipeCorrections(), prep: recipe.prep)
        if let text {
            draft.paste(text)
        } else if start == .end {
            draft.startNewLine()
        }
        editing = Editing(way: way, draft: draft, startsAt: start)
    }

    private func nameWay() {
        guard let way else { return }
        let name = wayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != way.name else { return }
        way.name = name
        recipe.updatedAt = .now
        try? context.saveIfNeeded()
    }

    private func remove(_ doomed: SharedRecipeWay) {
        wayID = nil
        doomed.forgetCookOnThisDevice()
        context.delete(doomed)
        recipe.updatedAt = .now
        try? context.saveIfNeeded()
    }

    private func openLink(_ link: RecipeLink) { page = WebPage(url: link.url) }

    private var hasSomethingOpen: Bool {
        editing != nil || isReminding || isNaming || removing != nil || deleting != nil
    }

    private func cook(at line: Int? = nil) {
        guard let way else { return }
        cooking = CookingRequest(recipe: recipe, way: way, line: line)
    }

    private func startTimer(_ line: RecipeLine, _ mark: Int) {
        guard let way else { return }
        CookTimers.shared.start(line: line, mark: mark, way: way, of: recipe)
        cook(at: line.id)
    }
}

// MARK: - Night before

/// "Starts the night before", and the reminder to.
private struct NightBeforeCard: View {
    let recipe: SharedRecipe
    let remind: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    private var store: NightBeforeStore { .shared }

    var body: some View {
        let reminder = store.reminder(forRecipe: recipe.uri)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Image(systemName: "moon.fill")
                .font(.title3)
                .foregroundStyle(RecipeColors.nightText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Starts the night before")
                    .fontWeight(.semibold)
                if let fires = reminder?.fireDate() {
                    Text("Reminder \(RecipeDay.inSentence(fires)) at \(fires.formatted(date: .omitted, time: .shortened))")
                        .font(.footnote)
                        .foregroundStyle(RecipeColors.secondary)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Button(reminder == nil ? "Remind Me" : "Change", action: remind)
                .buttonStyle(RecipeQuietButtonStyle())
        }
        .padding(.vertical, 10)
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .recipeCard()
    }
}

// MARK: - Nothing to cook from yet

/// Only a name so far.
private struct TitleOnlyView: View {
    let isEditable: Bool
    let write: (RecipeEditorView.Start, _ pasted: String?) -> Void

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 18) {
                RecipeTile(icon: .title, size: 76)
                    .accessibilityHidden(true)
                VStack(spacing: 4) {
                    Text("Only the title so far")
                        .font(.title2.weight(.bold))
                    if isEditable {
                        Text("Add the rest whenever you make it.")
                            .font(.callout)
                            .foregroundStyle(RecipeColors.secondary)
                    }
                }
                .multilineTextAlignment(.center)
            }
            .padding(.top, 72)
            if isEditable {
                VStack(spacing: 0) {
                    PasteNoteRow { write(.end, $0) }
                    RowDivider()
                    WriteRow(title: "Write It", symbol: "pencil") { write(.end, nil) }
                    RowDivider()
                    WriteRow(title: "Add a Link", symbol: "link") { write(.link, nil) }
                }
                .recipeCard()
                .frame(maxWidth: 520)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Only a web address so far: it, and room to write down what's in it.
private struct LinkOnlyView: View {
    let links: [RecipeLink]
    let isEditable: Bool
    let open: (RecipeLink) -> Void
    let write: (RecipeEditorView.Start, _ pasted: String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                RecipeLinkCard(link: link, open: open)
            }
            if isEditable {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Nothing written down yet")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RecipeColors.secondary)
                        .padding(.horizontal, 16)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        // Opens the editor rather than being one: what's typed
                        // there is kept or thrown away on purpose, never lost
                        // by going back to the list.
                        Button { write(.end, nil) } label: {
                            Text("Write it while you watch")
                                .foregroundStyle(RecipeColors.secondary)
                                .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
                                .padding(.horizontal, 16)
                                .padding(.top, 14)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider()
                        PasteNoteRow { write(.end, $0) }
                    }
                    .recipeCard()
                }
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
    }
}

private struct RowDivider: View {
    var body: some View { Divider().padding(.leading, 52).padding(.trailing, 16) }
}

private struct WriteRow: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RowLabel(title: title, symbol: symbol)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }
}

/// The system's own Paste button, which needs no permission: reading the
/// clipboard any other way asks "Allow Multitrack to paste?" every time.
private struct PasteNoteRow: View {
    let paste: (String) -> Void

    var body: some View {
        HStack {
            RowLabel(title: "Paste a Note", symbol: "list.clipboard")
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            RecipePasteButton(paste: paste)
        }
        .frame(minHeight: 52)
        .padding(.horizontal, 16)
    }
}

private struct RowLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).frame(width: 22)
            Text(title).fontWeight(.medium)
        }
        .foregroundStyle(RecipeColors.accentText)
    }
}

struct RecipePasteButton: View {
    let paste: (String) -> Void

    var body: some View {
        PasteButton(payloadType: String.self) { strings in
            guard let text = strings.first else { return }
            paste(text)
        }
        .labelStyle(.titleAndIcon)
        .buttonBorderShape(.capsule)
        .moduleTint()
    }
}
