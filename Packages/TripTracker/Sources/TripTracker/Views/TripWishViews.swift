import Core // Also stands in on macOS for the iOS-only SwiftUI API below.
import CoreData
import SwiftUI

/// One length's row in the trip list: its name, its first few ideas, how many.
struct TripWishGroupRow: View {
    let group: TripWishShelf.Group

    var body: some View {
        HStack(spacing: 12) {
            TripWishIcon(length: group.length)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.length.groupName)
                    .fontWeight(.semibold)
                Text(group.summary())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(group.entries.count, format: .number)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel(counted(group.entries.count, "idea"))
        }
        .accessibilityElement(children: .combine)
    }
}

struct TripWishIcon: View {
    let length: TripLength

    var body: some View {
        Image(systemName: length.symbolName)
            .font(.subheadline)
            .foregroundStyle(TripTrackerModule.accent.color)
            .frame(width: 34, height: 34)
            .background(TripTrackerModule.accent.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))
            .accessibilityHidden(true)
    }
}

/// The ideas of one length, in the order they've been put in.
struct TripWishListView: View {
    let length: TripLength

    private enum Destination: Identifiable {
        case new
        case edit(SharedTripWish)
        case plan(SharedTripWish)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let wish): "edit-\(wish.objectID.hashValue)"
            case .plan(let wish): "plan-\(wish.objectID.hashValue)"
            }
        }
    }

    @Environment(\.managedObjectContext) private var context
    @Environment(\.tripPersistentContainer) private var container

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedTripWish.sortOrder, ascending: true)])
    private var wishes: FetchedResults<SharedTripWish>
    @FetchRequest(sortDescriptors: []) private var lists: FetchedResults<SharedTripWishList>
    @State private var destination: Destination?

    private var desk: TripWishDesk { TripWishDesk(context: context, container: container) }

    var body: some View {
        let entries = TripWishShelf(wishes).entries(length)
        let objects = Dictionary(wishes.filter { !$0.isGone }.map { ($0.rowID, $0) }, uniquingKeysWith: { first, _ in first })
        let canAdd = canAddWish(to: lists, in: container)
        List {
            ForEach(entries) { entry in
                if let wish = objects[entry.id] {
                    row(entry, wish)
                }
            }
            .onMove { source, target in
                withAnimation { desk.move(in: length, from: source, to: target) }
            }
            if !entries.isEmpty {
                Section {} footer: { TripWishSharingNote() }
            }
        }
        .readableWidthInSidebar()
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView {
                    Label("No \(length.groupName.lowercased()) yet", systemImage: length.symbolName)
                } description: {
                    Text("Keep somewhere you'd like to go here, and plan it when you have the dates.")
                } actions: {
                    if canAdd {
                        Button("Add Trip Idea") { destination = .new }
                            .primaryActionStyle(tint: TripTrackerModule.accent.color)
                    }
                }
            }
        }
        .refreshesFromCloud()
        .navigationTitle(length.groupName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { ShareTripWishesButton() }
            if canAdd {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        destination = .new
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New trip idea")
                }
            }
        }
        .sheet(item: $destination) { destination in
            switch destination {
            case .new: TripWishEditorView(wish: nil, length: length)
            case .edit(let wish): TripWishEditorView(wish: wish, length: length)
            case .plan(let wish): TripEditorView(trip: nil, planning: wish)
            }
        }
    }

    private func row(_ entry: TripWishEntry, _ wish: SharedTripWish) -> some View {
        let isEditable = desk.isEditable(wish)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .fontWeight(.semibold)
                if !entry.detail.isEmpty {
                    Text(entry.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            // A tap and not a Button, so the row can be dragged by its title
            // on the Mac.
            .onTapGesture { destination = .edit(wish) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { destination = .edit(wish) }

            Button {
                destination = .plan(wish)
            } label: {
                Image(systemName: "calendar.badge.plus")
                    .font(.body)
                    .foregroundStyle(TripTrackerModule.accent.color)
                    .frame(width: 36, height: 36)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Plan \(entry.title)")
            .help("Plan This Trip")
        }
        .padding(.vertical, 2)
        .moveDisabled(!isEditable)
        .swipeActions(edge: .leading) {
            Button("Plan", systemImage: "calendar.badge.plus") { destination = .plan(wish) }
                .tint(TripTrackerModule.accent.color)
        }
        // A delete isn't asked about, so a long swipe alone doesn't do it.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if isEditable {
                Button("Delete", systemImage: "trash") { withAnimation { desk.delete(wish) } }
                    .tint(.red)
            }
        }
        .contextMenu {
            Button("Plan This Trip", systemImage: "calendar.badge.plus") { destination = .plan(wish) }
            if isEditable {
                Menu("Move to", systemImage: "arrow.right") {
                    ForEach(TripLength.allCases.filter { $0 != length }) { other in
                        Button(other.groupName, systemImage: other.symbolName) {
                            withAnimation { desk.move(wish, to: other) }
                        }
                    }
                }
                Button("Edit", systemImage: "pencil") { destination = .edit(wish) }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) { withAnimation { desk.delete(wish) } }
            }
        }
    }
}

/// Writes down a trip idea, or edits one when given it. One in a list shared
/// view-only opens to read.
struct TripWishEditorView: View {
    let wish: SharedTripWish?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.tripPersistentContainer) private var container

    @State private var draft: TripWishDraft
    @State private var original: TripWishDraft
    @State private var search = PlaceSearch(kinds: .address)

    init(wish: SharedTripWish?, length: TripLength = .weekend) {
        self.wish = wish
        let draft = if let wish, !wish.isGone { TripWishDraft(wish) } else { TripWishDraft(length: length) }
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
    }

    private var desk: TripWishDesk { TripWishDesk(context: context, container: container) }
    private var canEdit: Bool { wish.map(desk.isEditable) ?? true }

    var body: some View {
        let canEdit = canEdit
        SheetStack {
            Form {
                Section {
                    TextField("Trip name", text: $draft.title)
                        .textInputAutocapitalization(.words)
                }
                .disabled(!canEdit)

                Section("Destination") {
                    if draft.destination.isEmpty {
                        PlaceSearchRows(prompt: "Search for a city or region", search: search) { draft.pick($0) }
                    } else {
                        HStack {
                            Label(draft.destination, systemImage: draft.latitude == nil ? "mappin.slash" : "mappin.and.ellipse")
                            Spacer()
                            Button("Change") { draft.clearPlace() }
                                .font(.subheadline)
                        }
                    }
                }
                .disabled(!canEdit)

                Section("Length") {
                    Picker("Length", selection: $draft.length) {
                        ForEach(TripLength.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .disabled(!canEdit)

                TripLinkSection(link: $draft.link, canEdit: canEdit)

                Section("Notes") {
                    TextField("Anything worth remembering", text: $draft.notes, axis: .vertical)
                        .lineLimit(3...8)
                }
                .disabled(!canEdit)

                if let wish, canEdit {
                    Section {
                        Button("Delete Trip Idea", role: .destructive) {
                            dismiss()
                            withAnimation { desk.delete(wish) }
                        }
                    }
                }
            }
            .navigationTitle(wish == nil ? "New Trip Idea" : canEdit ? "Edit Trip Idea" : "Trip Idea")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(canEdit ? "Cancel" : "Close", role: .cancel) { dismiss() }
                }
                if canEdit {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(wish == nil ? "Add" : "Save", action: save)
                            .fontWeight(.semibold)
                            .disabled(!draft.canSave)
                    }
                }
            }
            .interactiveDismissDisabled(draft != original)
        }
        .tint(TripTrackerModule.accent.color)
    }

    private func save() {
        withAnimation {
            if let wish { desk.apply(draft, over: original, to: wish) } else { desk.add(draft) }
        }
        dismiss()
    }
}
