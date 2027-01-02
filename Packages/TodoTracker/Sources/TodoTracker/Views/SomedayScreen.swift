import Core
import CoreData
import SwiftUI

/// The to-dos with no day, waiting to be planned.
struct SomedayScreen: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedTodoItem.createdAt, ascending: true)])
    private var itemResults: FetchedResults<SharedTodoItem>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedTodoList.createdAt, ascending: true)])
    private var listResults: FetchedResults<SharedTodoList>

    @State private var today = TodoDay(.now)
    @State private var presentation = TodoPresentation()
    @State private var isAdding = false
    @State private var showsDone = false

    var body: some View {
        let shelf = TodoShelf(itemResults, today: today)
        let someday = TodoSomeday(shelf.entries)
        let canAdd = canAdd(to: listResults, in: container)
        NavigationStack {
            Group {
                if layout == .sidebar {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if someday.isEmpty { SomedayEmpty() }
                            MacSomedayList(someday: someday, shelf: shelf, canAdd: canAdd, presentation: $presentation)
                                .todoCard()
                            TodoSharingNote(lists: Array(listResults))
                        }
                        .padding(20)
                        .readableWidthInSidebar()
                    }
                } else {
                    phoneList(someday, shelf: shelf, canAdd: canAdd)
                }
            }
            .refreshesFromCloud()
            .navigationTitle("At Some Point")
            .moduleScreen()
            .toolbar {
                // The Mac types straight into the day; so can the phone, but the
                // way to add is where every other tracker has it too.
                if layout == .tabs, canAdd {
                    BarItem {
                        Button("New To-Do", systemImage: "plus") { isAdding = true }
                    }
                }
                BarItem(layout.secondaryToolbarPlacement) {
                    ShareTodoListButton()
                }
            }
        }
        .todoSheets($presentation)
        .sheet(isPresented: $isAdding) { NewTodoView(hasDay: false) }
        .keepsCurrent($today)
    }

    private func phoneList(_ someday: TodoSomeday, shelf: TodoShelf, canAdd: Bool) -> some View {
        ModuleList {
            if someday.isEmpty {
                Section {
                    EmptyStateCard("Nothing waiting", message: "Keep what you'd like to get to here, with no day yet. Move it into the week when there's time for it.")
                        .listRowInsets(EdgeInsets())
                }
            }
            Section {
                ForEach(someday.open) { entry in
                    row(entry, shelf: shelf)
                        .moveDisabled(!isEditable(entry, shelf: shelf))
                }
                    .onMove { source, destination in
                        TodoDesk(context: context, container: container)
                            .reorder(shelf.items(someday.open), from: source, to: destination)
                    }
                if canAdd { AddTodoField(day: nil) }
            }
            if !someday.done.isEmpty {
                Section {
                    DisclosureGroup("Done", isExpanded: $showsDone) {
                        ForEach(someday.done) { row($0, shelf: shelf) }
                    }
                }
            }
            Section {} footer: { TodoSharingNote(lists: Array(listResults)) }
        }
    }

    private func isEditable(_ entry: TodoEntry, shelf: TodoShelf) -> Bool {
        shelf.item(entry).map(TodoDesk(context: context, container: container).isEditable) ?? false
    }

    @ViewBuilder
    private func row(_ entry: TodoEntry, shelf: TodoShelf) -> some View {
        if let item = shelf.item(entry) {
            TodoItemRow(entry: entry, item: item, today: today, offersToday: true, presentation: $presentation)
        }
    }
}

struct SomedayEmpty: View {
    var body: some View {
        ModuleEmpty("Nothing waiting", systemImage: "tray", message: "Keep what you'd like to get to here, with no day yet. Move it into the week when there's time for it.")
    }
}
