import Core
import CoreData
import SwiftUI

struct TripListView: View {
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.tripPersistentContainer) private var container

    // Only the archive flag is filtered in the fetch. The phase can't be: an
    // `NSPredicate` on dates captures "today" when the view is built, so a list
    // left open across midnight would keep a finished trip in progress. The
    // grouping happens in Swift below, fresh on every redraw.
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \SharedTrip.startDate, ascending: true)],
        predicate: NSPredicate(format: "isArchived == NO")
    )
    private var trips: FetchedResults<SharedTrip>
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \SharedTrip.startDate, ascending: false)],
        predicate: NSPredicate(format: "isArchived == YES")
    )
    private var archived: FetchedResults<SharedTrip>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedTripWish.sortOrder, ascending: true)])
    private var wishes: FetchedResults<SharedTripWish>
    @FetchRequest(sortDescriptors: []) private var wishLists: FetchedResults<SharedTripWishList>

    @State private var showingAdd = false
    @State private var showingAddWish = false
    /// The Mac grid's opened group of trip ideas; the phone's rows push theirs.
    @State private var openedLength: TripLength?
    @State private var pendingDelete: SharedTrip?
    /// The trip the phone has pushed.
    @State private var opened: SharedTrip?
    @State private var showingArchived = false
    @Environment(\.moduleLayout) private var layout

    /// Opens a trip somewhere other than this stack. The Mac sidebar lists
    /// the trips too, and a trip pushed here left the sidebar's row for it
    /// unselected; it passes a handler that selects that row instead. Nil
    /// pushes, as the phone always has.
    private let onOpen: ((SharedTrip) -> Void)?

    init(onOpen: ((SharedTrip) -> Void)? = nil) {
        self.onOpen = onOpen
    }

    var body: some View {
        NavigationStack {
            // Re-read the clock once a minute, so "In progress" moves on at
            // midnight without anyone touching the screen.
            TimelineView(.everyMinute) { context in
                content(groups: TripGroups(Array(trips), asOf: context.date), now: context.date)
            }
            .refreshesFromCloud()
            .navigationTitle("Trips")
            .moduleScreen()
            .toolbar {
                BarItem {
                    Menu {
                        Button("New Trip", systemImage: "suitcase") { showingAdd = true }
                        if canAddWish(to: wishLists, in: container) {
                            Button("New Trip Idea", systemImage: "lightbulb") { showingAddWish = true }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add")
                }
            }
            .sheet(isPresented: $showingAdd) {
                TripEditorView(trip: nil)
            }
            .sheet(isPresented: $showingAddWish) {
                TripWishEditorView(wish: nil)
            }
            .navigationDestination(for: SharedTrip.self) { trip in
                TripDetailView(trip: trip)
            }
            .confirmationDialog(
                "Delete \(pendingDelete?.title ?? "trip")?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete Trip", role: .destructive) {
                    if let trip = pendingDelete {
                        modelContext.delete(trip)
                        try? modelContext.saveIfNeeded()
                    }
                    pendingDelete = nil
                }
            } message: {
                Text("Its plan, flights, codes and to-dos are deleted with it, on every device. Archive it instead to keep them.")
            }
        }
    }

    @ViewBuilder
    private func content(groups: TripGroups, now: Date) -> some View {
        let shelf = TripWishShelf(wishes)
        let hasNoTrips = groups.isEmpty && archived.isEmpty
        if layout == .sidebar {
            MacTripsGrid(
                groups: groups,
                wishes: shelf,
                addTrip: hasNoTrips ? { showingAdd = true } : nil,
                archivedCount: archived.count,
                now: now,
                open: { onOpen?($0) },
                canEdit: canEdit,
                archive: archive,
                delete: { pendingDelete = $0 },
                showArchived: { showingArchived = true },
                openWishes: { openedLength = $0 }
            )
            .navigationDestination(item: $openedLength) { TripWishListView(length: $0) }
            .navigationDestination(isPresented: $showingArchived) { ArchivedTripsView() }
        } else {
            phone(TripsPage(groups), shelf: shelf, hasNoTrips: hasNoTrips, now: now)
            .navigationDestination(for: TripLength.self) { TripWishListView(length: $0) }
        }
    }

    private func phone(_ page: TripsPage, shelf: TripWishShelf, hasNoTrips: Bool, now: Date) -> some View {
        CardPage {
            if hasNoTrips {
                EmptyStateCard("No trips yet", message: "Flights, plans and bookings in one place.", button: "Add a trip") { showingAdd = true }
            }
            if let lead = page.lead {
                HomeTileView(TripTrackerModule.homeTile(for: lead, asOf: now), size: .top, name: lead.title) { _ in open(lead) }
                    .contextMenu { menu(lead) }
            }
            if !page.inProgress.isEmpty {
                CardGroup("Also under way") { ForEach(page.inProgress) { row($0, now: now) } }
            }
            if !page.upcoming.isEmpty {
                CardGroup("Later") { ForEach(page.upcoming) { row($0, now: now) } }
            }
            CardGroup("Trip ideas", inset: 38) {
                ForEach(shelf.groups) { group in
                    NavigationLink(value: group.length) {
                        TripWishGroupRow(group: group).padding(.vertical, 12).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            } trailing: {
                ShareTripWishesButton()
                    .labelStyle(.iconOnly)
                    .lookFont(18)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                    .padding(.vertical, -12)
            }
            TripWishSharingNote(explains: false).padding(.horizontal, 4)
            if !page.finished.isEmpty {
                CardGroup("Been") { ForEach(page.finished) { row($0, now: now) } }
            }
            if !archived.isEmpty {
                NavigationLink {
                    ArchivedTripsView()
                } label: {
                    RowCard { LookRow("Archived", systemImage: "archivebox", value: "\(archived.count)") }
                }
                .buttonStyle(.pressable)
            }
        }
        .navigationDestination(item: $opened) { TripDetailView(trip: $0) }
    }

    private func open(_ trip: SharedTrip) {
        if let onOpen { onOpen(trip) } else { opened = trip }
    }

    private func row(_ trip: SharedTrip, now: Date) -> some View {
        Button { open(trip) } label: { TripRow(trip: trip, now: now) }
            .buttonStyle(.plain)
            .contextMenu { menu(trip) }
            .swipeActions(edge: .trailing) {
                // Read-only participants get no destructive or archiving swipe
                // at all — same reasoning as hiding the "+" menu in
                // TripDetailView.
                if canEdit(trip) {
                    Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = trip }
                    Button("Archive", systemImage: "archivebox") { archive(trip) }.tint(Look.ring)
                }
            }
    }

    @ViewBuilder
    private func menu(_ trip: SharedTrip) -> some View {
        Button("Open", systemImage: "arrow.up.forward.app") { open(trip) }
        if canEdit(trip) {
            Divider()
            Button("Archive", systemImage: "archivebox") { archive(trip) }
            Button("Delete…", systemImage: "trash", role: .destructive) { pendingDelete = trip }
        }
    }

    private func archive(_ trip: SharedTrip) {
        trip.isArchived = true
        try? modelContext.saveIfNeeded()
    }

    private func canEdit(_ trip: SharedTrip) -> Bool {
        guard let container else { return true }
        return SharingStatusResolver.canEdit(trip, in: container)
    }
}

/// Above the Mac's trip ideas while there isn't a trip yet, archived ones included.
struct NoTripsView: View {
    let add: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("No trips", systemImage: "suitcase")
        } description: {
            Text("Add a trip and plan its days, pin its places and keep its booking codes in one place.")
        } actions: {
            Button("Add Trip", action: add)
                .modulePrimaryAction()
        }
    }
}

// MARK: - Rows

/// One trip: where, when, what's left to arrange, and how far off it is. The
/// year and how much was seen, once it's over.
struct TripRow: View {
    @ObservedObject var trip: SharedTrip
    let now: Date

    @Environment(\.tripPersistentContainer) private var container
    @Environment(\.dynamicTypeSize) private var typeSize
    private var sharingLabel: String? {
        guard let container else { return nil }
        return SharingStatusResolver.badgeStatus(for: trip, in: container).tripBadgeLabel
    }

    var body: some View {
        // A trip deleted from under its row still draws once more.
        if !trip.isGone {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    RowText(trip.title, detail: detail)
                    TripToArrangeLabel(trip: trip, now: now)
                        .lookFont(14, relativeTo: .subheadline)
                        .foregroundStyle(Look.secondary)
                    if let sharingLabel {
                        Label(sharingLabel, systemImage: "person.2.fill")
                            .lookFont(13, relativeTo: .footnote)
                            .foregroundStyle(Look.secondary)
                    }
                }
                Text(TripsPage.value(trip, asOf: now))
                    .lookFont(17, .semibold, tracking: -0.2)
                    .monospacedDigit()
                    .foregroundStyle(Look.ink)
                    .layoutPriority(1)
            }
            .padding(.vertical, 12)
            .frame(minHeight: 66)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
    }

    private var detail: String {
        var parts = [trip.destination, ItineraryFormat.dateRange(trip.dates)]
        if trip.dates.phase(asOf: now) == .finished, !trip.places.isEmpty { parts[1] = counted(trip.places.count, "place") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct ArchivedTripRow: View {
    let trip: SharedTrip

    @Environment(\.tripPersistentContainer) private var container
    private var sharingLabel: String? {
        guard let container else { return nil }
        return SharingStatusResolver.badgeStatus(for: trip, in: container).tripBadgeLabel
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(trip.title)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                    if let sharingLabel {
                        Label(sharingLabel, systemImage: "person.2.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .labelStyle(.titleAndIcon)
                    }
                }
                Text([trip.destination, trip.startDate.formatted(.dateTime.year())]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if !trip.places.isEmpty {
                Text(counted(trip.places.count, "place"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct ArchivedTripsView: View {
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.tripPersistentContainer) private var container
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \SharedTrip.startDate, ascending: false)],
        predicate: NSPredicate(format: "isArchived == YES")
    )
    private var trips: FetchedResults<SharedTrip>

    var body: some View {
        ModuleList {
            ForEach(trips) { trip in
                NavigationLink(value: trip) {
                    ArchivedTripRow(trip: trip)
                }
                .swipeActions(edge: .leading) {
                    if canEdit(trip) {
                        Button {
                            trip.isArchived = false
                            try? modelContext.saveIfNeeded()
                        } label: {
                            Label("Unarchive", systemImage: "tray.and.arrow.up")
                        }
                        .moduleTint()
                    }
                }
            }
            .onDelete { offsets in
                for index in offsets where canEdit(trips[index]) {
                    modelContext.delete(trips[index])
                }
                try? modelContext.saveIfNeeded()
            }
        }
        .overlay {
            if trips.isEmpty {
                ContentUnavailableView("Nothing archived", systemImage: "archivebox")
            }
        }
        .phonePage()
        .navigationTitle("Archived")
    }

    private func canEdit(_ trip: SharedTrip) -> Bool {
        guard let container else { return true }
        return SharingStatusResolver.canEdit(trip, in: container)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
