import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// Edits one to-do. Everything typed is a draft until Done.
struct TodoEditorView: View {
    let item: SharedTodoItem

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container

    @State private var draft: TodoDraft
    @State private var original: TodoDraft
    /// Kept while At Some Point is picked, so changing back finds it again.
    @State private var date: Date

    init(item: SharedTodoItem) {
        self.item = item
        let draft = item.isGone ? TodoDraft() : TodoDraft(item)
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
        _date = State(initialValue: (draft.day ?? TodoDay(.now)).date())
    }

    private var desk: TodoDesk { TodoDesk(context: context, container: container) }

    var body: some View {
        let isEditable = desk.isEditable(item)
        SheetStack {
            Form {
                Section {
                    TextField("To-do", text: $draft.title)
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(3...8)
                }

                Section {
                    Picker("When", selection: isPlanned) {
                        Text("At Some Point").tag(false)
                        Text("On a Day").tag(true)
                    }
                    if draft.day != nil {
                        DatePicker("Day", selection: planned, displayedComponents: .date)
                    }
                }

                if isEditable {
                    Section {
                        Button("Delete To-Do", role: .destructive) {
                            dismiss()
                            withAnimation { desk.delete(item) }
                        }
                    }
                }
            }
            .disabled(!isEditable)
            .navigationTitle(isEditable ? "Edit To-Do" : "To-Do")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isEditable ? "Cancel" : "Close", role: .cancel) { dismiss() }
                }
                if isEditable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: save)
                            .fontWeight(.semibold)
                            .disabled(!draft.canSave)
                    }
                }
            }
            // A swipe down would throw away what was typed without a word.
            .interactiveDismissDisabled(draft != original)
        }
    }

    private var isPlanned: Binding<Bool> {
        Binding { draft.day != nil } set: { draft.day = $0 ? TodoDay(date) : nil }
    }

    private var planned: Binding<Date> {
        Binding { date } set: { picked in
            date = picked
            draft.day = TodoDay(picked)
        }
    }

    private func save() {
        withAnimation { desk.apply(draft, over: original, to: item) }
        dismiss()
    }
}

/// Move ▸ Choose a Date…
struct TodoDateSheet: View {
    let item: SharedTodoItem

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container
    @State private var date: Date

    init(item: SharedTodoItem) {
        self.item = item
        let day = item.isGone ? nil : item.day
        _date = State(initialValue: (day ?? TodoDay(.now)).date())
    }

    var body: some View {
        NavigationStack {
            DatePicker("Day", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(.horizontal)
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle("Choose a Date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Move") {
                            withAnimation {
                                _ = TodoDesk(context: context, container: container).move(item, to: TodoDay(date))
                            }
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
        }
        .tint(TodoTrackerModule.accent.color)
        .frame(minWidth: 300, minHeight: 320)
        // Not `.medium`, which cut off a month's last week on a short screen.
        .presentationDetents([.height(540), .large])
    }
}
