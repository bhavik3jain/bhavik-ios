import Core
import Foundation

/// One idea as the screens read it.
struct MealIdea: Identifiable, Equatable, Sendable {
    /// `SharedMealIdea.uri`.
    let id: String
    var title: String
    var category = ""
    var group = ""
    var variants: [String] = []
    var link = ""
    var notes = ""
    var sortOrder = 0.0
    var createdAt = Date.distantPast
    var prep: [PrepStep] = []
    /// The saved recipe it's linked to, which may not be on this device.
    var recipeKey = ""
    var recipeName = ""

    /// Filed with the breakfasts, by its heading.
    var isBreakfast: Bool {
        let heading = MealText.folded("\(category) \(group)")
        return ["breakfast", "brunch"].contains { heading.contains($0) }
    }

    static func isOrdered(_ lhs: MealIdea, before rhs: MealIdea) -> Bool {
        (lhs.sortOrder, lhs.createdAt, lhs.id) < (rhs.sortOrder, rhs.createdAt, rhs.id)
    }
}

extension MealIdea {
    init?(_ idea: SharedMealIdea) {
        guard !idea.isGone, let title = MealText.trimmed(idea.title) else { return nil }
        self.init(
            id: idea.uri,
            title: title,
            category: MealText.trimmed(idea.category) ?? "",
            group: MealText.trimmed(idea.group) ?? "",
            variants: idea.variants,
            link: idea.link,
            notes: idea.notes,
            sortOrder: idea.sortOrder,
            createdAt: idea.createdAt,
            prep: idea.prep,
            recipeKey: idea.recipeKey,
            recipeName: MealText.trimmed(idea.recipeName) ?? ""
        )
    }
}

/// The ideas under their headings.
struct MealIdeaBook: Equatable {
    struct Group: Identifiable, Equatable {
        /// "" for the ones straight under the category.
        let title: String
        var ideas: [MealIdea]
        var id: String { MealText.folded(title) }
    }

    struct Category: Identifiable, Equatable {
        /// "" for the ones with no category.
        let title: String
        var groups: [Group]
        var id: String { MealText.folded(title) }
        var ideas: [MealIdea] { groups.flatMap(\.ideas) }
    }

    /// In the order they were first added, which for a pasted list is the
    /// list's own. The ones with no category come last.
    let categories: [Category]

    /// - Parameter query: only the ideas with all of its words, in the title,
    ///   a variation or a heading.
    init(_ ideas: [MealIdea], matching query: String = "") {
        let words = MealText.folded(query).split(separator: " ")
        var categories: [Category] = []
        for idea in ideas.sorted(by: MealIdea.isOrdered) {
            let text = MealText.folded(([idea.title, idea.category, idea.group] + idea.variants).joined(separator: " "))
            guard words.allSatisfy({ text.contains($0) }) else { continue }
            let key = MealText.folded(idea.category)
            let index = categories.firstIndex { $0.id == key } ?? {
                categories.append(Category(title: idea.category, groups: []))
                return categories.count - 1
            }()
            if let group = categories[index].groups.firstIndex(where: { $0.id == MealText.folded(idea.group) }) {
                categories[index].groups[group].ideas.append(idea)
            } else {
                // Ungrouped ones go first: under a group's heading they'd read as part of it.
                let group = Group(title: idea.group, ideas: [idea])
                categories[index].groups.insert(group, at: idea.group.isEmpty ? 0 : categories[index].groups.count)
            }
        }
        self.categories = categories.filter { !$0.title.isEmpty } + categories.filter(\.title.isEmpty)
    }

    var isEmpty: Bool { categories.isEmpty }
}

extension [MealIdea] {
    /// The idea `title` is, with or without one of its variations.
    func idea(for title: String) -> MealIdea? {
        let whole = MealText.squeezed(title)
        guard !whole.isEmpty else { return nil }
        if let exact = first(where: { MealText.squeezed($0.title) == whole }) { return exact }
        let base = MealText.squeezed(MealTitle(title).base)
        return first { MealText.squeezed($0.title) == base }
    }

    /// Every category in use, once each, in the order they're listed.
    var categoryTitles: [String] { distinct(\.category) }

    func groupTitles(in category: String) -> [String] {
        filter { MealText.folded($0.category) == MealText.folded(category) }.distinct(\.group)
    }

    private func distinct(_ text: KeyPath<MealIdea, String>) -> [String] {
        var seen: Set<String> = [""]
        return sorted(by: MealIdea.isOrdered).map { $0[keyPath: text] }.filter { seen.insert(MealText.folded($0)).inserted }
    }
}

/// An idea offered under the field as a meal is typed.
struct MealSuggestion: Identifiable, Equatable {
    /// What's shown: "Curry + Rice (Chickpea)".
    let title: String
    /// What the field becomes.
    let text: String
    /// The idea it came from, for when it was last had.
    let ideaTitle: String
    var id: String { text }

    /// The ideas that match what's typed: first those that start with it, then
    /// those with a word that does, then anywhere in them. After a "+" it goes
    /// by the last part too, and keeps the rest: "Soup + gar" becomes
    /// "Soup + Garlic Bread".
    static func matching(_ typed: String, in ideas: [MealIdea], limit: Int = 4) -> [MealSuggestion] {
        guard MealText.trimmed(typed) != nil else { return [] }
        var found = ranked(typed, ideas, prefix: "")
        // Not when the "+" is part of an idea's own title: halfway through
        // "Curry + Rice" it isn't something on the side of curry.
        if found.isEmpty, let plus = typed.lastIndex(of: "+") {
            let kept = typed[...plus].trimmingCharacters(in: .whitespaces) + " "
            found += ranked(String(typed[typed.index(after: plus)...]), ideas, prefix: kept)
        }
        var seen: Set<String> = [MealText.folded(typed)]
        return Array(found.filter { seen.insert(MealText.folded($0.text)).inserted }.prefix(limit))
    }

    private static func ranked(_ typed: String, _ ideas: [MealIdea], prefix: String) -> [MealSuggestion] {
        let query = MealText.folded(typed)
        guard !query.isEmpty else { return [] }
        let sorted = ideas.sorted(by: MealIdea.isOrdered)
        var ranked: [(rank: Int, suggestion: MealSuggestion)] = []
        for idea in sorted {
            if let rank = rank(query, in: idea.title) {
                ranked.append((rank, MealSuggestion(title: idea.title, text: prefix + idea.title, ideaTitle: idea.title)))
                continue
            }
            for variant in idea.variants {
                guard let rank = rank(query, in: variant) else { continue }
                let title = MealTitle.joined(idea.title, variant)
                ranked.append((rank + 3, MealSuggestion(title: title, text: prefix + title, ideaTitle: idea.title)))
            }
        }
        // By place as well as rank: `sorted` doesn't promise to keep equal ones in order.
        return ranked.enumerated()
            .sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
            .map(\.element.suggestion)
    }

    private static func rank(_ query: String, in title: String) -> Int? {
        let title = MealText.folded(title)
        if title.hasPrefix(query) { return 0 }
        if title.contains(" " + query) { return 1 }
        return title.contains(query) ? 2 : nil
    }
}

enum MealLink {
    /// A web address someone typed or pasted, "https://" or not; nil when it
    /// isn't one the in-app browser can open.
    static func url(_ text: String) -> URL? {
        guard let text = MealText.trimmed(text), !text.contains(where: \.isWhitespace) else { return nil }
        let isWeb = ["http://", "https://"].contains { text.lowercased().hasPrefix($0) }
        guard isWeb || !text.contains("://"),
              let url = URL(string: isWeb ? text : "https://" + text),
              let host = url.host(), host.contains(".")
        else { return nil }
        return url
    }
}

/// An idea being written. Nothing reaches the store until Done.
struct MealIdeaDraft: Equatable {
    var title = ""
    var category = ""
    var group = ""
    /// One a line.
    var variantsText = ""
    var link = ""
    var notes = ""
    var prep: [PrepStep] = []
    var recipeKey = ""
    var recipeName = ""

    /// Links it to a saved recipe and takes copies of its steps. The idea's
    /// own stay: they're about how this household makes it.
    ///
    /// - Parameter key: `RecipeCatalogueProviding.linkKey`.
    mutating func link(to recipe: RecipeCatalogueItem, key: String) {
        recipeKey = key
        recipeName = recipe.name
        prep = prep.adding(recipe.prep)
        if MealText.trimmed(title) == nil { title = recipe.name }
    }

    /// Its steps stay, which are the idea's now.
    mutating func unlink() { (recipeKey, recipeName) = ("", "") }

    var isLinked: Bool { !recipeKey.isEmpty || !recipeName.isEmpty }

    var variants: [String] {
        var seen: Set<String> = []
        return variantsText.split(whereSeparator: \.isNewline)
            .compactMap { MealText.trimmed(String($0)) }
            .filter { seen.insert(MealText.folded($0)).inserted }
    }

    var canSave: Bool { MealText.trimmed(title) != nil }
}

extension MealIdeaDraft {
    init(_ idea: MealIdea) {
        self.init(
            title: idea.title,
            category: idea.category,
            group: idea.group,
            variantsText: idea.variants.joined(separator: "\n"),
            link: idea.link,
            notes: idea.notes,
            prep: idea.prep,
            recipeKey: idea.recipeKey,
            recipeName: idea.recipeName
        )
    }
}
