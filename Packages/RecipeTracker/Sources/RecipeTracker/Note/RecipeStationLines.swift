import CoreGraphics

/// The lines down the side of a recipe, worked out from where its icons
/// landed: the main one through everything that happens in the pan, and one
/// for each bowl, curving in where the bowl goes into it. The same sums for
/// the phone's single column and the Mac's pan and bowl side by side.
struct RecipeStationLines: Equatable {
    enum Step: Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(to: CGPoint, CGPoint, CGPoint)
        case corner(to: CGPoint, around: CGPoint)
    }

    private(set) var main: [[Step]] = []
    private(set) var branches: [[Step]] = []

    /// How far above the icon it joins a narrow branch starts to curve.
    static let joinHeight: CGFloat = 40
    /// Where a wide branch crosses over, above the icon it joins.
    static let crossing: CGFloat = 32
    private static let cornerRadius: CGFloat = 20
    /// Lanes closer than this curve straight into each other.
    private static let narrow: CGFloat = 70

    /// - Parameters:
    ///   - icons: each part's icon, by its group's id.
    ///   - foot: the bottom of the drawing, where a bowl that never finds
    ///     a line to join meets the main one.
    init(plan: RecipeStationPlan, icons: [Int: CGRect], foot: CGFloat) {
        let onMain = plan.stations.filter { $0.lane == .main && icons[$0.id] != nil }
        for (above, below) in zip(onMain, onMain.dropFirst()) where above.mainBelow && below.mainAbove {
            guard let from = icons[above.id], let to = icons[below.id] else { continue }
            main.append([.move(from.centre), .line(to.centre)])
        }
        if plan.endsWithJoin, let last = onMain.last(where: \.mainBelow).flatMap({ icons[$0.id] }) {
            main.append([.move(last.centre), .line(CGPoint(x: last.midX, y: foot))])
        }

        for station in plan.stations where station.lane == .branch && station.group.goesInto != nil {
            guard let from = icons[station.id]?.centre else { continue }
            let end: CGPoint
            if let joins = station.group.joinsAt.flatMap({ icons[$0] }) {
                end = CGPoint(x: joins.midX, y: joins.minY)
            } else if let target = station.group.goesInto.flatMap({ icons[$0] }) {
                end = CGPoint(x: target.midX, y: foot)
            } else {
                continue
            }
            branches.append(Self.branch(from: from, to: end))
        }
    }

    private static func branch(from: CGPoint, to end: CGPoint) -> [Step] {
        guard abs(from.x - end.x) > narrow else {
            let top = max(end.y - joinHeight, from.y)
            let height = end.y - top
            return [
                .move(from),
                .line(CGPoint(x: from.x, y: top)),
                .curve(to: end, CGPoint(x: from.x, y: top + height * 0.75), CGPoint(x: end.x, y: top + height * 0.2)),
            ]
        }
        let y = max(end.y - crossing, from.y)
        let radius = min(cornerRadius, abs(from.x - end.x) / 2, max(end.y - y, 0))
        let way: CGFloat = end.x < from.x ? -1 : 1
        return [
            .move(from),
            .line(CGPoint(x: from.x, y: max(y - radius, from.y))),
            .corner(to: CGPoint(x: from.x + way * radius, y: y), around: CGPoint(x: from.x, y: y)),
            .line(CGPoint(x: end.x - way * radius, y: y)),
            .corner(to: CGPoint(x: end.x, y: y + radius), around: CGPoint(x: end.x, y: y)),
            .line(end),
        ]
    }
}

private extension CGRect {
    var centre: CGPoint { CGPoint(x: midX, y: midY) }
}
