import SwiftUI

/// The pan, the pot, the bowl: line drawings from the recipes art board, all
/// on a 24 by 24 grid with round ends.
///
/// SF Symbols has a frying pan but no bowl, no pot with its lid on and no
/// instant pot, and one borrowed symbol among drawn ones looked like a
/// mistake. Drawn from the board's own path data rather than traced by hand,
/// so they are the pictures that were agreed.
enum RecipeGlyph: CaseIterable {
    case pan, pot, instantPot, bowl, stove, oven, microwave, chopper, list

    init(_ place: RecipePlace?) {
        switch place {
        case .pan: self = .pan
        case .pot: self = .pot
        case .instantPot: self = .instantPot
        case .bowl: self = .bowl
        case .stove: self = .stove
        case .oven: self = .oven
        case .microwave: self = .microwave
        case .chopper: self = .chopper
        case nil: self = .list
        }
    }

    var pathData: String {
        switch self {
        case .pan: "M1.8 8.8h14.4c0 5.4-1.8 8.2-5.2 8.2H7c-3.4 0-5.2-2.8-5.2-8.2zM16.2 10.6l6-2.8"
        case .pot: "M5.5 10.5h13v5.8a2.7 2.7 0 0 1-2.7 2.7H8.2a2.7 2.7 0 0 1-2.7-2.7zM4 10.5h16M7 10.5c.3-2 2.3-3.2 5-3.2s4.7 1.2 5 3.2M12 7.2V5.5M5.5 13.5H3M21 13.5h-2.5"
        case .instantPot: "M6 9.5h12v8a2.5 2.5 0 0 1-2.5 2.5h-7A2.5 2.5 0 0 1 6 17.5zM4.5 9.5h15M6.5 9.5c.2-2.6 2.3-4 5.5-4s5.3 1.4 5.5 4M12 5.5v-2M10 15h4"
        case .bowl: "M3 9.5h18c0 5.4-3.6 9-9 9s-9-3.6-9-9zM9 18.5h6"
        case .stove: "M12.2 3.5c.8 3.2-5 5.7-5 10.8a5.2 5.2 0 0 0 10.3.6c.3-2.4-.8-4.3-2-5.6-.2 1.3-.8 2.1-1.7 2.5.4-3.2-.2-6.4-1.6-8.3z"
        case .oven: "M4.5 4h15v16h-15zM4.5 8.7h15M8 12h8v4.7H8zM8 6.4h.01M11 6.4h.01"
        // Not on the board, which has no microwave: the oven's lines, lying down.
        case .microwave: "M3 6h18v12H3zM5.8 9h8.4v6H5.8zM17.6 9.3h.01M17.6 12h.01M17.6 14.7h.01"
        case .chopper: "M7 8.2h10l-1.2 7.3H8.2zM6.5 15.5h11V20h-11zM8 8.2V6.3h8v1.9M12 6.3V4M9.5 3.8h5M12 15.5v-3.5M10 13l4-1.5"
        case .list: "M9.5 6.5H19M9.5 12H19M9.5 17.5H16M5 6.5h.01M5 12h.01M5 17.5h.01"
        }
    }

    private static let paths: [RecipeGlyph: Path] = Dictionary(uniqueKeysWithValues: allCases.map { ($0, VectorPath.path(from: $0.pathData)) })

    var path: Path { Self.paths[self] ?? Path() }
}

/// One of them, in whatever colour it's given. Scales with the text beside it,
/// unless it's `fixed` inside a circle or a tile that doesn't.
struct RecipeGlyphView: View {
    private let glyph: RecipeGlyph
    @ScaledMetric private var scaled: CGFloat
    private let fixed: CGFloat?
    private let weight: CGFloat

    init(_ glyph: RecipeGlyph, size: CGFloat = 24, weight: CGFloat = 2, relativeTo style: Font.TextStyle = .body) {
        self.glyph = glyph
        self.weight = weight
        fixed = nil
        _scaled = ScaledMetric(wrappedValue: size, relativeTo: style)
    }

    init(fixed glyph: RecipeGlyph, size: CGFloat, weight: CGFloat = 2) {
        self.glyph = glyph
        self.weight = weight
        fixed = size
        _scaled = ScaledMetric(wrappedValue: size)
    }

    var body: some View {
        let size = fixed ?? scaled
        GlyphShape(glyph: glyph)
            .stroke(style: StrokeStyle(lineWidth: weight * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct GlyphShape: Shape {
    let glyph: RecipeGlyph

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        return glyph.path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale))
    }
}

/// Reads an SVG path's `d`: the commands the board's drawings use, which are
/// moves, lines, curves, smooth curves, arcs and closes.
enum VectorPath {
    static func path(from data: String) -> Path {
        var path = Path()
        var scanner = Scanner(data)
        var current = CGPoint.zero
        var start = CGPoint.zero
        /// The last curve's second handle, which a smooth curve mirrors.
        var handle: CGPoint?
        var command: Character = "M"

        while let next = scanner.command(after: command) {
            command = next
            let relative = command.isLowercase
            func point() -> CGPoint? {
                guard let x = scanner.number(), let y = scanner.number() else { return nil }
                return relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
            }
            var newHandle: CGPoint?

            switch Character(command.lowercased()) {
            case "m":
                guard let to = point() else { return path }
                path.move(to: to)
                current = to
                start = to
                // More pairs after a move are lines.
                command = relative ? "l" : "L"
            case "l":
                guard let to = point() else { return path }
                path.addLine(to: to)
                current = to
            case "h":
                guard let x = scanner.number() else { return path }
                current.x = relative ? current.x + x : x
                path.addLine(to: current)
            case "v":
                guard let y = scanner.number() else { return path }
                current.y = relative ? current.y + y : y
                path.addLine(to: current)
            case "c":
                guard let first = point(), let second = point(), let to = point() else { return path }
                path.addCurve(to: to, control1: first, control2: second)
                (current, newHandle) = (to, second)
            case "s":
                guard let second = point(), let to = point() else { return path }
                let first = handle.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                path.addCurve(to: to, control1: first, control2: second)
                (current, newHandle) = (to, second)
            case "a":
                guard let rx = scanner.number(), let ry = scanner.number(), scanner.number() != nil,
                      let large = scanner.flag(), let sweep = scanner.flag(), let to = point() else { return path }
                addArc(to: &path, from: current, to: to, rx: rx, ry: ry, large: large, sweep: sweep)
                current = to
            case "z":
                path.closeSubpath()
                current = start
            default:
                return path
            }
            handle = newHandle
        }
        return path
    }

    /// An upright elliptical arc as cubic curves, a quarter turn at most in
    /// each: the endpoint-to-centre sums from the SVG specification, without
    /// the rotation none of these drawings use.
    private static func addArc(to path: inout Path, from: CGPoint, to: CGPoint, rx: Double, ry: Double, large: Bool, sweep: Bool) {
        var (rx, ry) = (abs(rx), abs(ry))
        guard from != to, rx > 0, ry > 0 else { return path.addLine(to: to) }
        let half = CGPoint(x: (from.x - to.x) / 2, y: (from.y - to.y) / 2)
        let reach = (half.x * half.x) / (rx * rx) + (half.y * half.y) / (ry * ry)
        if reach > 1 {
            rx *= reach.squareRoot()
            ry *= reach.squareRoot()
        }
        let a = rx * rx * half.y * half.y + ry * ry * half.x * half.x
        var factor = (max(rx * rx * ry * ry - a, 0) / a).squareRoot()
        if large == sweep { factor = -factor }
        let offset = CGPoint(x: factor * rx * half.y / ry, y: -factor * ry * half.x / rx)
        let centre = CGPoint(x: offset.x + (from.x + to.x) / 2, y: offset.y + (from.y + to.y) / 2)

        let first = atan2((half.y - offset.y) / ry, (half.x - offset.x) / rx)
        let last = atan2((-half.y - offset.y) / ry, (-half.x - offset.x) / rx)
        var turn = last - first
        if sweep, turn < 0 { turn += 2 * .pi }
        if !sweep, turn > 0 { turn -= 2 * .pi }

        let pieces = max(Int((abs(turn) / (.pi / 2)).rounded(.up)), 1)
        let step = turn / Double(pieces)
        let pull = 4.0 / 3 * tan(step / 4)
        var angle = first
        for _ in 0..<pieces {
            let next = angle + step
            func on(_ t: Double) -> CGPoint { CGPoint(x: centre.x + rx * cos(t), y: centre.y + ry * sin(t)) }
            let (begin, end) = (on(angle), on(next))
            path.addCurve(
                to: end,
                control1: CGPoint(x: begin.x - pull * rx * sin(angle), y: begin.y + pull * ry * cos(angle)),
                control2: CGPoint(x: end.x + pull * rx * sin(next), y: end.y - pull * ry * cos(next))
            )
            angle = next
        }
    }

    /// Numbers as SVG packs them: "1.8-5.2" is two, and so is ".6.4".
    private struct Scanner {
        private let characters: [Character]
        private var index = 0

        init(_ text: String) { characters = Array(text) }

        private mutating func skipSeparators() {
            while index < characters.count, characters[index] == " " || characters[index] == "," { index += 1 }
        }

        /// The next command, or the last one again when numbers follow with
        /// none in front. Nil at the end.
        mutating func command(after last: Character) -> Character? {
            skipSeparators()
            guard index < characters.count else { return nil }
            if characters[index].isLetter {
                index += 1
                return characters[index - 1]
            }
            return last
        }

        mutating func number() -> Double? {
            skipSeparators()
            let start = index
            var sawPoint = false
            while index < characters.count {
                let character = characters[index]
                if character == "-" {
                    guard index == start else { break }
                } else if character == "." {
                    guard !sawPoint else { break }
                    sawPoint = true
                } else if !character.isNumber {
                    break
                }
                index += 1
            }
            return Double(String(characters[start..<index]))
        }

        mutating func flag() -> Bool? {
            skipSeparators()
            guard index < characters.count, characters[index] == "0" || characters[index] == "1" else { return nil }
            index += 1
            return characters[index - 1] == "1"
        }
    }
}
