import Core
import CoreData
import SwiftUI

/// Writing a recipe down, or changing one: its name, its note in an editor
/// that leaves the words alone, and the recipe as it will look underneath.
struct RecipeEditorView: View {
    /// Where the cursor goes when it opens.
    enum Start {
        case nowhere
        /// Under what's written.
        case end
        /// In the link's own field.
        case link
    }

    /// Nil for a new recipe.
    let recipe: SharedRecipe?
    /// The way being edited. Nil for a new one.
    let way: SharedRecipeWay?
    var onSave: (SharedRecipe) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.recipesPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout

    @State private var draft: RecipeDraft
    /// What the preview shows, a moment behind a very long note.
    @State private var shown: RecipeNote
    @State private var firstLines: FirstLinesChoice?
    @State private var goToLine: Int?
    @State private var correcting: RecipeGroup?
    @State private var isDiscarding = false
    @State private var isAddingLink: Bool
    @State private var link = ""
    @FocusState private var isNaming: Bool
    @FocusState private var isLinking: Bool

    /// Longer than this is worth waiting a moment for, off the typing path.
    private static let slowLength = 4_000

    init(
        recipe: SharedRecipe?,
        way: SharedRecipeWay?,
        draft: RecipeDraft,
        start: Start = .nowhere,
        onSave: @escaping (SharedRecipe) -> Void = { _ in }
    ) {
        self.recipe = recipe
        self.way = way
        self.onSave = onSave
        _draft = State(initialValue: draft)
        _shown = State(initialValue: RecipeNote.parse(draft.written, corrections: draft.corrections))
        _firstLines = State(initialValue: FirstLinesChoice(note: draft.written, corrections: draft.corrections))
        _isAddingLink = State(initialValue: start == .link)
        _goToLine = State(initialValue: start == .end ? Int.max : nil)
    }

    private var title: String {
        switch draft.subject {
        case .newRecipe: "New Recipe"
        case .edit: "Edit Recipe"
        case .anotherWay: "Another Way"
        }
    }

    var body: some View {
        SheetStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if draft.subject != .anotherWay { nameField }
                    noteField
                    if draft.offeredWays != nil { twoWays }
                    if draft.subject != .anotherWay { prep }
                    preview
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .recipePage()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        if draft.hasChanges { isDiscarding = true } else { dismiss() }
                    }
                    .confirmationDialog("Throw away what you’ve written?", isPresented: $isDiscarding, titleVisibility: .visible) {
                        Button(draft.subject == .edit ? "Discard Changes" : "Discard Recipe", role: .destructive) { dismiss() }
                        Button("Keep Writing", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .fontWeight(.semibold)
                        .disabled(!draft.canSave)
                }
            }
            .sheet(item: $correcting) { group in
                StationCorrectionView(group: group, others: shown.groups, corrections: $draft.corrections)
            }
            // A swipe down would throw the note away without asking.
            .interactiveDismissDisabled(draft.hasChanges)
            .task(id: ReadKey(note: draft.written, corrections: draft.corrections)) { await read() }
        }
        // A Mac sheet takes the smallest size it's offered, which showed the note
        // and none of how it will look.
        .frame(minWidth: layout == .sidebar ? 620 : nil, minHeight: layout == .sidebar ? 680 : nil)
    }

    // MARK: - Its name

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            EditorHeader("Name")
            TextField(
                draft.subject == .newRecipe && !draft.title.isEmpty ? draft.title : "Name, or leave it to the note’s first line",
                text: $draft.name
            )
            .textFieldStyle(.plain)
            .font(.body.weight(.semibold))
            .textInputAutocapitalization(.words)
            .focused($isNaming)
            .submitLabel(.next)
            .onSubmit { goToLine = Int.max }
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .recipeCard()
        }
        .onChange(of: isNaming) { _, isNow in
            // The name is still the note's first line; to change it here it has
            // to come out of there.
            if isNow { draft.takeName() }
        }
    }

    // MARK: - Its note

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                EditorHeader("Your note")
                Spacer()
                RecipePasteButton { draft.paste($0) }
                    .controlSize(.small)
                    .padding(.trailing, 4)
            }
            if isAddingLink {
                TextField("https://", text: $link)
                    .textFieldStyle(.plain)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($isLinking)
                    .submitLabel(.done)
                    .onSubmit(addLink)
                    .onAppear { isLinking = true }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .overlay(alignment: .trailing) {
                        Button("Add Link", action: addLink)
                            .buttonStyle(RecipeQuietButtonStyle())
                            .padding(.trailing, 4)
                            .disabled(!link.contains { !$0.isWhitespace })
                    }
                    .recipeCard()
            }
            PlainTextEditor(
                text: $draft.note,
                goToLine: $goToLine,
                prompt: "Paste it or type it, the way you’d write it down",
                minHeight: 150,
                maxHeight: layout == .sidebar ? 260 : 380,
                accessibilityLabel: "Your note"
            )
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .recipeCard()
        }
    }

    private func addLink() {
        let address = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { return }
        draft.paste(address)
        link = ""
        isAddingLink = false
    }

    // MARK: - What to do ahead of it

    private var prep: some View {
        VStack(alignment: .leading, spacing: 8) {
            EditorHeader("Prep ahead")
            VStack(alignment: .leading, spacing: 12) {
                PrepStepList(steps: $draft.prep)
                let suggested = draft.suggestedPrep(from: shown.nightBeforeWords)
                if !suggested.isEmpty {
                    Divider()
                    Text("From your note")
                        .font(.subheadline)
                        .foregroundStyle(RecipeColors.secondary)
                    ForEach(Array(suggested.enumerated()), id: \.offset) { _, step in
                        HStack(spacing: 8) {
                            PrepStepLabel(step: step)
                            Spacer(minLength: 0)
                            Button("Add") { withAnimation { draft.prep.append(step) } }
                                .buttonStyle(RecipeQuietButtonStyle())
                                .accessibilityLabel("Add \(step.title)")
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .recipeCard()
            Text("Meals takes these when you plan it, and reminds you.")
                .font(.footnote)
                .foregroundStyle(RecipeColors.secondary)
                .padding(.horizontal, 16)
        }
    }

    // MARK: - Two ways

    private var twoWays: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("The numbers start again at 1. Is this the same dish written down twice?")
                .font(.subheadline)
                .foregroundStyle(RecipeColors.secondary)
                .fixedSize(horizontal: false, vertical: true)
            RecipeFlowLayout(wordSpacing: 8, lineSpacing: 8) {
                choice("One Recipe", isOn: !draft.isTwoWays) { draft.isTwoWays = false }
                choice(waysTitle, isOn: draft.isTwoWays) { draft.isTwoWays = true }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .recipeCard()
    }

    private var waysTitle: String {
        let count = draft.offeredWays?.count ?? 2
        return count == 2 ? "Two Ways" : "\(count) Ways"
    }

    private func choice(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if isOn { Image(systemName: "checkmark").imageScale(.small).fontWeight(.bold) }
                Text(title)
            }
        }
        .buttonStyle(RecipeQuietButtonStyle(isOn: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - How it will look

    @ViewBuilder
    private var preview: some View {
        if !shown.isEmpty || !draft.title.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    EditorHeader("How it will look")
                    Spacer()
                    if !shown.isEmpty {
                        Text("Tap a line to change it")
                            .font(.subheadline)
                            .foregroundStyle(RecipeColors.secondary)
                            .padding(.trailing, 16)
                    }
                }
                HStack {
                    Text(verbatim: draft.title.isEmpty ? "Untitled" : draft.title)
                        .font(.title.weight(.bold))
                        .foregroundStyle(draft.title.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    Spacer(minLength: 0)
                    if draft.subject != .anotherWay {
                        Button { isNaming = true } label: {
                            Image(systemName: "pencil")
                                .foregroundStyle(RecipeColors.secondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Change the Name")
                    }
                }
                .padding(.leading, 4)
                RecipeStationsView(note: shown, editing: RecipeStationEditing(
                    editLine: { goToLine = draft.lineInNote($0.id) },
                    correct: { correcting = $0 },
                    firstLines: firstLines,
                    chooseFirstLines: { draft.corrections.firstLines = $0 }
                ))
            }
        }
    }

    private struct ReadKey: Equatable {
        let note: String
        let corrections: RecipeCorrections
    }

    private func read() async {
        let written = draft.written
        let corrections = draft.corrections
        if written.utf16.count > Self.slowLength {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
        }
        let (note, choice) = await Task.detached(priority: .userInitiated) {
            (RecipeNote.parse(written, corrections: corrections), FirstLinesChoice(note: written, corrections: corrections))
        }.value
        guard !Task.isCancelled else { return }
        shown = note
        firstLines = choice
    }

    private func save() {
        // Nothing to upload, and nothing to tell a partner.
        guard draft.hasChanges else { return dismiss() }
        // The recipe can go while it's being edited — a partner's delete.
        // Writing to it then traps, so what was typed becomes a new one.
        let recipe = recipe?.isGone == true ? nil : recipe
        let way = way?.isGone == true ? nil : way
        let saved = draft.apply(to: recipe, way: way, cookbook: { CookbookResolver.forWriting(in: context, container: container) })
        try? context.saveIfNeeded()
        saved.recipe.refreshReminder()
        onSave(saved.recipe)
        dismiss()
    }
}

private struct EditorHeader: View {
    let title: String
    @Environment(\.moduleLayout) private var layout
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(layout == .tabs ? .headline : .subheadline.weight(.semibold))
            .foregroundStyle(layout == .tabs ? AnyShapeStyle(Look.ink) : AnyShapeStyle(RecipeColors.secondary))
            .padding(.leading, 16)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A part's icon, and what it goes into, when the note was read wrong. Only
/// ever about how it's drawn: the words stay as they are.
private struct StationCorrectionView: View {
    let group: RecipeGroup
    let others: [RecipeGroup]
    @Binding var corrections: RecipeCorrections

    @Environment(\.dismiss) private var dismiss

    private var key: String { group.heading?.key ?? "" }

    private var place: Binding<RecipeCorrections.PlaceChoice> {
        Binding { corrections.place(forHeading: key) } set: { corrections.setPlace($0, forHeading: key) }
    }

    private var goesInto: Binding<RecipeCorrections.GoesIntoChoice> {
        Binding { corrections.goesInto(forHeading: key) } set: { corrections.setGoesInto($0, forHeading: key) }
    }

    /// What its heading says by itself.
    private var read: RecipePlace? { RecipePlaceFinder.place(inHeading: group.heading?.title ?? "") }

    private var targets: [RecipeHeading] {
        var seen: Set<String> = [key]
        return others.compactMap(\.heading).filter { seen.insert($0.key).inserted }
    }

    var body: some View {
        SheetStack {
            ModuleForm {
                Section("Icon") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                        ForEach(RecipePlace.allCases) { option in
                            tile(option.displayName, glyph: RecipeGlyph(option), isOn: shownPlace == option) {
                                place.wrappedValue = option == read ? .automatic : .place(option)
                            }
                        }
                        tile("None", glyph: .list, isOn: shownPlace == nil) {
                            place.wrappedValue = read == nil ? .automatic : .none
                        }
                    }
                    .padding(.vertical, 6)
                }
                if !targets.isEmpty {
                    Section {
                        Picker("Goes into", selection: goesInto) {
                            Text("What the note says").tag(RecipeCorrections.GoesIntoChoice.automatic)
                            Text("Nothing").tag(RecipeCorrections.GoesIntoChoice.nothing)
                            ForEach(targets) { heading in
                                Text(verbatim: heading.title).tag(RecipeCorrections.GoesIntoChoice.heading(heading.key))
                            }
                        }
                    } footer: {
                        Text("Draws a line from \(group.heading?.title ?? "this") to where it goes in. Your note isn’t changed.")
                    }
                }
            }
            .navigationTitle(group.heading?.title ?? "Part")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .moduleTint()
        .presentationDetents([.medium, .large])
    }

    private var shownPlace: RecipePlace? {
        switch corrections.place(forHeading: key) {
        case .automatic: read
        case .place(let place): place
        case .none: nil
        }
    }

    private func tile(_ title: String, glyph: RecipeGlyph, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                RecipeGlyphView(glyph, size: 28, weight: 1.8)
                Text(title).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(isOn ? AnyShapeStyle(RecipeColors.onAccent) : AnyShapeStyle(RecipeColors.accentText))
            .frame(maxWidth: .infinity, minHeight: 66)
            .background(isOn ? RecipeColors.accent : RecipeColors.tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
