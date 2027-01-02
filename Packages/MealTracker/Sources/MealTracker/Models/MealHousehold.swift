import CloudKit
import Core
import CoreData
import Foundation

/// What choosing between the planners on this device goes by.
struct MealPlanFacts: Equatable {
    let id: String
    var createdAt: Date
    /// Someone else's, shared with this person.
    var isTheirs = false
    var isEditable = true
    /// This person's own, and someone else is in it. Nil until iCloud's copy
    /// of the share has been looked up.
    var isSharedByMe: Bool? = false
    var isEmpty = false
    /// This person's own, and someone has been invited who hasn't joined yet.
    var isInvitedTo = false
}

/// Which of the planners on this device is the household.
///
/// Usually there's one. There are more when someone who had a plan of their
/// own joins another, or when two devices each started one before syncing.
struct MealHouseholdChoice: Equatable {
    /// Where new meals, people and ideas go. Nil when there's none this
    /// person may change.
    let home: String?
    /// Whose meals are shown.
    let visible: Set<String>
    /// This person's own plans, not shared with anyone, whose meals the
    /// household doesn't have: what there is to bring in.
    let outside: [String]
    /// In someone else's household, and able to change it.
    let isJoined: Bool
    /// What was shared with this person has nothing in it, or not yet.
    let isWaiting: Bool

    init(_ plans: [MealPlanFacts]) {
        let theirs = plans.filter(\.isTheirs)
        let own = plans.filter { !$0.isTheirs }
        // A household people share comes before one only this person sees.
        // Between two, both sides have to settle on the same one, so it goes
        // by what they both know: two people who had each shared their plan
        // with the other each wrote in the other's. One with nothing in it
        // comes last, or a second device's empty plan took the new meals.
        let shared = plans.filter { $0.isTheirs ? $0.isEditable : $0.isSharedByMe == true }
        // Among plans only this person is in, the one somebody has been
        // invited to comes first, empty or not: it's the one they'll join.
        // Passed over, it was offered as the plan to move out of, and they'd
        // have joined what was left of it. Not among shared ones, where only
        // one side knows who's been invited.
        func rank(_ plan: MealPlanFacts) -> Int {
            (shared.isEmpty && !plan.isInvitedTo ? 2 : 0) + (plan.isEmpty ? 1 : 0)
        }
        let home = (shared.isEmpty ? own : shared).min {
            rank($0) == rank($1) ? ($0.createdAt, $0.id) < ($1.createdAt, $1.id) : rank($0) < rank($1)
        }
        let isJoined = theirs.contains(where: \.isEditable)
        self.home = home?.id
        self.isJoined = isJoined
        // In someone else's household, a plan nobody else can see is left out:
        // shown in among theirs, it looked shared and wasn't.
        visible = Set((isJoined ? plans.filter { $0.isTheirs || $0.isSharedByMe == true } : plans).map(\.id))
        // Bringing one in when nobody else's household is joined empties it
        // (`bringsInByMoving`), so never one somebody's been invited to.
        outside = own.filter {
            $0.id != home?.id && $0.isSharedByMe == false && !$0.isEmpty && (isJoined || !$0.isInvitedTo)
        }.map(\.id)
        isWaiting = !theirs.isEmpty && theirs.allSatisfy(\.isEmpty) && home?.isSharedByMe != true
    }
}

/// The household, and the planners behind it.
@MainActor
struct MealHousehold {
    let choice: MealHouseholdChoice
    /// Every planner there is, oldest first.
    let planners: [SharedMealPlanner]
    private let theirs: Set<String>

    /// - Parameter isWriting: whether something's about to be written, which
    ///   needs iCloud's exact answer on who may edit and not a view's cached
    ///   one. Never from a view body.
    init(_ planners: some Sequence<SharedMealPlanner>, container: NSPersistentCloudKitContainer?, isWriting: Bool = false) {
        self.planners = planners.filter { !$0.isGone }.sorted { $0.createdAt < $1.createdAt }
        let facts = self.planners.map { MealPlanFacts($0, container: container, isWriting: isWriting) }
        theirs = Set(facts.filter(\.isTheirs).map(\.id))
        choice = MealHouseholdChoice(facts)
    }

    init(in context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?, isWriting: Bool = false) {
        self.init((try? context.fetch(SharedMealPlanner.fetchRequest())) ?? [], container: container, isWriting: isWriting)
    }

    var home: SharedMealPlanner? { planners.first { $0.uri == choice.home } }
    var visible: [SharedMealPlanner] { planners.filter { choice.visible.contains($0.uri) } }
    var outside: [SharedMealPlanner] { planners.filter { choice.outside.contains($0.uri) } }

    /// The one to talk about: where new things go, or else the one there is
    /// to look at.
    var main: SharedMealPlanner? { home ?? visible.first }

    /// The one nothing has arrived from. Not always `main`: with a household
    /// they may only look at, that's this person's own, and the week said "No
    /// meals from Your household yet".
    var waitingOn: SharedMealPlanner? { choice.isWaiting ? planners.first(where: isTheirs) : nil }

    /// Not into a household that hasn't arrived: what it has already can't be
    /// told from what's missing, and everything in both was there twice.
    var canBringIn: Bool { bringsInByMoving || !choice.isWaiting }

    /// When the household eats.
    var times: MealTimes { main?.times ?? MealTimes() }

    func isTheirs(_ planner: SharedMealPlanner) -> Bool { theirs.contains(planner.uri) }

    /// Whether what hangs off `planner` is on screen. A meal that arrived
    /// before its planner has none for a moment, and is shown.
    func shows(_ planner: SharedMealPlanner?) -> Bool {
        planner.map { choice.visible.contains($0.uri) } ?? true
    }

    /// What bringing this person's other plans in would add. Nil when they
    /// have none.
    var bringIn: MealBringIn? {
        guard let home, !outside.isEmpty else { return nil }
        return MealBringIn(from: MealPlanContents(outside), into: MealPlanContents([home]), keepingDetails: bringsInByMoving)
    }

    /// Bringing them in moves them when they're on screen already, or each
    /// meal would be there twice, and copies them when they aren't.
    var bringsInByMoving: Bool { !choice.isJoined }
}

@MainActor
private extension MealPlanFacts {
    init(_ planner: SharedMealPlanner, container: NSPersistentCloudKitContainer?, isWriting: Bool) {
        self.init(id: planner.uri, createdAt: planner.createdAt)
        isEmpty = [planner.people?.contains { !$0.isGone }, planner.entries?.contains { !$0.isGone }, planner.ideas?.contains { !$0.isGone }]
            .allSatisfy { $0 != true }
        guard let container, let privateStore = container.privatePersistentStore, let store = planner.objectID.persistentStore else { return }
        isTheirs = store != privateStore
        if isTheirs {
            isEditable = isWriting
                ? SharingStatusResolver.canEditNow(planner, in: container)
                : SharingStatusResolver.canEdit(planner, in: container)
        } else if container.cloudKitContainerIdentifier != nil {
            // From the cache, which looks it up off the main thread.
            _ = SharingStatusResolver.badgeStatus(for: planner, in: container)
            guard SharingStatusCache.shared.isKnown(planner.objectID) else { isSharedByMe = nil; return }
            // Invited isn't in it yet: until they've joined, nobody else sees it.
            let others = SharingStatusCache.shared.cachedShare(for: planner.objectID)?.participants.filter { $0.role != .owner } ?? []
            isSharedByMe = others.contains { $0.acceptanceStatus == .accepted }
            isInvitedTo = others.contains { $0.acceptanceStatus == .pending }
        }
    }
}
