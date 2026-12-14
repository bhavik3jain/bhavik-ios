import Core
import CoreData
import SwiftUI

/// Sharing-status text for the cookbook, shown under the recipes.
/// `nil` means say nothing: an unshared cookbook shows no badge.
extension SharingStatus {
    var cookbookBadgeLabel: String? {
        switch self {
        case .notShared:
            return nil
        case .owned(let participantCount):
            // `participantCount` includes this device's own user.
            let others = max(participantCount - 1, 0)
            return others == 0 ? "Shared" : "Shared with \(counted(others, "person", plural: "people"))"
        case .sharedWithMe(_, let permission):
            return permission == .readOnly ? "Shared with you · View only" : "Shared with you"
        }
    }
}

/// Whether the reader can change `object`. A view-only participant in a
/// partner's cookbook can look but not touch; everything else is editable.
@MainActor
func canEdit(_ object: NSManagedObject?, in container: NSPersistentCloudKitContainer?) -> Bool {
    guard let object, let container else { return true }
    return SharingStatusResolver.canEdit(object, in: container)
}

/// Opens the system sharing UI for this person's own cookbook — creating
/// (and saving) it first if nothing has been added yet, since a CKShare needs
/// a saved record to hang off. Deliberately not the cookbook new recipes go
/// into, which after accepting a partner's share is theirs — see
/// `CookbookResolver.own`.
struct ShareCookbookButton: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.recipesPersistentContainer) private var container
    @Environment(\.presentShareSheet) private var presentShareSheet

    var body: some View {
        Button {
            guard let container else { return }
            let cookbook = CookbookResolver.own(in: context, container: container)
            try? context.saveIfNeeded()
            presentShareSheet(ShareSheetRequest(object: cookbook, container: container))
        } label: {
            Label("Share with Partner", systemImage: "person.crop.circle.badge.plus")
        }
        .disabled(container == nil)
    }
}
