import Foundation

/// How a note is laid out, worked out before anything is drawn: which parts
/// are stations down the side, which one branches off, and where each joining
/// line starts and stops.
///
/// Two lanes. The main one runs from the part everything goes into down to
/// the last one that carries it on; a part that goes into it stands in the
/// branch lane until its line curves back in. A recipe that never says what
/// goes into what has no lines at all.
public struct RecipeStationPlan: Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        /// Headings with places: icons down the side.
        case stations
        /// Parts with Ingredients and Method of their own, which fold.
        case parts
        /// Cards, full width: nothing here says where it happens.
        case plain
    }

    public enum Lane: Equatable, Sendable {
        case main
        case branch
    }

    public struct Station: Identifiable, Equatable, Sendable {
        public let group: RecipeGroup
        public let lane: Lane
        /// The main line runs past above this part's icon, and below it.
        public let mainAbove: Bool
        public let mainBelow: Bool
        /// The branch line, the same.
        public let branchAbove: Bool
        public let branchBelow: Bool
        /// A branch curves into the main line just above this part.
        public let branchJoins: Bool
        /// The heading this one goes into: "Pan", said by VoiceOver and shown
        /// where the text is too large for lanes.
        public let goesInto: String?

        public var id: Int { group.id }

        /// Whether the branch lane is in use beside this part, so its card
        /// has to stand clear of it.
        public var usesBranchLane: Bool { lane == .branch || (branchAbove && !branchJoins) || branchBelow }
    }

    public let style: Style
    public let stations: [Station]
    /// The last part branches and the note ends before its line can join
    /// anything: it's drawn curving into the end of the main line.
    public let endsWithJoin: Bool

    public init(_ note: RecipeNote) {
        let groups = note.groups
        let folding = groups.count { $0.heading != nil && $0.hasSubheadings }
        if folding >= 2 {
            style = .parts
        } else if groups.contains(where: { $0.place != nil }) {
            style = .stations
        } else {
            style = .plain
        }

        // Only parts drawn as stations take part in the lines.
        let targets = Set(groups.compactMap(\.goesInto))
        let joins = groups.compactMap(\.joinsAt)
        guard style == .stations, let first = targets.min() else {
            stations = groups.map {
                Station(
                    group: $0, lane: .main, mainAbove: false, mainBelow: false,
                    branchAbove: false, branchBelow: false, branchJoins: false, goesInto: nil
                )
            }
            endsWithJoin = false
            return
        }

        // A part that goes on into another, and has something going into it,
        // is a stretch of the main line rather than a branch off it.
        let branches = Set(groups.indices.filter { groups[$0].goesInto != nil && !targets.contains($0) })
        let carriesOn = groups.indices.filter { index in
            !branches.contains(index) && targets.contains { RecipeJoins.continues(index, target: $0, groups: groups) }
        }
        let loose = branches.filter { groups[$0].joinsAt == nil }
        let mainParts = targets.union(joins).union(carriesOn).subtracting(branches)
        let start = min(first, mainParts.min() ?? first)
        // With a branch that never finds a join, the main line runs on past it
        // to the foot of the recipe, where the two meet.
        let end = loose.isEmpty ? (mainParts.max() ?? start) : groups.count - 1

        func branchRuns(above index: Int) -> Bool {
            branches.contains { $0 < index && (groups[$0].joinsAt ?? groups.count) >= index }
        }
        stations = groups.indices.map { index in
            let isBranch = branches.contains(index)
            let between = index > start && index < end && !mainParts.contains(index)
            return Station(
                group: groups[index],
                lane: isBranch || between || (index == end && !mainParts.contains(index)) ? .branch : .main,
                mainAbove: index > start && index <= end,
                mainBelow: index >= start && (index < end || !loose.isEmpty),
                branchAbove: branchRuns(above: index),
                branchBelow: branches.contains { $0 <= index && (groups[$0].joinsAt ?? groups.count) > index },
                branchJoins: joins.contains(index),
                goesInto: groups[index].goesInto.flatMap { groups[$0].title ?? groups[$0].place?.displayName }
            )
        }
        endsWithJoin = !loose.isEmpty
    }

    /// Parts in rows for a wide window: the pan and the bowl side by side when
    /// one is beside the other on the main line, everything else on its own.
    public var wideRows: [[Station]] {
        guard style == .stations else { return stations.map { [$0] } }
        var rows: [[Station]] = []
        var index = 0
        while index < stations.count {
            if index + 1 < stations.count, pairs(stations[index], stations[index + 1]) {
                // The main one on the left, where its line has to run down.
                rows.append([stations[index], stations[index + 1]].sorted { $0.lane == .main && $1.lane == .branch })
                index += 2
            } else {
                rows.append([stations[index]])
                index += 1
            }
        }
        return rows
    }

    /// Parts that fold, as the cards they share: the first on its own, since
    /// it starts open, and the ones after it together. Lines with no heading
    /// get a card to themselves wherever they are.
    public var partCards: [[Station]] {
        var cards: [[Station]] = []
        var hasFirst = false
        var isGathering = false
        for station in stations {
            let isPart = station.group.heading != nil
            if isPart, isGathering {
                cards[cards.count - 1].append(station)
            } else {
                cards.append([station])
                isGathering = isPart && hasFirst
            }
            if isPart { hasFirst = true } else { isGathering = false }
        }
        return cards
    }

    private func pairs(_ first: Station, _ second: Station) -> Bool {
        guard first.lane != second.lane else { return false }
        let branch = first.lane == .branch ? first : second
        let main = first.lane == .branch ? second : first
        // Not when the line joins between them: the bowl is on its way into
        // this very pan, so it goes above.
        return branch.group.goesInto != nil && main.mainBelow && !second.branchJoins
            && !first.group.isOnlyLinks && !second.group.isOnlyLinks
    }
}
