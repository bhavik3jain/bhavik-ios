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

extension MealHousehold {
    /// Everyone in `planner`'s share, from the copy `SharingStatusCache`
    /// holds. Empty until it's been looked up, and when it isn't shared.
    func members(of planner: SharedMealPlanner, in container: NSPersistentCloudKitContainer?) -> [MealMember] {
        guard let container, container.cloudKitContainerIdentifier != nil else { return [] }
        // Starts the lookup, and redraws the view when it lands.
        _ = SharingStatusResolver.badgeStatus(for: planner, in: container)
        return SharingStatusCache.shared.cachedShare(for: planner.objectID).map(MealMember.all) ?? []
    }

    func title(of planner: SharedMealPlanner, in container: NSPersistentCloudKitContainer?) -> MealHouseholdTitle {
        let isTheirs = isTheirs(planner)
        let owner = isTheirs ? members(of: planner, in: container).first(where: \.isOwner)?.name : nil
        return MealHouseholdTitle(planner.name, isTheirs: isTheirs, owner: owner)
    }
}

extension CloudSyncMonitor {
    /// Whether something may be on its way down. Not a sync that has run for
    /// five minutes, which is stuck (`SharePreparationPlan` has the same rule).
    func isDownloading(_ container: NSPersistentCloudKitContainer?, asOf now: Date = .now) -> Bool {
        guard let container, let since = syncingSince(container.cloudKitStoreIdentifiers) else { return false }
        return now.timeIntervalSince(since) < 300
    }
}

extension View {
    /// The Household screen, and the sharing sheet when Invite is tapped
    /// there: only once the screen has gone, since a sheet can't be put up
    /// from under another one and Invite did nothing.
    func mealHousehold(isPresented: Binding<Bool>, today: MealDay) -> some View {
        modifier(HouseholdPresenter(isPresented: isPresented, today: today))
    }
}

private struct HouseholdPresenter: ViewModifier {
    @Binding var isPresented: Bool
    let today: MealDay

    @Environment(\.mealsPersistentContainer) private var container
    @Environment(\.presentShareSheet) private var presentShareSheet
    @State private var inviting: SharedMealPlanner?

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: invite) {
            MealHouseholdView(today: today) { planner in
                inviting = planner
                isPresented = false
            }
        }
    }

    private func invite() {
        guard let planner = inviting, let container else { return }
        inviting = nil
        guard !planner.isGone else { return }
        presentShareSheet(ShareSheetRequest(object: planner, container: container))
    }
}

/// Under the week: who else can see all this, and where new meals go.
struct MealSharingNote: View {
    static let explanation = "Inviting someone shares the whole plan: every week, the people and the ideas."

    let household: MealHousehold
    @Environment(\.mealsPersistentContainer) private var container

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                Label(label, systemImage: "person.2.fill")
            }
            if let home = household.home, household.isTheirs(home) {
                Text("New meals go in \(household.title(of: home, in: container).text), for everyone in it.")
            } else {
                Text(Self.explanation)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private var labels: [String] {
        guard let container else { return [] }
        return household.visible.compactMap { SharingStatusResolver.badgeStatus(for: $0, in: container).mealPlannerBadgeLabel }
    }
}

/// Above the days, where it's seen without scrolling: nothing has arrived
/// yet, or there's a plan of their own to bring in. The offer is made once for
/// each household; after that it's on the Household screen.
struct MealHouseholdNoticeView: View {
    let household: MealHousehold
    @Environment(\.moduleLayout) private var layout

    @Environment(\.managedObjectContext) private var context
    @Environment(\.mealsPersistentContainer) private var container
    @Environment(CloudSyncMonitor.self) private var monitor: CloudSyncMonitor?
    /// The household the offer was last taken or turned down for. On this
    /// device only: a synced note of it would be an upload.
    @AppStorage("meals.bringInAnswered") private var answered = ""

    var body: some View {
        let isDownloading = monitor?.isDownloading(container) ?? false
        let notice = MealHouseholdNotice.current(
            household: (household.waitingOn ?? household.main).map { household.title(of: $0, in: container).text },
            choice: household.choice,
            isDownloading: isDownloading,
            bringIn: isAnswered ? nil : household.bringIn,
            isAnswered: isAnswered
        )
        if let notice {
            VStack(alignment: .leading, spacing: 8) {
                switch notice {
                case .waiting(let title, let message):
                    words(title, message, symbol: "icloud.and.arrow.down")
                case .offer(let title, let message):
                    words(title, message, symbol: "person.2.fill")
                    HStack(spacing: 12) {
                        Button("Bring Them In") {
                            withAnimation {
                                if MealDesk(context: context, container: container).bringInOtherPlans() != nil { answer() }
                            }
                        }
                        .modulePrimaryAction()
                        // What's arriving may be the same meals.
                        .disabled(isDownloading)
                        Button("Not Now") { withAnimation { answer() } }
                            .buttonStyle(.borderless)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NoticeBackground())
            .padding(.horizontal)
            .padding(.vertical, 8)
            .readableWidthInSidebar(1000)
            .background(layout == .sidebar ? AnyShapeStyle(.bar) : AnyShapeStyle(Look.page))
        }
    }

    private var isAnswered: Bool { household.choice.home == answered }
    private func answer() { answered = household.choice.home ?? "" }

    private func words(_ title: String, _ message: String, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                // No vertical `fixedSize`: on the Mac the window then took its
                // height from this text at its narrowest, and everything in
                // it, sidebar and all, went up under the toolbar.
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(.moduleAccent)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NoticeBackground: View {
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        if layout == .sidebar {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(MealTrackerModule.accent.color.opacity(0.12))
        } else {
            Color.clear.lookCard()
        }
    }
}
