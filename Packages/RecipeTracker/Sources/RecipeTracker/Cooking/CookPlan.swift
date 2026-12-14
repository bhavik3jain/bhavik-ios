import Foundation

/// One line at a time, through a recipe's parts in the order they're written.
public struct CookPlan: Equatable, Sendable {
    public struct Step: Identifiable, Equatable, Sendable {
        /// Its position among the steps, from zero.
        public let id: Int
        /// Index into `parts`.
        public let part: Int
        public let line: RecipeLine
        /// "Ingredients" or "Method", when the line is under one.
        public let subheading: String?
    }

    public struct Part: Identifiable, Equatable, Sendable {
        public let id: Int
        public let group: RecipeGroup
        /// "Pan", or the first words of lines that came with no heading.
        public let title: String
        public let steps: Range<Int>
        /// "Pan", for a bowl that goes into it.
        public let goesInto: String?

        /// The icon for the switcher: only the part's own place. "Final" is in
        /// the pan too, but two pans side by side say nothing.
        public var place: RecipePlace? { group.inheritsPlace ? nil : group.place }
    }

    public let steps: [Step]
    public let parts: [Part]

    public init(_ note: RecipeNote) {
        var steps: [Step] = []
        var parts: [Part] = []
        for group in note.groups {
            let first = steps.count
            for block in group.blocks {
                // A web address is somewhere to look, not something to do.
                for line in block.lines where !line.text.isEmpty && line.link == nil {
                    steps.append(Step(id: steps.count, part: parts.count, line: line, subheading: block.subheading?.title))
                }
            }
            guard steps.count > first else { continue }
            parts.append(Part(
                id: parts.count,
                group: group,
                title: group.title ?? steps[first].line.text,
                steps: first..<steps.count,
                goesInto: group.goesInto.flatMap { note.groups[$0].title ?? note.groups[$0].place?.displayName }
            ))
        }
        self.steps = steps
        self.parts = parts
    }

    public var isEmpty: Bool { steps.isEmpty }

    /// The step showing a line of the note, for opening at the time that was
    /// tapped, or at a timer that's running.
    public func step(forLine id: Int) -> Int? { steps.first { $0.line.id == id }?.id }

    /// What can be got on with while a timer runs at `step`: a part the note
    /// says goes in later, and not one it has been silent about. The bowl,
    /// while the pan simmers.
    public func meanwhile(at step: Int, finished: Set<Int>) -> Part? {
        guard steps.indices.contains(step) else { return nil }
        let here = parts[steps[step].part].group.id
        return parts.first { part in
            guard let joins = part.group.joinsAt, part.group.id != here, !finished.contains(part.id) else { return false }
            return joins > here
        }
    }

    /// "while it simmers", in the line's own verb when it has one we know.
    public static func whileIt(_ text: String) -> String {
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        let verbs: [(stems: [String], says: String)] = [
            (["simmer", "simmers", "simmering"], "simmers"), (["boil", "boils", "boiling"], "boils"),
            (["steam", "steams", "steaming"], "steams"), (["bake", "bakes", "baking"], "bakes"),
            (["roast", "roasting"], "roasts"), (["fry", "frying"], "fries"), (["soak", "soaking"], "soaks"),
            (["rest", "resting"], "rests"), (["chill", "refrigerate", "fridge", "cool"], "chills"),
        ]
        return "while it \(verbs.first { !words.isDisjoint(with: $0.stems) }?.says ?? "cooks")"
    }
}

/// Where someone is in a recipe, remembering how far they got in each part:
/// going over to the bowl and back lands on the line they left.
public struct CookPosition: Codable, Equatable, Sendable {
    public private(set) var step: Int
    private var left: [Int: Int] = [:]

    public init(step: Int = 0) { self.step = step }

    public mutating func next(in plan: CookPlan) { go(to: step + 1, in: plan) }
    public mutating func back(in plan: CookPlan) { go(to: step - 1, in: plan) }

    public mutating func go(to wanted: Int, in plan: CookPlan) {
        guard !plan.isEmpty else { return }
        step = min(max(wanted, 0), plan.steps.count - 1)
        left[plan.steps[step].part] = step
    }

    public mutating func go(toPart part: Int, in plan: CookPlan) {
        guard plan.parts.indices.contains(part) else { return }
        if plan.steps.indices.contains(step) { left[plan.steps[step].part] = step }
        go(to: left[part] ?? plan.parts[part].steps.lowerBound, in: plan)
    }

    public func isFirst(in plan: CookPlan) -> Bool { step <= 0 }
    /// No line turned yet, in any part.
    public var isUntouched: Bool { step == 0 && left.values.allSatisfy { $0 == 0 } }
    public func isLast(in plan: CookPlan) -> Bool { step >= plan.steps.count - 1 }

    /// The parts whose last line has been reached.
    public func finishedParts(in plan: CookPlan) -> Set<Int> {
        Set(left.filter { part, step in plan.parts.indices.contains(part) && step >= plan.parts[part].steps.upperBound - 1 }.keys)
    }
}
