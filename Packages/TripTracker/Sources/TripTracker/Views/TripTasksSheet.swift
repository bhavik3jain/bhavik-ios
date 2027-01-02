import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// Everything still to arrange for a trip: hotels to book, tickets to buy.
struct TripTasksSheet: View {
    let trip: SharedTrip

    /// What the list has open over it.
    private enum Destination: Identifiable {
        case edit(SharedTripTask)
        case flight(FlightPrefill)
        case booking(BookingPrefill)

        var id: String {
            switch self {
            case .edit(let task): "edit-\(task.objectID.hashValue)"
            case .flight: "flight"
            case .booking: "booking"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.tripPersistentContainer) private var container

    @FetchRequest private var tasks: FetchedResults<SharedTripTask>
    @State private var destination: Destination?
    @State private var followUp: TripTaskFollowUp?
    @State private var showsDone = false

    init(trip: SharedTrip) {
        self.trip = trip
        _tasks = FetchRequest(fetchRequest: SharedTripTask.fetch(of: trip))
    }

    private var desk: TripTaskDesk { TripTaskDesk(trip: trip, context: context, container: container) }

    var body: some View {
        let board = TripTaskBoard(tasks)
        let objects = Dictionary(tasks.filter { !$0.isGone }.map { ($0.rowID, $0) }, uniquingKeysWith: { first, _ in first })
        let today = TripDay(.now)
        let canEdit = desk.canEdit

        SheetStack {
            ModuleList {
                Section {
                    ForEach(board.open) { entry in
                        row(entry, objects: objects, today: today, canEdit: canEdit)
                            .moveDisabled(!canEdit)
                    }
                    .onMove { source, target in
                        withAnimation { desk.move(from: source, to: target) }
                    }
                    if canEdit {
                        AddTripTaskField(trip: trip, startsFocused: board.isEmpty)
                    } else if board.open.isEmpty {
                        Text("Nothing left to arrange.")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    if board.isEmpty, canEdit {
                        Text("Hotels to book, tickets to buy: type one and press Return.")
                    }
                }
                if !board.done.isEmpty {
                    Section {
                        DisclosureGroup("Arranged", isExpanded: $showsDone) {
                            ForEach(board.done) { row($0, objects: objects, today: today, canEdit: canEdit) }
                        }
                    }
                }
            }
            .phonePage()
            .navigationTitle("To Arrange")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            // Only an offer: the task is already ticked off, whatever's
            // answered here.
            .confirmationDialog(
                followUp?.question ?? "",
                isPresented: Binding { followUp != nil } set: { if !$0 { followUp = nil } },
                titleVisibility: .visible,
                presenting: followUp
            ) { offer in
                Button(offer.actionTitle) {
                    destination = switch offer.editor {
                    case .flight: .flight(FlightPrefill(title: offer.title))
                    case .booking: .booking(BookingPrefill(title: offer.title))
                    }
                }
                Button("Not Now", role: .cancel) {}
            }
            .sheet(item: $destination) { destination in
                switch destination {
                case .edit(let task):
                    TripTaskEditorView(trip: trip, task: task)
                case .flight(let prefill):
                    FlightEditorView(trip: trip, flight: nil, day: 0, prefill: prefill)
                case .booking(let prefill):
                    BookingEditorView(trip: trip, booking: nil, prefill: prefill)
                }
            }
        }
        .moduleTint()
    }

    @ViewBuilder
    private func row(_ entry: TripTaskEntry, objects: [String: SharedTripTask], today: TripDay, canEdit: Bool) -> some View {
        if let task = objects[entry.id] {
            TripTaskRow(
                entry: entry,
                today: today,
                canEdit: canEdit,
                toggle: { withAnimation { followUp = desk.toggle(task) } },
                edit: { destination = .edit(task) },
                delete: { withAnimation { desk.delete(task) } }
            )
        }
    }
}

private struct TripTaskRow: View {
    let entry: TripTaskEntry
    let today: TripDay
    let canEdit: Bool
    let toggle: () -> Void
    let edit: () -> Void
    let delete: () -> Void

    @Environment(\.openURL) private var openURL
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button(action: toggle) {
                Image(systemName: entry.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(entry.isDone ? AnyShapeStyle(.moduleAccent) : AnyShapeStyle(.secondary))
                    .frame(width: 24)
                    .contentShape(.rect.inset(by: layout == .tabs ? -10 : 0))
            }
            .buttonStyle(.plain)
            .disabled(!canEdit)
            .accessibilityLabel(entry.title)
            .accessibilityValue(entry.isDone ? "Arranged" : "Not arranged")
            .accessibilityHint(entry.isDone ? "Marks it not arranged" : "Ticks it off")

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .strikethrough(entry.isDone)
                    .foregroundStyle(entry.isDone ? .secondary : .primary)
                if let due = entry.dueText(on: today) {
                    Text(due)
                        .font(.caption)
                        .foregroundStyle(entry.isOverdue(on: today) ? AnyShapeStyle(.moduleWarning) : AnyShapeStyle(.secondary))
                }
                if !entry.notes.isEmpty {
                    Text(entry.notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            // A tap and not a Button: on the Mac a button keeps the mouse
            // press for itself, and the row couldn't be dragged into order.
            .onTapGesture(perform: edit)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { edit() }

            Image(systemName: entry.kind.symbolName)
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .accessibilityLabel(entry.kind.displayName)
        }
        // A delete isn't asked about, so a long swipe alone doesn't do it.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canEdit {
                Button("Delete", systemImage: "trash", action: delete)
                    .tint(.red)
            }
        }
        .contextMenu {
            if let url = TripText.webURL(entry.link) {
                Button("Open Link", systemImage: "safari") { openURL(url) }
            }
            if canEdit {
                Button(entry.isDone ? "Mark Not Arranged" : "Mark Arranged", systemImage: entry.isDone ? "arrow.uturn.backward" : "checkmark.circle", action: toggle)
                Button("Edit", systemImage: "pencil", action: edit)
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
            } else {
                Button("Details", systemImage: "info.circle", action: edit)
            }
        }
    }
}

/// The line the list ends in. Return adds what's typed and stays for the next
/// one; the icon says what kind it is, and picks another.
private struct AddTripTaskField: View {
    let trip: SharedTrip
    let startsFocused: Bool

    @Environment(\.managedObjectContext) private var context
    @Environment(\.tripPersistentContainer) private var container
    @Environment(\.scenePhase) private var scenePhase
    @State private var text = ""
    /// Nil goes by what's typed (`TripTaskKind.guess`).
    @State private var kind: TripTaskKind?
    @FocusState private var isFocused: Bool

    private var shownKind: TripTaskKind { kind ?? .guess(from: text) }

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("Kind", selection: Binding { shownKind } set: { kind = $0 }) {
                    ForEach(TripTaskKind.allCases) { kind in
                        Label(kind.displayName, systemImage: kind.symbolName).tag(kind)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: text.isEmpty && kind == nil ? "plus" : shownKind.symbolName)
                    .foregroundStyle(.moduleAccent)
                    .frame(width: 24, height: 24)
                    .contentShape(.rect)
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("Kind")
            .accessibilityValue(shownKind.displayName)

            // Vertical, so that on the phone Return is a line break in the text
            // and not the end of editing: a one-line field gives up the focus
            // on Return, and what was typed before it came back was lost.
            TextField("Add something to arrange", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .submitLabel(.next)
                .onChange(of: text) { _, typed in
                    let entry = TripTaskTyping.entry(typed)
                    guard typed != entry.rest else { return }
                    text = entry.rest
                    // On the next turn, so the field empties at once.
                    Task { add(entry.finished) }
                    // Return on an empty field is how to stop.
                    if entry.finished.isEmpty, entry.rest.isEmpty { isFocused = false }
                }
                // The Mac's Return, which does end editing.
                .onSubmit {
                    let isAdding = TripText.nonBlank(text) != nil
                    addWhatIsLeft()
                    if isAdding { isFocused = true }
                }
        }
        .onAppear { if startsFocused { isFocused = true } }
        // Whatever's left in the field is something meant to be written down:
        // on tapping elsewhere, closing the list, or leaving the app.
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
        guard TripText.nonBlank(title) != nil else { return }
        text = ""
        add([title])
    }

    private func add(_ titles: [String]) {
        guard !titles.isEmpty else { return }
        let desk = TripTaskDesk(trip: trip, context: context, container: container)
        withAnimation {
            for title in titles { desk.add(title, kind: kind) }
        }
        kind = nil
    }
}

struct TripTaskEditorView: View {
    let trip: SharedTrip
    let task: SharedTripTask

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.tripPersistentContainer) private var container

    @State private var draft: TripTaskDraft
    @State private var original: TripTaskDraft
    /// Kept while there's no due date, so switching it back on finds it again.
    @State private var date: Date

    init(trip: SharedTrip, task: SharedTripTask) {
        self.trip = trip
        self.task = task
        let draft = task.isGone ? TripTaskDraft() : TripTaskDraft(task)
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
        _date = State(initialValue: (draft.due ?? TripDay(.now)).date())
    }

    private var desk: TripTaskDesk { TripTaskDesk(trip: trip, context: context, container: container) }

    var body: some View {
        let canEdit = desk.canEdit && !task.isGone
        SheetStack {
            ModuleForm {
                Section {
                    TextField("What to arrange", text: $draft.title)
                    Picker("Kind", selection: $draft.kind) {
                        ForEach(TripTaskKind.allCases) { kind in
                            Label(kind.displayName, systemImage: kind.symbolName).tag(kind)
                        }
                    }
                }
                .disabled(!canEdit)

                Section {
                    Toggle("Due date", isOn: hasDue.animation())
                    if draft.due != nil {
                        DatePicker("Arrange by", selection: due, displayedComponents: .date)
                    }
                }
                .disabled(!canEdit)

                TripLinkSection(link: $draft.link, canEdit: canEdit)

                Section("Notes") {
                    TextField("Anything worth remembering", text: $draft.notes, axis: .vertical)
                        .lineLimit(3...8)
                }
                .disabled(!canEdit)

                if canEdit {
                    Section {
                        Button("Delete", role: .destructive) {
                            dismiss()
                            withAnimation { desk.delete(task) }
                        }
                    }
                }
            }
            .phonePage()
            .navigationTitle("To Arrange")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(canEdit ? "Cancel" : "Close", role: .cancel) { dismiss() }
                }
                if canEdit {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            withAnimation { desk.apply(draft, over: original, to: task) }
                            dismiss()
                        }
                        .fontWeight(.semibold)
                        .disabled(!draft.canSave)
                    }
                }
            }
            // A swipe down would throw away what was typed without a word.
            .interactiveDismissDisabled(draft != original)
        }
        .moduleTint()
    }

    private var hasDue: Binding<Bool> {
        Binding { draft.due != nil } set: { draft.due = $0 ? TripDay(date) : nil }
    }

    private var due: Binding<Date> {
        Binding { date } set: { picked in
            date = picked
            draft.due = TripDay(picked)
        }
    }
}

/// A link to type or paste, and to open once it is one.
struct TripLinkSection: View {
    @Binding var link: String
    var canEdit = true

    var body: some View {
        Section("Link") {
            TextField("Web page", text: $link)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(!canEdit)
            if let url = TripText.webURL(link) {
                Link(destination: url) { Label("Open Link", systemImage: "safari") }
            }
        }
    }
}
