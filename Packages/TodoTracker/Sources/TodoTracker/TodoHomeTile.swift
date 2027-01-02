import Core
import CoreData
import SwiftUI

public extension TodoTrackerModule {
    /// To-Do on the home screen: what's due, to tick off right there.
    @MainActor
    static func homeTile(items: [SharedTodoItem], asOf now: Date) -> HomeTile {
        TodoTile.make(TodoEntry.all(items), asOf: now)
    }

    /// Ticks off the to-do a tile's check is for.
    @MainActor
    static func tick(_ id: String, in items: [SharedTodoItem], context: NSManagedObjectContext, container: NSPersistentCloudKitContainer) {
        guard let item = items.first(where: { !$0.isGone && $0.uri == id }) else { return }
        TodoDesk(context: context, container: container).toggle(item)
    }

    /// Whether there's a list of theirs to add to, and not just one they may
    /// look at.
    @MainActor
    static func canAdd(context: NSManagedObjectContext, container: NSPersistentCloudKitContainer) -> Bool {
        TodoTracker.canAdd(to: (try? context.fetch(SharedTodoList.fetchRequest())) ?? [], in: container)
    }

    /// A new to-do on its own, over whatever's on screen.
    @MainActor
    static func addView(context: NSManagedObjectContext, container: NSPersistentCloudKitContainer) -> some View {
        NewTodoView()
            .environment(\.managedObjectContext, context)
            .environment(\.todoPersistentContainer, container)
    }
}

enum TodoTile {
    static func make(_ entries: [TodoEntry], asOf now: Date, calendar: Calendar = .current) -> HomeTile {
        let glance = TodoGlance(entries, asOf: now, calendar: calendar)
        guard glance.hasAny else {
            return .prompt(.unused, name: "To-Do", title: "No to-dos yet", message: "Your week, a day at a time", button: "Add a to-do", fact: "No to-dos yet")
        }
        let done = entries.count { $0.completedAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false }
        let doneText = done > 0 ? "\(done) done today" : ""
        let due = glance.due
        guard let next = due.first else {
            let title = done > 0 ? "All done" : "Nothing today"
            let ticked = done > 0 ? "\(done) ticked off today" : ""
            let coming = entries
                .filter { !$0.isDone && ($0.day.map { $0 > glance.today } ?? false) }
                .min { $0.day == $1.day ? TodoEntry.isOrdered($0, before: $1) : $0.day! < $1.day! }
            let day = coming?.day.map { TileDay.name($0.date(in: calendar), asOf: now, calendar: calendar) } ?? ""
            let add = HomeTile.Detail.button("Add a to-do", .add())
            let row = coming.map { HomeTile.Detail.rows([.init(day, $0.title, emphasizesValue: true)]) } ?? add
            return HomeTile(
                .quiet,
                top: .init(eyebrow: "To-Do", title: title, subtitle: ticked, detail: row),
                small: .init(eyebrow: "To-Do", title: title, subtitle: ticked, detail: row),
                wide: .init(title: title, subtitle: coming.map { "\(day): \($0.title)" } ?? ticked, detail: .button("Add", .add())),
                fact: "Nothing today"
            )
        }
        let checks = due.prefix(3).map { HomeTile.Check(id: $0.id, $0.title, isLate: $0.isOverdue(on: glance.today)) }
        // In words too, beside the red rings.
        let late = glance.overdue.count
        let aside = late > 0 ? "\(late) overdue" : doneText
        let isLate = next.isOverdue(on: glance.today)
        return HomeTile(
            top: .init(eyebrow: "To-Do", aside: aside, detail: .checks(checks)),
            small: .init(eyebrow: "To-Do", detail: .checks(checks, footer: late > 0 ? aside : due.count > 3 ? "\(due.count - 3) more" : doneText)),
            wide: .init(
                title: next.title,
                subtitle: isLate ? "Overdue" : "Next on your list",
                figure: .init("\(due.count)", "to go"),
                detail: .progress(LookProgress(done: done, total: done + due.count))
            ),
            fact: glance.overdue.isEmpty ? "\(due.count) today" : "\(glance.overdue.count) overdue"
        )
    }
}

/// A to-do typed on its own: what it is, and which day.
struct NewTodoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container
    @State private var title = ""
    @State private var hasDay: Bool
    @State private var day = Date.now
    @FocusState private var isTyping: Bool

    init(hasDay: Bool = true) {
        _hasDay = State(initialValue: hasDay)
    }

    var body: some View {
        SheetStack {
            ModuleForm {
                TextField("To-do", text: $title)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit(save)
                Section {
                    Picker("When", selection: $hasDay) {
                        Text("At Some Point").tag(false)
                        Text("On a Day").tag(true)
                    }
                    if hasDay { DatePicker("Day", selection: $day, displayedComponents: .date) }
                }
            }
            .navigationTitle("New To-Do")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: save).disabled(TodoDraft.title(title) == nil)
                }
            }
            .onAppear { isTyping = true }
        }
        .moduleTint()
    }

    private func save() {
        guard TodoDraft.title(title) != nil else { return }
        _ = TodoDesk(context: context, container: container).add(title, on: hasDay ? TodoDay(day) : nil)
        dismiss()
    }
}
