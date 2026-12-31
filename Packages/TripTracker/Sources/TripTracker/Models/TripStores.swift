import Core
import CoreData
import Foundation

extension NSManagedObjectContext {
    /// Puts a new object in the same store as the one it hangs off. Left to
    /// itself Core Data puts every new object in the first store — the private
    /// one — and a task added to a trip shared *with* this device would then
    /// fail to save as a cross-store relationship.
    func assignToStore(of existing: NSManagedObject, _ new: NSManagedObject) {
        // A temporary ID has no store yet. Making it permanent fixes the store
        // `existing` was itself assigned to.
        if existing.objectID.isTemporaryID {
            try? obtainPermanentIDs(for: [existing])
        }
        guard let store = existing.objectID.persistentStore else { return }
        assign(new, to: store)
    }
}

extension NSManagedObject {
    /// Deleted here or by a partner. A fetch can still be holding it for a
    /// moment, and reading its attributes then crashes.
    var isGone: Bool { isDeleted || managedObjectContext == nil }

    /// Names this row of this device's store: what a list row is known by.
    var rowID: String { objectID.uriRepresentation().absoluteString }
}

enum TripText {
    /// Without the spaces and line breaks around it; nil when nothing's left.
    static func nonBlank(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// A pasted link, opened only as a web page: "example.com/rooms" gets its
    /// https. Nil for anything that isn't one.
    static func webURL(_ text: String) -> URL? {
        guard let text = nonBlank(text), !text.contains(where: \.isWhitespace) else { return nil }
        let isComplete = text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://")
        guard isComplete || !text.contains("://"),
              let url = URL(string: isComplete ? text : "https://\(text)"),
              let host = url.host(), host.contains(".")
        else { return nil }
        return url
    }
}
