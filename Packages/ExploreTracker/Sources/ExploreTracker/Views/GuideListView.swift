import Core
import CoreData
import MapKit
import SwiftUI

struct GuideListView: View {
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.explorePersistentContainer) private var container
    @Environment(\.presentShareSheet) private var presentShareSheet
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedGuide.createdAt, ascending: false)])
    private var guideResults: FetchedResults<SharedGuide>
    private var guides: [SharedGuide] { Array(guideResults) }
    /// Fetched here rather than looked up per guide so a pin made on another
    /// of this person's devices re-sorts the list the moment it's imported.
    @FetchRequest(sortDescriptors: [])
    private var pinResults: FetchedResults<GuidePin>

    @State private var showingNewGuide = false
    @State private var pendingDeletion: GuideSummary?
    @State private var opened: SharedGuide?
    @Environment(\.moduleLayout) private var layout

    private var summaries: [GuideSummary] {
        GuideSummary.all(guides, pinDates: GuidePins.earliestPinDates(pinResults))
    }
    private var pins: GuidePins { GuidePins(context: modelContext, container: container) }

    var body: some View {
        NavigationStack {
            Group {
                if layout == .tabs {
                    phone
                } else if guides.isEmpty {
                    ContentUnavailableView {
                        Label("No guides", systemImage: "map")
                    } description: {
                        Text("A guide is a list of places — somewhere to eat, something to see, something to do. Start one for a city or a neighbourhood.")
                    } actions: {
                        Button("New Guide") { showingNewGuide = true }
                            .modulePrimaryAction()
                    }
                    .scrollsForRefresh()
                } else {
                    MacGuidesGrid(
                        summaries: summaries,
                        guide: guide(for:),
                        open: { opened = $0 }
                    ) { guide, summary in
                        AnyView(Group {
                            Button("Open", systemImage: "arrow.up.forward.app") { opened = guide }
                            pinButton(for: guide, isPinned: summary.isPinned)
                            if let container {
                                Button("Share Guide", systemImage: "person.crop.circle.badge.plus") {
                                    presentShareSheet(ShareSheetRequest(object: guide, container: container))
                                }
                            }
                            Divider()
                            Button("Delete Guide", systemImage: "trash", role: .destructive) {
                                pendingDeletion = summary
                            }
                        })
                    }
                }
            }
            .refreshesFromCloud()
            .navigationTitle("Guides")
            .moduleScreen()
            .navigationDestination(item: $opened) { GuideDetailView(guide: $0) }
            .debugOpensFirstItem { opened = guides.first }
            .toolbar {
                BarItem {
                    Button {
                        showingNewGuide = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New guide")
                }
            }
            .sheet(isPresented: $showingNewGuide) {
                GuideFormView(guide: nil)
            }
            // A swipe can't be undone and a guide can hold dozens of places,
            // so deleting one always asks first.
            .confirmationDialog(
                deletionTitle,
                isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
                ),
                titleVisibility: .visible,
                presenting: pendingDeletion
            ) { summary in
                Button("Delete Guide", role: .destructive) {
                    if let guide = guide(for: summary) {
                        // A pin has no relationship to cascade through (see
                        // `GuidePin`), so it's removed by hand or it outlives
                        // its guide forever.
                        pins.setPinned(false, guide)
                        modelContext.delete(guide)
                        try? modelContext.saveIfNeeded()
                    }
                    pendingDeletion = nil
                }
            } message: { summary in
                Text(summary.placeCount == 0
                     ? "This guide has no places yet."
                     : "Its \(counted(summary.placeCount, "place")) will be deleted too.")
            }
        }
    }

    /// The guide with something left to try leads; the rest are a tap below it.
    private var phone: some View {
        let summaries = summaries
        let lead = ExploreTile.lead(summaries)
        let rest = summaries.filter { $0.id != lead?.id }
        return CardPage {
            if summaries.isEmpty {
                EmptyStateCard("No guides yet", message: "A guide is a list of places: somewhere to eat, something to see, something to do. Start one for a city or a neighbourhood.", button: "Start a guide") { showingNewGuide = true }
            }
            if let lead, let guide = guide(for: lead) {
                HomeTileView(ExploreTile.tile(lead), size: .top, name: lead.name) { _ in opened = guide }
                    .contextMenu { menu(guide, summary: lead) }
            }
            if !rest.isEmpty {
                CardGroup(lead == nil ? "Guides" : "More guides", inset: 66) {
                    ForEach(rest) { summary in
                        if let guide = guide(for: summary) { row(guide, summary: summary) }
                    }
                }
            }
            // The rows carry weather, and WeatherKit's terms want its credit
            // wherever its data is shown — gated as Trips does, on there being
            // anywhere to fetch it for.
            if rest.contains(where: { $0.region != nil }) {
                WeatherAttributionView().padding(.horizontal, 4)
            }
        }
    }

    private func row(_ guide: SharedGuide, summary: GuideSummary) -> some View {
        Button { opened = guide } label: {
            GuideCard(guide: guide, summary: summary, points: guide.allPlaces.compactMap(\.point))
                .padding(.vertical, 10)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { menu(guide, summary: summary) }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Red explicitly: a tint set on the module otherwise wins, and
            // delete looked like any other action.
            Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = summary }
                .tint(Look.red)
        }
        .swipeActions(edge: .leading) {
            pinButton(for: guide, isPinned: summary.isPinned).tint(Look.blue)
        }
    }

    @ViewBuilder
    private func menu(_ guide: SharedGuide, summary: GuideSummary) -> some View {
        pinButton(for: guide, isPinned: summary.isPinned)
        if let container {
            Button("Share Guide", systemImage: "person.crop.circle.badge.plus") {
                presentShareSheet(ShareSheetRequest(object: guide, container: container))
            }
        }
        Button("Delete Guide", systemImage: "trash", role: .destructive) { pendingDeletion = summary }
    }

    private var deletionTitle: String {
        pendingDeletion.map { "Delete “\($0.name)”?" } ?? "Delete guide?"
    }

    /// Offered on every guide, shared read-only ones included — a pin is this
    /// person's own record, not an edit to the guide.
    private func pinButton(for guide: SharedGuide, isPinned: Bool) -> some View {
        Button(
            isPinned ? "Unpin" : "Pin",
            systemImage: isPinned ? "pin.slash" : "pin"
        ) {
            withAnimation { pins.setPinned(!isPinned, guide) }
            try? modelContext.saveIfNeeded()
        }
    }

    private func guide(for summary: GuideSummary) -> SharedGuide? {
        guides.first { $0.objectID == summary.id }
    }
}

/// One guide in the phone's list: a small map of its places, its name and
/// counts, and the weather there. What leads the list is the guide with
/// something left to try (`ExploreTile.lead`): the first one used to be a
/// large card purely because it was the newest, which read as featured for no
/// reason. Pinned guides sort to the top and carry a pin.
struct GuideCard: View {
    let guide: SharedGuide
    let summary: GuideSummary
    let points: [GeoPoint]

    @Environment(\.explorePersistentContainer) private var container
    private var sharingLabel: String? {
        guard let container else { return nil }
        return SharingStatusResolver.badgeStatus(for: guide, in: container).guideBadgeLabel
    }

    var body: some View {
        HStack(spacing: 14) {
            GuideMapThumbnail(region: summary.region, points: points)
                .frame(width: 52, height: 52)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                RowText(summary.name, detail: summary.detailLine)
                if summary.isPinned || sharingLabel != nil {
                    HStack(spacing: 10) {
                        if summary.isPinned { Label("Pinned", systemImage: "pin.fill") }
                        if let sharingLabel { Label(sharingLabel, systemImage: "person.2.fill") }
                    }
                    .lookFont(13, relativeTo: .footnote)
                    .foregroundStyle(Look.secondary)
                }
            }
            GuideWeatherChip(point: summary.region?.center, compact: true)
                .fixedSize()
        }
    }
}

/// A still picture of where a guide's places are. The map takes no touches —
/// in a list row it would swallow the tap meant to open the guide.
struct GuideMapThumbnail: View {
    let region: GuideRegion?
    let points: [GeoPoint]
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        if let region {
            Map(position: .constant(.region(region.coordinateRegion)), interactionModes: []) {
                ForEach(points, id: \.self) { point in
                    Annotation("", coordinate: point.coordinate) {
                        Circle()
                            .fill(layout == .tabs ? Look.blue : ExploreTrackerModule.accent.color)
                            .stroke(.white, lineWidth: 1.5)
                            .frame(width: 8, height: 8)
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            ZStack {
                Rectangle().fill(.fill.tertiary)
                Image(systemName: "map")
                    .foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
        }
    }
}
