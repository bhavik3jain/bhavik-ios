import Core
import CoreData
import SwiftUI

/// Sharing-status text for a planner, shown under the week.
/// `nil` means say nothing: an unshared planner shows no badge.
extension SharingStatus {
    var mealPlannerBadgeLabel: String? {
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
/// else's plan can look but not touch; everything else is editable.
@MainActor
func canEdit(_ object: NSManagedObject?, in container: NSPersistentCloudKitContainer?) -> Bool {
    guard let object, let container else { return true }
    return SharingStatusResolver.canEdit(object, in: container)
}

/// Whether to offer adding anything: not to someone whose only planner is one
/// they may just look at. With no planner yet, or one of their own as well,
/// there's somewhere to put it.
@MainActor
func canAdd(to planners: some Collection<SharedMealPlanner>, in container: NSPersistentCloudKitContainer?) -> Bool {
    planners.isEmpty || planners.contains { !$0.isGone && canEdit($0, in: container) }
}

/// Opens the system sharing UI for this person's own planner — creating (and
/// saving) it first if nothing has been added yet, since a CKShare needs a
/// saved record to hang off. Deliberately not the planner new meals go into,
/// which after accepting someone's share is theirs — see
/// `MealPlannerResolver.own`.
struct ShareMealsButton: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container
    @Environment(\.presentShareSheet) private var presentShareSheet

    var body: some View {
        Button {
            guard let container else { return }
            let planner = MealPlannerResolver.own(in: context, container: container)
            try? context.saveIfNeeded()
            presentShareSheet(ShareSheetRequest(object: planner, container: container))
        } label: {
            Label("Share Meals", systemImage: "person.crop.circle.badge.plus")
        }
        .disabled(container == nil)
        .help(MealSharingNote.explanation)
    }
}

/// Who else can see all this, and what sharing hands over: the whole plan,
/// not the one week it was tapped on.
struct MealSharingNote: View {
    static let explanation = "Sharing shares the whole plan: every week, the people and the ideas."

    let planners: [SharedMealPlanner]
    @Environment(\.mealsPersistentContainer) private var container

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
        return planners.filter { !$0.isGone }
            .compactMap { SharingStatusResolver.badgeStatus(for: $0, in: container).mealPlannerBadgeLabel }
    }
}
