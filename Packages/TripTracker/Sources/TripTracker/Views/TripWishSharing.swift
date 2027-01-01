import Core
import CoreData
import SwiftUI

/// Sharing-status text for the trip ideas. `nil` means say nothing: an
/// unshared list shows no badge.
extension SharingStatus {
    var tripWishListBadgeLabel: String? {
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

/// Whether to offer adding an idea: not to someone whose only list is one they
/// may just look at. With no list yet, or one of their own as well, there's
/// somewhere to put it.
@MainActor
func canAddWish(to lists: some Collection<SharedTripWishList>, in container: NSPersistentCloudKitContainer?) -> Bool {
    guard let container else { return true }
    return lists.isEmpty || lists.contains { !$0.isGone && SharingStatusResolver.canEdit($0, in: container) }
}

/// Opens the system sharing UI for this person's own list of trip ideas,
/// making and saving it first if there isn't one: a CKShare needs a saved
/// record to hang off.
struct ShareTripWishesButton: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.tripPersistentContainer) private var container
    @Environment(\.presentShareSheet) private var presentShareSheet

    var body: some View {
        Button {
            guard let container else { return }
            let list = TripWishListResolver.own(in: context, container: container)
            try? context.saveIfNeeded()
            presentShareSheet(ShareSheetRequest(object: list, container: container))
        } label: {
            Label("Share Trip Ideas", systemImage: "person.crop.circle.badge.plus")
        }
        .disabled(container == nil)
        .help(TripWishSharingNote.explanation)
    }
}

/// Who else can see the trip ideas, and, where there's room to say it, what
/// sharing hands over: every idea, not the one length it was tapped on.
struct TripWishSharingNote: View {
    static let explanation = "Sharing shares every trip idea: quick, weekend and long. Your trips stay as they are."

    var explains = true
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \SharedTripWishList.createdAt, ascending: true)])
    private var lists: FetchedResults<SharedTripWishList>
    @Environment(\.tripPersistentContainer) private var container

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                Label(label, systemImage: "person.2.fill")
            }
            if explains { Text(Self.explanation) }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private var labels: [String] {
        guard let container else { return [] }
        return lists.filter { !$0.isGone }
            .compactMap { SharingStatusResolver.badgeStatus(for: $0, in: container).tripWishListBadgeLabel }
    }
}
