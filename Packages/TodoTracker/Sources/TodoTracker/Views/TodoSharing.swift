import Core
import CoreData
import SwiftUI

/// Sharing-status text for a list, shown under the to-dos.
/// `nil` means say nothing: an unshared list shows no badge.
extension SharingStatus {
    var todoListBadgeLabel: String? {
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
/// partner's list can look but not touch; everything else is editable.
@MainActor
func canEdit(_ object: NSManagedObject?, in container: NSPersistentCloudKitContainer?) -> Bool {
    guard let object, let container else { return true }
    return SharingStatusResolver.canEdit(object, in: container)
}

/// Whether to offer the "Add to-do" fields: not to someone whose only list is
/// one they may just look at. With no list yet, or one of their own as well,
/// there's somewhere to put it.
@MainActor
func canAdd(to lists: some Collection<SharedTodoList>, in container: NSPersistentCloudKitContainer?) -> Bool {
    lists.isEmpty || lists.contains { !$0.isGone && canEdit($0, in: container) }
}

/// Opens the system sharing UI for this person's own list — creating (and
/// saving) it first if nothing has been added yet, since a CKShare needs a
/// saved record to hang off. Deliberately not the list new to-dos go into,
/// which after accepting a partner's share is theirs — see
/// `TodoListResolver.own`.
struct ShareTodoListButton: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.todoPersistentContainer) private var container
    @Environment(\.presentShareSheet) private var presentShareSheet

    var body: some View {
        Button {
            guard let container else { return }
            let list = TodoListResolver.own(in: context, container: container)
            try? context.saveIfNeeded()
            presentShareSheet(ShareSheetRequest(object: list, container: container))
        } label: {
            Label("Share with Partner", systemImage: "person.crop.circle.badge.plus")
        }
        .disabled(container == nil)
        .help(TodoSharingNote.explanation)
    }
}

/// Who else can see all this, and what sharing hands over: the whole list,
/// not the one day it was tapped on.
struct TodoSharingNote: View {
    static let explanation = "Sharing shares every to-do, both the week and At Some Point."

    let lists: [SharedTodoList]
    @Environment(\.todoPersistentContainer) private var container

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                Label(label, systemImage: "person.2.fill")
            }
            Text(Self.explanation)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private var labels: [String] {
        guard let container else { return [] }
        return lists.filter { !$0.isGone }
            .compactMap { SharingStatusResolver.badgeStatus(for: $0, in: container).todoListBadgeLabel }
    }
}
