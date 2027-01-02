import Core
import CoreData
import SwiftUI

/// The faces of one trip: segments in the Mac's toolbar, and on the phone a
/// floating pill of the first three, with the rest under its More.
///
/// Public so the Mac sidebar and Overview can open a trip on a given face —
/// the Overview's nearby-ideas tile opens straight onto Nearby.
public enum TripSection: String, CaseIterable, Identifiable, Sendable {
    case plan
    case ideas
    case nearby
    case map
    case codes
    case split

    public var id: String { rawValue }

    /// In the phone's pill; the others are under its More.
    static let pill: [TripSection] = [.plan, .map, .ideas]
    static let more: [TripSection] = [.nearby, .codes, .split]

    public var title: String {
        switch self {
        case .plan: "Plan"
        case .ideas: "Ideas"
        case .nearby: "Nearby"
        case .map: "Map"
        case .codes: "Codes"
        case .split: "Split"
        }
    }

    var symbolName: String {
        switch self {
        case .plan: "calendar"
        case .ideas: "lightbulb"
        case .nearby: "location"
        case .map: "map"
        case .codes: "ticket"
        case .split: "divide.circle"
        }
    }
}

/// What the trip screen can present over itself.
enum TripSheet: Identifiable {
    case newItem(day: Int)
    case item(SharedItineraryItem)
    case newFlight(day: Int)
    case flight(SharedFlight)
    case newBooking
    case booking(SharedBooking)
    case editTrip
    /// Review Plan: the plan check, and the model's verdict when it's on.
    case review
    /// Suggest Places around a day's stops, or the whole trip when nil.
    case suggestions(day: Int?)
    case newExpense
    case expense(SharedTripExpense)
    case settleUp
    case recordPayment(PaymentPrefill)
    case payment(SharedTripExpense)
    case people
    /// What's still to arrange, opened from the card at the top of Plan.
    case tasks

    var id: String {
        switch self {
        case .newItem(let day): "new-item-\(day)"
        case .item(let item): "item-\(item.objectID.hashValue)"
        case .newFlight(let day): "new-flight-\(day)"
        case .flight(let flight): "flight-\(flight.objectID.hashValue)"
        case .newBooking: "new-booking"
        case .booking(let booking): "booking-\(booking.objectID.hashValue)"
        case .editTrip: "edit-trip"
        case .review: "review"
        case .suggestions(let day): "suggestions-\(day ?? -1)"
        case .newExpense: "new-expense"
        case .expense(let expense): "expense-\(expense.objectID.hashValue)"
        case .settleUp: "settle-up"
        case .recordPayment(let prefill): "record-payment-\(prefill.id)"
        case .payment(let payment): "payment-\(payment.objectID.hashValue)"
        case .people: "people"
        case .tasks: "tasks"
        }
    }
}

struct TripDetailView: View {
    // NSManagedObject conforms to `ObservableObject`, not the newer `Observable`
    // macro protocol `@Bindable` requires on this SDK (it's `unavailable` for
    // ObservableObject types here) — `@ObservedObject` is Core Data's actual
    // equivalent, and nothing below binds through `$trip` anyway.
    @ObservedObject var trip: SharedTrip

    // Held outside when the Mac sidebar opened the trip, so the Overview can
    // open it on a given face; here otherwise.
    private let externalSection: Binding<TripSection>?
    @State private var ownSection: TripSection = .plan
    private var section: TripSection { externalSection?.wrappedValue ?? ownSection }
    private var sectionBinding: Binding<TripSection> { externalSection ?? $ownSection }
    @State private var selectedDay: Int
    @State private var weather: [DayWeather] = []
    @State private var sheet: TripSheet?

    @Environment(\.tripPersistentContainer) private var container
    @Environment(\.presentShareSheet) private var presentShareSheet
    @Environment(\.moduleLayout) private var layout
    @Environment(\.tripAdvisor) private var advisor
    @Environment(\.tripAdvisorEnabled) private var advisorEnabled
    /// The Mac's Ideas inspector beside Plan. On by default — the plan and
    /// what could still go on it are the two halves of deciding a day — and
    /// remembered once hidden with ⌥⌘I.
    @AppStorage("trips.showsIdeasInspector") private var showsIdeas = true
    // Read through `badgeStatus`: this device's last known answer at once,
    // looked up again off the main thread (`SharingStatusCache`). It was a
    // synchronous `fetchShares` on every body evaluation, thought cheap, but it
    // waits on the container's executor — the wait that deadlocked Share.
    private var sharingStatus: SharingStatus {
        guard let container else { return .notShared }
        return SharingStatusResolver.badgeStatus(for: trip, in: container)
    }
    private var canEdit: Bool {
        guard let container else { return true }
        return SharingStatusResolver.canEdit(trip, in: container)
    }

    init(trip: SharedTrip, section: Binding<TripSection>? = nil) {
        self.trip = trip
        externalSection = section
        _selectedDay = State(initialValue: TripDates.initialDay(for: trip))
    }

    /// Only on the Mac, only beside Plan: Ideas, Nearby and the rest are
    /// already about ideas or have no day to add them to.
    private var inspectorPresented: Binding<Bool> {
        Binding {
            layout == .sidebar && section == .plan && showsIdeas
        } set: { shown in
            // The inspector reports itself closed when switching away from
            // Plan hides it; that mustn't be remembered as a choice.
            if layout == .sidebar, section == .plan { showsIdeas = shown }
        }
    }

    var body: some View {
        Group {
            switch section {
            case .plan:
                TripPlanView(trip: trip, selectedDay: $selectedDay, weather: weather) { sheet = $0 }
            case .ideas:
                TripIdeasView(trip: trip) { sheet = $0 }
            case .nearby:
                if layout == .sidebar {
                    // A desktop has the width for both: where the ideas are
                    // beside how far each one is. On the phone Map is its own
                    // face, a tap away.
                    HStack(spacing: 0) {
                        TripMapView(trip: trip) { sheet = $0 }
                        Divider()
                        TripNearbyView(trip: trip) { sheet = $0 }
                            .frame(width: 380)
                    }
                } else {
                    TripNearbyView(trip: trip) { sheet = $0 }
                }
            case .map:
                TripMapView(trip: trip) { sheet = $0 }
            case .codes:
                TripCodesView(trip: trip) { sheet = $0 }
            case .split:
                TripSplitView(trip: trip, canEdit: canEdit) { sheet = $0 }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(TripPhoneChrome(section: sectionBinding))
        .navigationTitle(trip.title)
        .navigationBarTitleDisplayMode(.inline)
        .moduleSubtitle(subtitle)
        .modifier(IdeasInspectorChrome(isPresented: inspectorPresented) {
            TripIdeasInspector(trip: trip, day: selectedDay, weather: weather, canEdit: canEdit) { sheet = $0 }
                .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
        })
        .toolbar {
            if layout == .sidebar {
                ToolbarItem(placement: .principal) {
                    Picker("Section", selection: sectionBinding) {
                        ForEach(TripSection.allCases) { section in
                            Text(section.title).tag(section)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                if section == .split {
                    if canEdit {
                        BarItem {
                            Button {
                                sheet = .newExpense
                            } label: {
                                Label("Add Expense", systemImage: "plus.circle")
                            }
                            .keyboardShortcut("e", modifiers: [.command, .shift])
                            .help("Add an expense to this trip's split (⇧⌘E)")
                        }
                    }
                    BarItem {
                        Button {
                            sheet = .people
                        } label: {
                            Label("People", systemImage: "person.2")
                        }
                        .help("Who's on this trip's split")
                    }
                }
                if section == .plan {
                    BarItem {
                        reviewButton
                            .help("Check this trip's plan for overlaps, tight walks and busy days")
                    }
                    BarItem {
                        Button {
                            withAnimation { showsIdeas.toggle() }
                        } label: {
                            Label(showsIdeas ? "Hide Ideas" : "Show Ideas", systemImage: "sidebar.trailing")
                        }
                        .keyboardShortcut("i", modifiers: [.command, .option])
                        .help("Show or hide this trip's ideas (⌥⌘I)")
                    }
                }
            }
            if layout == .tabs {
                if canEdit {
                    BarItem { addMenu }
                }
                BarItem { optionsMenu }
            } else {
                ToolbarItemGroup(placement: .primaryAction) {
                    shareItinerary(label: Image(systemName: "square.and.arrow.up"))
                        .accessibilityLabel("Share trip as PDF")

                    Button(action: shareTrip) {
                        Image(systemName: "person.crop.circle.badge.plus")
                    }
                    .disabled(container == nil)
                    .accessibilityLabel("Share trip")

                    if canEdit { addMenu }
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .newItem(let day):
                ItemEditorView(trip: trip, item: nil, day: day)
            case .item(let item):
                ItemEditorView(trip: trip, item: item, day: item.dayIndex)
            case .newFlight(let day):
                FlightEditorView(trip: trip, flight: nil, day: day)
            case .flight(let flight):
                FlightEditorView(trip: trip, flight: flight, day: flight.dayIndex)
            case .newBooking:
                BookingEditorView(trip: trip, booking: nil)
            case .booking(let booking):
                BookingEditorView(trip: trip, booking: booking)
            case .editTrip:
                TripEditorView(trip: trip)
            case .review:
                TripReviewSheet(trip: trip, weather: weather, focusDay: selectedDay, canEdit: canEdit)
            case .suggestions(let day):
                PlaceSuggestionsSheet(trip: trip, weather: weather, canEdit: canEdit, scope: day.map(SuggestionScope.day) ?? .trip)
            case .newExpense:
                ExpenseEditorView(trip: trip, expense: nil)
            case .expense(let expense):
                ExpenseEditorView(trip: trip, expense: expense)
            case .settleUp:
                SettleUpView(trip: trip, canEdit: canEdit)
            case .recordPayment(let prefill):
                RecordPaymentView(trip: trip, payment: nil, prefill: prefill)
            case .payment(let payment):
                RecordPaymentView(trip: trip, payment: payment, prefill: nil)
            case .people:
                TripPeopleSheet(trip: trip, canEdit: canEdit)
            case .tasks:
                TripTasksSheet(trip: trip)
            }
        }
        // Loads the model while the plan is being read, so a Review Plan tap
        // gets its first words sooner (the research spike: first text in 1.4 s
        // prewarmed against 3.4 s cold). Only when the setting is on and the
        // model can run — off means nothing reaches the model at all.
        .task(id: section == .plan && advisor.availability(isEnabled: advisorEnabled) == .available) {
            if section == .plan, advisor.availability(isEnabled: advisorEnabled) == .available {
                advisor.prewarm()
            }
        }
        .loadsWeather(for: trip, into: $weather)
        .onChange(of: trip.dates.dayCount) { _, count in
            // A shortened trip must not leave the strip pointing past its end.
            selectedDay = min(selectedDay, count - 1)
        }
    }

    private var addMenu: some View {
        Menu {
            // On Split it's what the menu is for, so it comes first; elsewhere
            // it waits at the bottom.
            if section == .split {
                addExpenseButton
                Divider()
            }
            Button {
                sheet = .newItem(day: selectedDay)
            } label: {
                Label("Add to Plan", systemImage: "mappin.and.ellipse")
            }
            Button {
                sheet = .newItem(day: SharedItineraryItem.unassignedDayIndex)
            } label: {
                Label("Add Idea", systemImage: "lightbulb")
            }
            Button {
                sheet = .newFlight(day: selectedDay)
            } label: {
                Label("Add Flight", systemImage: "airplane")
            }
            Button {
                sheet = .newBooking
            } label: {
                Label("Add Booking", systemImage: "ticket")
            }
            if section != .split {
                addExpenseButton
            }
            if layout == .sidebar {
                Divider()
                editTripButton
            }
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel("Add to this trip")
    }

    /// What's done to the trip itself, on the phone. Its dates and who it's
    /// shared with head the menu: they were in the header the pill replaced.
    private var optionsMenu: some View {
        Menu {
            Section(subtitle) {
                reviewButton
                if canEdit { editTripButton }
            }
            Section {
                Button("Share with People", systemImage: "person.crop.circle.badge.plus", action: shareTrip)
                    .disabled(container == nil)
                shareItinerary(label: Label("Share as PDF", systemImage: "square.and.arrow.up"))
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Trip options")
    }

    private var editTripButton: some View {
        Button {
            sheet = .editTrip
        } label: {
            Label("Edit Trip", systemImage: "pencil")
        }
    }

    private func shareItinerary(label: some View) -> some View {
        ShareLink(
            item: ItineraryFile(document: ItineraryDocument(trip: trip, weather: weather)),
            preview: SharePreview("\(trip.title) itinerary", image: Image(systemName: "doc.richtext"))
        ) { label }
    }

    private func shareTrip() {
        if let container {
            presentShareSheet(ShareSheetRequest(object: trip, container: container))
        }
    }

    private var addExpenseButton: some View {
        Button {
            sheet = .newExpense
        } label: {
            Label("Add Expense", systemImage: "creditcard")
        }
    }

    /// Sparkles only when the model is part of it: with the setting off, or
    /// no Apple Intelligence here, Review Plan is the plain check and says so
    /// with a plain checklist.
    private var reviewButton: some View {
        Button {
            sheet = .review
        } label: {
            Label(
                "Review Plan",
                systemImage: advisor.availability(isEnabled: advisorEnabled).offersAssistant ? "sparkles" : "checklist"
            )
        }
        .accessibilityLabel("Review Plan")
    }

    /// "Italy · 6–14 Jun · Day 3 of 9 · Shared with Sam": under the title in
    /// the Mac's toolbar, and over the phone's options menu.
    private var subtitle: String {
        if section == .split, layout == .sidebar {
            return splitSubtitle
        }
        let dates = trip.dates
        return [trip.destination, ItineraryFormat.dateRange(dates), TripOverview.dayOfTrip(dates) ?? "", sharingStatus.tripBadgeLabel ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    /// "€1,116.40 · 4 people" on the Mac's Split face. Read off the trip's
    /// relationships rather than fetched: this is only the title bar, and it
    /// catches up with an edited amount at the next redraw.
    private var splitSubtitle: String {
        let (_, people) = SplitSnapshot.people(of: trip, in: container, rows: trip.personRecords)
        return SplitWording(people: people).subtitle(ledger: trip.ledger(people: people))
    }
}

/// The Ideas inspector exists only in the Mac's sidebar layout. Attached on the
/// phone too, even never presented, it froze every trip: opening one re-ran
/// TripDetailView's body in a loop at 100% CPU until the watchdog killed the
/// app (0x8BADF00D), on TestFlight build 14.
private struct IdeasInspectorChrome<Inspector: View>: ViewModifier {
    let isPresented: Binding<Bool>
    @ViewBuilder let inspector: () -> Inspector
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        switch layout {
        case .tabs: content
        case .sidebar: content.inspector(isPresented: isPresented, content: inspector)
        }
    }
}

/// The phone's pill of faces, floating over whichever one is showing. As an
/// inset rather than an overlay, so a list's last row scrolls clear of it while
/// the map still runs edge to edge beneath.
private struct TripPhoneChrome: ViewModifier {
    let section: Binding<TripSection>
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        switch layout {
        case .tabs:
            content
                .lookPage()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    SectionPill(selection: section, items: TripSection.pill.map(item), more: TripSection.more.map(item))
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                        .frame(maxWidth: .infinity)
                }
        case .sidebar:
            content
        }
    }

    private func item(_ section: TripSection) -> SectionPill<TripSection>.Item {
        .init(section, title: section.title, systemImage: section.symbolName)
    }
}
