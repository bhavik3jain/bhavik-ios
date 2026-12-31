import Foundation

/// A list of meals as it's kept in Notes, read into ideas: plain lines are
/// categories, bullets are meals, and what's nested under a bullet is either
/// the meals of a group ("Weeknight") or the variations of one meal
/// ("Soup": lentil, tomato).
///
/// Which of the two can't be known from the text, so it's guessed here and
/// each guess can be turned over in the preview (`kinds`).
struct MealPaste: Equatable {
    enum Kind: Equatable, Sendable {
        /// The bullet is a heading, and what's under it are meals.
        case group
        /// The bullet is a meal, and what's under it are its variations.
        case variants
    }

    struct Node: Identifiable, Equatable {
        /// Its place in the list, "2.0.3", the same however often it's read.
        let id: String
        let title: String
        let link: String
        var children: [Node] = []
        /// The guess. Means nothing without children.
        var kind = Kind.variants
    }

    struct Category: Identifiable, Equatable {
        let id: String
        /// "" for bullets with no heading over them.
        let title: String
        var nodes: [Node]
    }

    let categories: [Category]
    /// Lines that are neither a category nor a meal: the list's own title.
    let ignored: [String]

    var isEmpty: Bool { categories.isEmpty }

    init(_ text: String) {
        let lines = text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline).compactMap { Line(String($0)) }
        // Nothing's bulleted, so nothing's a heading either: a plain list of meals.
        let isPlain = !lines.contains(where: \.isBullet)

        var categories: [(title: String, bullets: [Line])] = []
        var ignored: [String] = []
        for line in lines {
            if line.isBullet || isPlain {
                if categories.isEmpty { categories.append(("", [])) }
                categories[categories.count - 1].bullets.append(line)
            } else {
                // A heading with another right after it heads nothing.
                if let last = categories.last, last.bullets.isEmpty { ignored.append(categories.removeLast().title) }
                categories.append((line.heading, []))
            }
        }
        if let last = categories.last, last.bullets.isEmpty { ignored.append(categories.removeLast().title) }

        // One heading used twice is one category.
        var merged: [(title: String, bullets: [Line])] = []
        for category in categories {
            if let index = merged.firstIndex(where: { MealText.folded($0.title) == MealText.folded(category.title) }) {
                merged[index].bullets += category.bullets
            } else {
                merged.append(category)
            }
        }
        self.ignored = ignored
        self.categories = merged.enumerated().map { index, category in
            var nodes = Self.tree(category.bullets, id: "\(index)")
            // Every bullet has meals under it, so the bullets are the headings.
            if nodes.allSatisfy({ !$0.children.isEmpty }) {
                for index in nodes.indices { nodes[index].kind = .group }
            }
            return Category(id: "\(index)", title: category.title, nodes: nodes)
        }
    }

    /// Nests each bullet under the nearest one before it that's further left.
    private static func tree(_ lines: [Line], id: String) -> [Node] {
        var nodes: [Node] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            var end = index + 1
            while end < lines.count, lines[end].indent > line.indent { end += 1 }
            let nodeID = "\(id).\(nodes.count)"
            nodes.append(Node(
                id: nodeID,
                title: line.title,
                link: line.link,
                children: tree(Array(lines[(index + 1)..<end]), id: nodeID)
            ))
            index = end
        }
        return nodes
    }

    // MARK: - Into ideas

    /// The ideas it comes to, in the list's order.
    ///
    /// - Parameter kinds: the guesses someone turned over, by node.
    func ideas(kinds: [Node.ID: Kind] = [:]) -> [MealIdeaDraft] {
        categories.flatMap { category in
            category.nodes.flatMap { ideas($0, under: category.title.isEmpty ? [] : [category.title], kinds: kinds) }
        }
    }

    private func ideas(_ node: Node, under path: [String], kinds: [Node.ID: Kind]) -> [MealIdeaDraft] {
        if !node.children.isEmpty, (kinds[node.id] ?? node.kind) == .group {
            return node.children.flatMap { ideas($0, under: path + [node.title], kinds: kinds) }
        }
        let variants = Self.descendants(of: node)
        return [MealIdeaDraft(
            title: node.title,
            category: path.first ?? "",
            group: path.dropFirst().joined(separator: " · "),
            variantsText: variants.map(\.title).joined(separator: "\n"),
            link: node.link,
            // A variation has no link of its own to keep it in.
            notes: variants.filter { !$0.link.isEmpty }.map { "\($0.title): \($0.link)" }.joined(separator: "\n")
        )]
    }

    private static func descendants(of node: Node) -> [Node] {
        node.children.flatMap { [$0] + descendants(of: $0) }
    }

    /// The ideas as they'd be saved, and which are there already, in the store
    /// or higher up in the same list.
    func review(kinds: [Node.ID: Kind] = [:], existing: [String]) -> [Reviewed] {
        var seen = Set(existing.map(MealText.squeezed))
        return ideas(kinds: kinds).enumerated().map { index, idea in
            Reviewed(id: index, idea: idea, isNew: seen.insert(MealText.squeezed(idea.title)).inserted)
        }
    }

    /// One line of the preview.
    enum Row: Identifiable, Equatable {
        case group(Node, level: Int)
        case meal(Node, Reviewed, level: Int)

        var id: String {
            switch self {
            case .group(let node, _), .meal(let node, _, _): node.id
            }
        }
    }

    /// The preview: each category with its groups and meals, a group's meals a
    /// level further in.
    func preview(kinds: [Node.ID: Kind] = [:], existing: [String]) -> [(category: Category, rows: [Row])] {
        var reviewed = review(kinds: kinds, existing: existing)[...]
        func rows(_ nodes: [Node], level: Int) -> [Row] {
            nodes.flatMap { node -> [Row] in
                if !node.children.isEmpty, (kinds[node.id] ?? node.kind) == .group {
                    return [.group(node, level: level)] + rows(node.children, level: level + 1)
                }
                // `review` walks the list in this same order.
                return reviewed.popFirst().map { [.meal(node, $0, level: level)] } ?? []
            }
        }
        return categories.map { ($0, rows($0.nodes, level: 0)) }
    }

    struct Reviewed: Identifiable, Equatable {
        let id: Int
        let idea: MealIdeaDraft
        let isNew: Bool
    }
}

// MARK: - Lines

private extension MealPaste {
    struct Line {
        let indent: Int
        let isBullet: Bool
        let title: String
        let link: String

        /// A heading without the marks some people put on one: "## Soups:".
        var heading: String {
            var text = Substring(title)
            while text.hasSuffix(":") { text = text.dropLast() }
            return MealText.trimmed(String(text)) ?? title
        }

        /// Nil for a blank line, and for a bullet with nothing after it.
        init?(_ raw: String) {
            var indent = 0
            var rest = Substring(raw)
            func skipSpace() {
                while let first = rest.first, first.isWhitespace || first == "\u{200B}" || first == "\u{FEFF}" {
                    // A tab goes to the next stop, as an editor shows it.
                    indent = first == "\t" ? (indent / 4 + 1) * 4 : indent + 1
                    rest.removeFirst()
                }
            }
            skipSpace()
            self.indent = indent
            let bulleted = Self.dropBullet(rest)
            isBullet = bulleted != nil
            var text = String(bulleted ?? rest)
            if !isBullet { text = String(text.drop { $0 == "#" }) }
            (title, link) = Self.link(in: text)
            guard !title.isEmpty else { return nil }
        }

        /// What's after the bullet, and after the box when it's a checklist;
        /// nil for a line without one.
        private static func dropBullet(_ text: Substring) -> Substring? {
            guard let first = text.first else { return nil }
            var rest = text.dropFirst()
            switch first {
            case "•", "◦", "▪", "‣", "⁃":
                break
            case "*", "-", "–":
                // "-ish" and "*new*" aren't bullets.
                guard rest.first?.isWhitespace ?? true else { return nil }
            default:
                return nil
            }
            rest = rest.drop(while: \.isWhitespace)
            for box in ["[ ]", "[x]", "[X]", "[]"] where rest.hasPrefix(box) {
                // "[x](https://…)" is a link, called x.
                guard !rest.dropFirst(box.count).hasPrefix("(") else { continue }
                return rest.dropFirst(box.count)
            }
            return rest
        }

        /// Takes a link out of a line: "[Title](https://…)", or an address
        /// anywhere in it, "Title: https://…".
        private static func link(in text: String) -> (title: String, link: String) {
            if let markdown = markdownLink(in: text) { return markdown }
            let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let index = words.firstIndex(where: { word in
                ["http://", "https://"].contains { word.lowercased().drop { "<(".contains($0) }.hasPrefix($0) }
            }) else { return (tidy(text), "") }
            var link = Substring(words[index]).drop { "<(".contains($0) }
            while let last = link.last, ">,;".contains(last) || (last == ")" && !link.contains("(")) || last == "." { link.removeLast() }
            let title = tidy((words[..<index] + words[(index + 1)...]).joined(separator: " "), beforeLink: true)
            guard title.isEmpty else { return (title, String(link)) }
            // An address by itself goes by its site.
            let host = URL(string: String(link))?.host() ?? String(link)
            return (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host, String(link))
        }

        private static func markdownLink(in text: String) -> (title: String, link: String)? {
            guard let middle = text.range(of: "]("), let open = text[..<middle.lowerBound].lastIndex(of: "[") else { return nil }
            // An address can have brackets in it: ".../Curry_(dish)".
            var depth = 1
            var end = middle.upperBound
            while end < text.endIndex {
                if text[end] == "(" { depth += 1 }
                if text[end] == ")" { depth -= 1 }
                if depth == 0 { break }
                end = text.index(after: end)
            }
            guard depth == 0 else { return nil }
            let name = String(text[text.index(after: open)..<middle.lowerBound])
            // [Title](https://… "tooltip")
            let link = text[middle.upperBound..<end].split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
            let title = tidy(String(text[..<open]) + name + String(text[text.index(after: end)...]))
            return (title.isEmpty ? link : title, link)
        }

        private static func tidy(_ text: String, beforeLink: Bool = false) -> String {
            var text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            for mark in ["**", "__"] where text.count > 2 * mark.count && text.hasPrefix(mark) && text.hasSuffix(mark) {
                text = String(text.dropFirst(mark.count).dropLast(mark.count))
            }
            guard beforeLink else { return text }
            while let last = text.last, ":-–—".contains(last) || last.isWhitespace { text.removeLast() }
            return text
        }
    }
}
