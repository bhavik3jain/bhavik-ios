import Core
import CoreData
import SwiftUI

/// Adds a trip, or edits one when given it.
struct TripEditorView: View {
    let trip: SharedTrip?
    /// The trip idea this new trip is being planned from. It fills in the
    /// form, and goes only when the trip is saved: Cancel leaves it as it was.
    let wish: SharedTripWish?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.tripPersistentContainer) private var container

    @State private var draft: TripDraft
    @State private var search = PlaceSearch(kinds: .address)
    @State private var anchor: ItineraryReschedule.Anchor = .moveWithTrip
    @State private var stranded: ItineraryReschedule.Stranding?

    init(trip: SharedTrip?, planning wish: SharedTripWish? = nil) {
        self.trip = trip
        self.wish = wish
        let draft = if let trip {
            TripDraft(trip)
        } else if let wish, !wish.isGone {
            TripDraft(planning: wish)
        } else {
            TripDraft()
        }
        _draft = State(initialValue: draft)
    }

    // A new trip (`trip == nil`) has no share yet, so it's always editable —
    // only an existing, possibly-shared trip can be read-only.
    private var canEditShare: Bool {
        guard let trip, let container else { return true }
        return SharingStatusResolver.canEdit(trip, in: container)
    }
    private var canSave: Bool { !draft.title.trimmingCharacters(in: .whitespaces).isEmpty && canEditShare }

    /// What the new dates do to an existing trip's plan. Nil for a new trip,
    /// which has none.
    private var reschedule: ItineraryReschedule? {
        guard let trip else { return nil }
        return ItineraryReschedule(from: trip.dates, to: TripDates(start: draft.startDate, end: draft.endDate), anchor: anchor)
    }

    private var hasPlan: Bool {
        guard let trip else { return false }
        return !(trip.items ?? []).isEmpty || !(trip.flights ?? []).isEmpty || !(trip.bookings ?? []).isEmpty
    }

    var body: some View {
        SheetStack {
            ModuleForm {
                Section {
                    TextField("Trip name", text: $draft.title)
                        .textInputAutocapitalization(.words)
                }

                Section {
                    if draft.destination.isEmpty {
                        PlaceSearchRows(prompt: "Search for a city or region", search: search) { place in
                            draft.destination = place.destination
                            draft.latitude = place.latitude
                            draft.longitude = place.longitude
                            if draft.title.trimmingCharacters(in: .whitespaces).isEmpty {
                                draft.title = place.name
                            }
                        }
                    } else {
                        HStack {
                            Label(draft.destination, systemImage: draft.latitude == nil ? "mappin.slash" : "mappin.and.ellipse")
                            Spacer()
                            Button("Change") {
                                draft.destination = ""
                                draft.latitude = nil
                                draft.longitude = nil
                            }
                            .font(.subheadline)
                        }
                    }
                } header: {
                    Text("Destination")
                } footer: {
                    Text("Picking a place from the list gives the trip a location, which is what its weather comes from.")
                }

                Section {
                    // Moving the first day carries the last along, keeping the
                    // trip's length — see `TripDates.movingStart(to:)`. A
                    // binding rather than `onChange`, which also fired for
                    // the saved dates being filled in.
                    DatePicker("First day", selection: Binding {
                        draft.startDate
                    } set: { start in
                        draft.endDate = TripDates(start: draft.startDate, end: draft.endDate).movingStart(to: start).end
                        draft.startDate = start
                    }, displayedComponents: .date)
                    DatePicker("Last day", selection: $draft.endDate, in: draft.startDate..., displayedComponents: .date)
                } footer: {
                    Text(counted(TripDates(start: draft.startDate, end: draft.endDate).dayCount, "day"))
                }

                // Only once the first day has actually moved: until then the
                // two choices do the same thing.
                if let reschedule, reschedule.startMoved, hasPlan {
                    Section {
                        Picker("Plan", selection: $anchor) {
                            ForEach(ItineraryReschedule.Anchor.allCases) { anchor in
                                Text(anchor.title).tag(anchor)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } header: {
                        Text("The Plan")
                    } footer: {
                        Text(planFooter(reschedule))
                    }
                }

                Section("Notes") {
                    TextField("Anything worth remembering", text: $draft.notes, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            .phonePage()
            .navigationTitle(trip == nil ? "New Trip" : "Edit Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(trip == nil ? "Add" : "Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            // Shortening a trip used to pull whatever fell off its end onto the
            // last day without a word, which read as the plan rearranging
            // itself; anything before the start (keeping calendar dates) had
            // nowhere sensible to go at all.
            .confirmationDialog(
                stranded?.title ?? "",
                isPresented: Binding { stranded != nil } set: { if !$0 { stranded = nil } },
                titleVisibility: .visible,
                presenting: stranded
            ) { stranding in
                Button(stranding.nearestDayTitle) { write(overflow: .nearestDay) }
                if DayChoice.offersUnassigned, stranding.items > 0 {
                    Button(stranding.ideasTitle) { write(overflow: .unassigned) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { stranding in
                if DayChoice.offersUnassigned, stranding.items > 0, stranding.flights > 0 {
                    Text("Flights always stay on a day of the trip.")
                }
            }
        }
    }

    private func planFooter(_ reschedule: ItineraryReschedule) -> String {
        guard let trip else { return reschedule.effect }
        let stranding = reschedule.stranding(of: trip)
        guard !stranding.isEmpty else { return reschedule.effect }
        return "\(reschedule.effect) \(stranding.title), so saving asks where to put them."
    }

    private func save() {
        // Asked before anything is written: Cancel leaves the trip as it was.
        if let trip, let reschedule {
            let stranding = reschedule.stranding(of: trip)
            if !stranding.isEmpty {
                stranded = stranding
                return
            }
        }
        write(overflow: .nearestDay)
    }

    private func write(overflow: ItineraryReschedule.Overflow) {
        // `reschedule` is worked out here, before the trip's dates change
        // underneath it. An idea in a list that's view-only here stays on it.
        let desk = TripWishDesk(context: modelContext, container: container)
        let planned = wish.flatMap { desk.isEditable($0) ? $0 : nil }
        draft.save(to: trip, in: modelContext, reschedule: reschedule, overflow: overflow, removing: planned)
        dismiss()
    }
}
