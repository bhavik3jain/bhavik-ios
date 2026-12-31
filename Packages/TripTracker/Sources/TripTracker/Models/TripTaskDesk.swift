import Core
import CoreData
import Foundation

/// A task being edited. Nothing reaches the store until Done.
struct TripTaskDraft: Equatable {
    var title = ""
    var kind: TripTaskKind = .other
    var due: TripDay?
    var link = ""
    var notes = ""

    var canSave: Bool { TripText.nonBlank(title) != nil }
}

extension TripTaskDraft {
    init(_ task: SharedTripTask) {
        self.init(title: task.title, kind: task.kind, due: task.due, link: task.link, notes: task.notes)
    }
}

/// Everything that can be done to a trip's list of things to arrange. Each of
/// these saves, and one that changes nothing writes nothing: a save is an
/// upload, and an iCloud alert to whoever the trip is shared with.
@MainActor
struct TripTaskDesk {
    let trip: SharedTrip
    let context: NSManagedObjectContext
    let container: NSPersistentCloudKitContainer?

    /// Asked of the trip, the share's root, like every other editor here.
    var canEdit: Bool {
        guard !trip.isGone else { return false }
        guard let container else { return true }
        return SharingStatusResolver.canEdit(trip, in: container)
    }

    /// Adds one at the end. Blank text adds nothing. With no `kind` picked,
    /// the title says which it probably is.
    @discardableResult
    func add(_ text: String, kind: TripTaskKind? = nil, asOf now: Date = .now) -> SharedTripTask? {
        guard canEdit, let title = TripText.nonBlank(text) else { return nil }
        let order = TripOrder.last(after: open.map(\.sortOrder))
        let task = SharedTripTask(title: title, kind: kind ?? .guess(from: title), trip: trip, asOf: now)
        task.sortOrder = order
        // A row is known by its URI, which would otherwise change on save.
        try? context.obtainPermanentIDs(for: [task])
        save()
        return task
    }

    func delete(_ task: SharedTripTask) {
        guard isEditable(task) else { return }
        context.delete(task)
        save()
    }

    /// Ticks it, or unticks it. Returns what to offer next, if anything.
    @discardableResult
    func toggle(_ task: SharedTripTask, asOf now: Date = .now) -> TripTaskFollowUp? {
        guard isEditable(task) else { return nil }
        task.completedAt = task.isDone ? nil : now
        save()
        return task.isDone ? TripTaskFollowUp(kind: task.kind, title: task.title) : nil
    }

    /// Writes only what was changed in the editor. Writing back the rest would
    /// undo what a partner changed while it was open.
    func apply(_ draft: TripTaskDraft, over original: TripTaskDraft, to task: SharedTripTask) {
        guard isEditable(task), let title = TripText.nonBlank(draft.title) else { return }
        let link = draft.link.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.title != original.title, task.title != title { task.title = title }
        if draft.kind != original.kind, task.kind != draft.kind { task.kind = draft.kind }
        if draft.due != original.due, task.due != draft.due { task.dueKey = draft.due?.key ?? "" }
        if draft.link != original.link, task.link != link { task.link = link }
        if draft.notes != original.notes, task.notes != notes { task.notes = notes }
        save()
    }

    /// `onMove` within the open ones, as they're shown. Writes only the one
    /// moved, unless there's no room left between its neighbours.
    func move(from source: IndexSet, to destination: Int) {
        guard canEdit, let index = source.first else { return }
        TripOrder.move(open, from: index, to: destination)
        save()
    }

    private func isEditable(_ task: SharedTripTask) -> Bool { canEdit && !task.isGone }

    private var open: [SharedTripTask] {
        (trip.tasks ?? [])
            .filter { !$0.isGone && !$0.isDone }
            .map { (task: $0, entry: TripTaskEntry($0)) }
            .sorted { TripTaskEntry.isOrdered($0.entry, before: $1.entry) }
            .map(\.task)
    }

    private func save() { try? context.saveIfNeeded() }
}

/// What ticking off a flight or a hotel leads to: somewhere to keep its times
/// or its booking code. Only ever offered.
struct TripTaskFollowUp: Equatable, Identifiable {
    enum Editor: Equatable {
        case flight
        case booking
    }

    let editor: Editor
    let title: String

    var id: String { "\(editor)-\(title)" }

    init?(kind: TripTaskKind, title: String) {
        switch kind {
        case .flight: editor = .flight
        case .hotel: editor = .booking
        case .activity, .transport, .other: return nil
        }
        self.title = title
    }

    var question: String {
        editor == .flight ? "Add the flight to this trip?" : "Add the booking code to this trip?"
    }

    var actionTitle: String { editor == .flight ? "Add Flight" : "Add Booking" }
}

/// What a flight's title already says about it: "Book BA 285 LHR to FCO" fills
/// in the airline, the number and both airports. What can't be read is kept as
/// the note, so nothing typed is lost.
struct FlightPrefill: Equatable {
    var airlineCode = ""
    var number = ""
    var originCode = ""
    var destinationCode = ""
    var notes = ""

    init(title: String) {
        // Capitals only: "to 24" and "the" are words, not codes.
        if let match = title.firstMatch(of: /\b([A-Z][A-Z0-9]|[0-9][A-Z])\s?([0-9]{1,4})\b/) {
            airlineCode = String(match.1)
            number = String(match.2)
        }
        if let match = title.firstMatch(of: /\b([A-Z]{3})\s*(?:to|-|–|→)\s*([A-Z]{3})\b/) {
            originCode = String(match.1)
            destinationCode = String(match.2)
        }
        if number.isEmpty || originCode.isEmpty { notes = title }
    }
}

struct BookingPrefill: Equatable {
    var title: String
    var kind: BookingKind = .lodging

    /// "Book Hotel Miramar" is a booking called "Hotel Miramar".
    init(title: String) {
        let name = title.replacing(/^(?:book|reserve)\s+(?:(?:a|an|the)\s+)?/.ignoresCase(), with: "")
        self.title = name.isEmpty ? title : name.prefix(1).uppercased() + name.dropFirst()
    }
}

enum TripTaskTyping {
    /// What's in the add field: each line someone has pressed Return on, or
    /// pasted, is one thing to arrange, and the last is still being typed.
    static func entry(_ typed: String) -> (finished: [String], rest: String) {
        let lines = typed.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        return (lines.dropLast().compactMap(TripText.nonBlank), lines.last ?? "")
    }
}
