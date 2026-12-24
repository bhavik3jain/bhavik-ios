import CoreTransferable
import Foundation
import UniformTypeIdentifiers

public extension UTType {
    /// A to-do being dragged between days. Has to be exported in both targets'
    /// Info.plist (`UTExportedTypeDeclarations` in project.yml), like Trips'
    /// `tripItineraryItem`: an undeclared exported type is treated as a
    /// dynamic one, and a drop destination waiting for it never matches.
    static let todoItem = UTType(exportedAs: "com.bhavikjain.trackers.todo-item")
}

/// What dragging a to-do carries: its Core Data URI, not the to-do itself,
/// which can't cross a drag session.
///
/// A type of its own rather than plain text: as text, a to-do let go over an
/// "Add to-do" field typed its URI into it.
struct TodoItemDrag: Codable, Hashable, Sendable, Transferable {
    let uri: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .todoItem)
    }
}
