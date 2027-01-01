import Core
import CoreData
import Foundation

/// A trip idea being written or edited. Nothing reaches the store until Save.
struct TripWishDraft: Equatable {
    var title = ""
    var destination = ""
    var latitude: Double?
    var longitude: Double?
    var length: TripLength = .weekend
    var link = ""
    var notes = ""

    var canSave: Bool { TripText.nonBlank(title) != nil }

    /// Takes a place picked in the search, which names an idea that has no
    /// name yet.
    mutating func pick(_ place: PickedPlace) {
        destination = place.destination
        latitude = place.latitude
        longitude = place.longitude
        if TripText.nonBlank(title) == nil { title = place.name }
    }

    mutating func clearPlace() {
        destination = ""
        latitude = nil
        longitude = nil
    }
}

extension TripWishDraft {
    init(_ wish: SharedTripWish) {
        self.init(
            title: wish.title,
            destination: wish.destination,
            latitude: wish.latitude,
            longitude: wish.longitude,
            length: wish.length,
            link: wish.link,
            notes: wish.notes
        )
    }
}

/// Everything that can be done to a trip idea. Each of these saves, and one
/// that changes nothing writes nothing.
@MainActor
struct TripWishDesk {
    let context: NSManagedObjectContext
    let container: NSPersistentCloudKitContainer?

    @discardableResult
    func add(_ draft: TripWishDraft, asOf now: Date = .now) -> SharedTripWish? {
        guard let title = TripText.nonBlank(draft.title) else { return nil }
        let order = TripOrder.last(after: wishes(draft.length).map(\.sortOrder))
        let list = TripWishListResolver.forWriting(in: context, container: container)
        let wish = SharedTripWish(list: list, title: title, length: draft.length, asOf: now)
        wish.sortOrder = order
        write(draft, to: wish)
        try? context.obtainPermanentIDs(for: [wish])
        save()
        return wish
    }

    /// Writes only what was changed in the editor. Writing back the rest would
    /// undo what someone else changed while it was open.
    func apply(_ draft: TripWishDraft, over original: TripWishDraft, to wish: SharedTripWish) {
        guard isEditable(wish), let title = TripText.nonBlank(draft.title) else { return }
        if draft.title != original.title, wish.title != title { wish.title = title }
        if draft.length != original.length { relocate(wish, to: draft.length) }
        write(draft, over: original, to: wish)
        save()
    }

    /// To the end of another length's ideas. Moving to the one it's in does
    /// nothing.
    func move(_ wish: SharedTripWish, to length: TripLength) {
        guard isEditable(wish) else { return }
        relocate(wish, to: length)
        save()
    }

    func delete(_ wish: SharedTripWish) {
        guard isEditable(wish) else { return }
        context.delete(wish)
        save()
    }

    /// `onMove` within one length, as it's shown.
    func move(in length: TripLength, from source: IndexSet, to destination: Int) {
        guard let index = source.first else { return }
        TripOrder.move(wishes(length), from: index, to: destination, canChange: isEditable)
        save()
    }

    /// Not one in someone else's list that they may only look at.
    func isEditable(_ wish: SharedTripWish) -> Bool {
        guard !wish.isGone else { return false }
        guard let container else { return true }
        return SharingStatusResolver.canEdit(wish, in: container)
    }

    private func relocate(_ wish: SharedTripWish, to length: TripLength) {
        guard wish.length != length else { return }
        wish.sortOrder = TripOrder.last(after: wishes(length).map(\.sortOrder))
        wish.length = length
    }

    /// Everything but the title and length.
    private func write(_ draft: TripWishDraft, over original: TripWishDraft = TripWishDraft(), to wish: SharedTripWish) {
        let link = draft.link.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        // A place goes as one: its name and where it is.
        if draft.destination != original.destination || draft.latitude != original.latitude || draft.longitude != original.longitude {
            if wish.destination != draft.destination { wish.destination = draft.destination }
            if wish.latitude != draft.latitude { wish.latitude = draft.latitude }
            if wish.longitude != draft.longitude { wish.longitude = draft.longitude }
        }
        if draft.link != original.link, wish.link != link { wish.link = link }
        if draft.notes != original.notes, wish.notes != notes { wish.notes = notes }
    }

    private func wishes(_ length: TripLength) -> [SharedTripWish] {
        ((try? context.fetch(SharedTripWish.fetchRequest())) ?? [])
            .filter { !$0.isGone && $0.length == length }
            .map { (wish: $0, entry: TripWishEntry($0)) }
            .sorted { TripWishEntry.isOrdered($0.entry, before: $1.entry) }
            .map(\.wish)
    }

    private func save() { try? context.saveIfNeeded() }
}
