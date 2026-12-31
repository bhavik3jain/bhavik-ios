import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// Paste a List: a list of meals from Notes, looked over before it's saved.
struct MealPasteView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var showsPreview = false

    var body: some View {
        let paste = MealPaste(text)
        SheetStack {
            Form {
                Section {
                    PlainTextEditor(
                        text: $text,
                        prompt: "Italian\n- Pizza\n- Pasta\n    - Pesto\n    - Tomato",
                        minHeight: 200,
                        accessibilityLabel: "List of meals"
                    )
                    PasteButton(payloadType: String.self) { strings in
                        guard let pasted = strings.first else { return }
                        // The button may answer off the main thread.
                        Task { @MainActor in text = pasted }
                    }
                    .buttonBorderShape(.capsule)
                    .tint(MealTrackerModule.accent.color)
                } footer: {
                    Text("Plain lines become categories and bullets become meals. Links come along too. You'll see it all before anything's saved.")
                }
            }
            .navigationTitle("Paste a List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Preview") { showsPreview = true }
                        .fontWeight(.semibold)
                        .disabled(paste.isEmpty)
                }
            }
            .navigationDestination(isPresented: $showsPreview) {
                MealPastePreview(paste: paste, close: { dismiss() })
            }
            .interactiveDismissDisabled(MealText.trimmed(text) != nil)
        }
        .tint(MealTrackerModule.accent.color)
    }
}

struct MealPastePreview: View {
    let paste: MealPaste
    let close: () -> Void

    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container
    private var fetch = MealFetch()
    /// The guesses turned over so far.
    @State private var kinds: [MealPaste.Node.ID: MealPaste.Kind] = [:]

    init(paste: MealPaste, close: @escaping () -> Void) {
        self.paste = paste
        self.close = close
    }

    var body: some View {
        let existing = fetch.shelf.ideas.map(\.title)
        let new = paste.review(kinds: kinds, existing: existing).filter(\.isNew).map(\.idea)
        List {
            if new.isEmpty {
                Text("Everything here is already in Ideas.")
                    .foregroundStyle(.secondary)
            }
            ForEach(paste.preview(kinds: kinds, existing: existing), id: \.category.id) { category, rows in
                Section(category.title.isEmpty ? "No Category" : category.title) {
                    ForEach(rows) { row($0) }
                }
            }
            if !paste.ignored.isEmpty {
                Section {} footer: { Text("Left out: \(paste.ignored.joined(separator: ", "))") }
            }
        }
        .navigationTitle(counted(new.count, "new idea"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    MealDesk(context: context, container: container).addIdeas(new)
                    close()
                }
                .fontWeight(.semibold)
                .disabled(new.isEmpty)
            }
        }
    }

    @ViewBuilder
    private func row(_ row: MealPaste.Row) -> some View {
        switch row {
        case .group(let node, let level):
            HStack {
                MealGroupLabel(title: node.title)
                Spacer()
                kindPicker(node)
            }
            .padding(.leading, CGFloat(level) * 16)
        case .meal(let node, let reviewed, let level):
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(reviewed.idea.title)
                        .foregroundStyle(reviewed.isNew ? .primary : .secondary)
                    if !reviewed.idea.variants.isEmpty {
                        Text(reviewed.idea.variants.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !reviewed.isNew {
                        Text("Already there")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if !reviewed.idea.link.isEmpty {
                    Image(systemName: "link")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Has a link")
                }
                if !node.children.isEmpty { kindPicker(node) }
            }
            .padding(.leading, CGFloat(level) * 16)
        }
    }

    /// What's nested under a bullet can be read two ways.
    private func kindPicker(_ node: MealPaste.Node) -> some View {
        Picker("\(node.title) is", selection: Binding { kinds[node.id] ?? node.kind } set: { kinds[node.id] = $0 }) {
            Text("Group of meals").tag(MealPaste.Kind.group)
            Text("One meal").tag(MealPaste.Kind.variants)
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
    }
}
