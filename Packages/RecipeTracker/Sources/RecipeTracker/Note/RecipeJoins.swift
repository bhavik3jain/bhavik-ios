import Foundation

/// Works out what goes into what, from the lines that say so and the person's
/// own corrections. Nothing is ever joined because two parts merely look
/// related.
enum RecipeJoins {
    /// "Final", "Finally", "Finish": carries on the main line.
    static func isFinal(_ title: String) -> Bool {
        ["final", "finally", "finish", "final step", "final steps", "to finish"].contains(RecipeHeading.key(title))
    }

    static func resolve(_ groups: inout [RecipeGroup], corrections: RecipeCorrections) {
        readLines(&groups)
        applyCorrections(&groups, corrections)
        inheritPlaces(&groups)
    }

    /// A line naming both places: the bowl further up goes into the pan, and
    /// its line joins where this one is.
    private static func readLines(_ groups: inout [RecipeGroup]) {
        for index in groups.indices {
            for blockIndex in groups[index].blocks.indices {
                for lineIndex in groups[index].blocks[blockIndex].lines.indices {
                    guard let transfer = groups[index].blocks[blockIndex].lines[lineIndex].transfer else { continue }
                    guard let source = groups[...index].lastIndex(where: { $0.place == transfer.from }),
                          let target = target(of: transfer, in: index, from: source, groups: groups)
                    else {
                        // No such bowl in this note, so nothing to point at.
                        groups[index].blocks[blockIndex].lines[lineIndex].transfer = nil
                        continue
                    }
                    guard groups[source].goesInto == nil else { continue }
                    groups[source].goesInto = target
                    groups[source].joinsAt = index == source ? join(from: source, into: target, groups: groups) : index
                }
            }
        }
    }

    private static func target(of transfer: RecipeTransfer, in index: Int, from source: Int, groups: [RecipeGroup]) -> Int? {
        if groups[index].place == transfer.to { return index }
        if let above = groups[..<index].lastIndex(where: { $0.place == transfer.to }) { return above }
        // The pan has no part of its own: the lines that say "into pan" are it.
        if index != source { return groups[index].place == nil ? index : nil }
        return groups[(index + 1)...].firstIndex { $0.place == transfer.to }
    }

    /// Where a line joins when no line of the note marks the spot: at the part
    /// it goes into if that's still to come, else at the first one after it
    /// that carries the main line on. Nil when the note ends first.
    private static func join(from source: Int, into target: Int, groups: [RecipeGroup]) -> Int? {
        if target > source { return target }
        return groups.indices.first { $0 > source && continues($0, target: target, groups: groups) }
    }

    /// Whether a part carries on the one everything goes into: it's headed
    /// Final, or it's the same pan again.
    static func continues(_ index: Int, target: Int, groups: [RecipeGroup]) -> Bool {
        guard index > target else { return false }
        if let heading = groups[index].heading, isFinal(heading.title) { return true }
        return groups[index].place != nil && groups[index].place == groups[target].place
    }

    private static func applyCorrections(_ groups: inout [RecipeGroup], _ corrections: RecipeCorrections) {
        for source in groups.indices {
            guard let key = groups[source].heading?.key else { continue }
            switch corrections.goesInto(forHeading: key) {
            case .automatic:
                continue
            case .nothing:
                groups[source].goesInto = nil
                groups[source].joinsAt = nil
            case .heading(let wanted):
                let matches = groups.indices.filter { $0 != source && groups[$0].heading?.key == wanted }
                // A heading that's gone, or itself: leave what the lines say.
                guard let target = matches.first(where: { $0 > source }) ?? matches.last else { continue }
                if let read = groups[source].goesInto, groups[read].heading?.key == wanted { continue }
                groups[source].goesInto = target
                groups[source].joinsAt = join(from: source, into: target, groups: groups)
            }
        }
    }

    /// "Final" has no place of its own, but with a bowl going into the pan
    /// there, it's the pan.
    private static func inheritPlaces(_ groups: inout [RecipeGroup]) {
        let spoken = Dictionary(groups.compactMap { group in
            group.joinsAt.flatMap { at in group.goesInto.map { (at, $0) } }
        }, uniquingKeysWith: { first, _ in first })
        let targets = groups.compactMap(\.goesInto)
        for index in groups.indices where groups[index].place == nil && !groups[index].refusesPlace {
            if let target = spoken[index] {
                groups[index].place = groups[target].place ?? placeNamed(asTargetIn: groups[index])
            } else if let target = targets.last(where: { $0 < index }), continues(index, target: target, groups: groups) {
                groups[index].place = groups[target].place
            }
            groups[index].inheritsPlace = groups[index].place != nil
        }
    }

    private static func placeNamed(asTargetIn group: RecipeGroup) -> RecipePlace? {
        group.lines.compactMap(\.transfer).first?.to
    }
}
