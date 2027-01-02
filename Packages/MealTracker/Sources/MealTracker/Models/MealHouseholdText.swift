import CloudKit
import Core
import Foundation

/// Someone who can see a household, as its share lists them.
struct MealMember: Equatable {
    /// Empty when iCloud gives none.
    var name = ""
    var isOwner = false
    var isYou = false
    var hasJoined = true
    var isViewOnly = false

    var title: String { isYou ? "You" : MealText.trimmed(name) ?? (hasJoined ? "Someone" : "Someone invited") }

    /// Beside the name; nil for somebody who's simply in it.
    var detail: String? {
        if isOwner { return "Owner" }
        if !hasJoined { return "Hasn't joined yet" }
        return isViewOnly ? "View only" : nil
    }
}

extension MealMember {
    /// From the share `SharingStatusCache` already holds, never a lookup.
    static func all(in share: CKShare) -> [MealMember] {
        let current = share.currentUserParticipant
        return share.participants.filter { $0.acceptanceStatus != .removed }.map { participant in
            let identity = participant.userIdentity
            let given = identity.nameComponents?.givenName.flatMap(MealText.trimmed)
            let full = identity.nameComponents.map { PersonNameComponentsFormatter.localizedString(from: $0, style: .default) }
            return MealMember(
                name: given ?? full.flatMap(MealText.trimmed) ?? identity.lookupInfo?.emailAddress ?? identity.lookupInfo?.phoneNumber ?? "",
                isOwner: participant.role == .owner,
                isYou: participant == current,
                hasJoined: participant.role == .owner || participant.acceptanceStatus == .accepted,
                isViewOnly: participant.permission == .readOnly
            )
        }
    }
}

/// What a household is called.
struct MealHouseholdTitle: Equatable {
    /// The name it was given, or "" while it still has the one it came with.
    let name: String
    var isTheirs = false
    /// Whose it is, when it's someone else's and iCloud says.
    var owner: String?

    init(_ name: String, isTheirs: Bool = false, owner: String? = nil) {
        let name = MealText.trimmed(name) ?? ""
        self.name = name == SharedMealPlanner.defaultName ? "" : name
        self.isTheirs = isTheirs
        self.owner = owner.flatMap(MealText.trimmed)
    }

    /// To stand in a sentence or head a screen: "The Example House",
    /// "Mia's household", "Your household".
    var text: String {
        if !name.isEmpty { return name }
        guard isTheirs else { return "Your household" }
        return owner.map { "\($0)'s household" } ?? "The shared household"
    }

    /// Who shared it, for someone who's in it.
    var sharedBy: String { owner.map { "Shared by \($0)" } ?? "Shared with you" }
}

/// The way to a shared household, while nobody has been invited.
struct MealHouseholdSetup: Equatable {
    struct Step: Equatable, Identifiable {
        let title: String
        let isDone: Bool
        var id: String { title }
    }

    let hasName: Bool
    let hasPeople: Bool
    /// Whether there's anything in it at all.
    let isEmpty: Bool

    var steps: [Step] {
        [
            Step(title: "Name your household", isDone: hasName),
            Step(title: "Add the people you plan for", isDone: hasPeople),
            Step(title: "Invite someone to plan with you", isDone: false),
        ]
    }

    /// Not one with nothing in it. On a new device that's a plan still
    /// downloading, and inviting people then shared a second, empty one.
    var canInvite: Bool { !isEmpty }
}

/// What the week says above its days.
enum MealHouseholdNotice: Equatable {
    /// In a shared household with nothing in it, or not yet.
    case waiting(title: String, message: String)
    /// Asks, once, whether to bring this person's own plan in.
    case offer(title: String, message: String)

    /// - Parameter household: nil when there's none to talk about.
    /// - Parameter isAnswered: whether the offer has been taken or turned
    ///   down for this household.
    static func current(
        household: String?,
        choice: MealHouseholdChoice,
        isDownloading: Bool,
        bringIn: MealBringIn?,
        isAnswered: Bool
    ) -> MealHouseholdNotice? {
        guard let household else { return nil }
        if choice.isWaiting {
            return .waiting(
                title: isDownloading ? "Downloading \(household)" : "No meals from \(household) yet",
                message: isDownloading
                    ? "Meals appear here as they arrive."
                    : "If they've planned some, they're still on their way through iCloud. Opening the app on both devices helps."
            )
        }
        // Not while it waits: what's already there can't be told apart from
        // what hasn't arrived.
        guard choice.isJoined, !isAnswered, let bringIn, !bringIn.isEmpty else { return nil }
        return .offer(
            title: "You're in \(household)",
            message: "New meals go there, for everyone in it. Bring in \(bringIn.summary) from your own plan too? Nothing is added twice, and your own plan is kept."
        )
    }
}
