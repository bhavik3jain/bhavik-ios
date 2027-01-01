import Core
import CoreData
import SwiftUI

/// Sharing-status text for a league, shown under the season.
/// `nil` means say nothing: an unshared league shows no badge.
extension SharingStatus {
    var leagueBadgeLabel: String? {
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

/// Whether the reader can change `object`. A view-only participant in someone
/// else's league can look but not touch; everything else is editable.
@MainActor
func canEdit(_ object: NSManagedObject?, in container: NSPersistentCloudKitContainer?) -> Bool {
    guard let object, let container else { return true }
    return SharingStatusResolver.canEdit(object, in: container)
}

/// Whether to offer New Season and Import: not to someone whose only league
/// is one they may just look at.
@MainActor
func canAdd(to leagues: [SharedFantasyLeague], in container: NSPersistentCloudKitContainer?) -> Bool {
    leagues.isEmpty || leagues.contains { !$0.isGone && canEdit($0, in: container) }
}

/// Opens the system sharing UI for this person's own league — creating (and
/// saving) it first if nothing has been added yet, since a CKShare needs a
/// saved record to hang off. Deliberately not the league new seasons go into,
/// which after accepting a share is theirs — see `FantasyLeagueResolver.own`.
struct ShareLeagueButton: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.fantasyPersistentContainer) private var container
    @Environment(\.presentShareSheet) private var presentShareSheet

    var body: some View {
        Button {
            guard let container else { return }
            let league = FantasyLeagueResolver.own(in: context, container: container)
            try? context.saveIfNeeded()
            presentShareSheet(ShareSheetRequest(object: league, container: container))
        } label: {
            Label("Share League", systemImage: "person.crop.circle.badge.plus")
        }
        .disabled(container == nil)
        .help(LeagueSharingNote.explanation)
    }
}

/// Who else can see all this, and what sharing hands over: every season, not
/// just the one on screen.
struct LeagueSharingNote: View {
    static let explanation = "Sharing the league shares every season and everyone in it."

    let leagues: [SharedFantasyLeague]
    @Environment(\.fantasyPersistentContainer) private var container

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
        return leagues.filter { !$0.isGone }
            .compactMap { SharingStatusResolver.badgeStatus(for: $0, in: container).leagueBadgeLabel }
    }
}
