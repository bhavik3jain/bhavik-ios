import CoreData
import SwiftUI

/// The "Add to-do" line a day ends in. Return adds what's typed and stays for
/// the next one.
struct AddTodoField: View {
    let day: TodoDay?

    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container
    @Environment(\.scenePhase) private var scenePhase
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.body)
                .foregroundStyle(.tertiary)
                .frame(width: TodoRowMetrics.checkWidth)
                .accessibilityHidden(true)
            // Vertical, so that on the phone Return is a line break in the text
            // and not the end of editing: a one-line field gives up the focus
            // on Return, and what was typed before it came back was lost.
            TextField("Add to-do", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .submitLabel(.next)
                .onChange(of: text) { _, typed in
                    let entry = TodoDraft.entry(typed)
                    guard typed != entry.rest else { return }
                    text = entry.rest
                    // On the next turn, so the field empties at once: done
                    // together, it waited for the save and the new row, and
                    // whatever was typed meanwhile went with the old text.
                    Task { add(entry.finished) }
                    // Return on an empty field is how to stop.
                    if entry.finished.isEmpty, entry.rest.isEmpty { isFocused = false }
                }
                // The Mac's Return, which does end editing.
                .onSubmit {
                    let isAdding = TodoDraft.title(text) != nil
                    addWhatIsLeft()
                    if isAdding { isFocused = true }
                }
        }
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        // Whatever's left in the field is a to-do someone meant to write down:
        // on tapping elsewhere, going to another week or tab, or leaving the
        // app, which never moves the focus.
        .onChange(of: isFocused) { _, isFocused in
            if !isFocused { addWhatIsLeft() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { addWhatIsLeft() }
        }
        .onDisappear(perform: addWhatIsLeft)
        .accessibilityElement(children: .contain)
    }

    private func addWhatIsLeft() {
        // Emptied first: Return and losing focus can both come here for one
        // entry.
        let title = text
        text = ""
        add([title])
    }

    private func add(_ titles: [String]) {
        let desk = TodoDesk(context: context, container: container)
        withAnimation {
            for title in titles { desk.add(title, on: day) }
        }
    }
}
