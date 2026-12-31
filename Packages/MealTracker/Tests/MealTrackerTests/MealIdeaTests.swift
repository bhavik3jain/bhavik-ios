import Foundation
import Testing
@testable import MealTracker

private func idea(_ title: String, _ category: String = "", _ group: String = "", variants: [String] = [], order: Double = 0) -> MealIdea {
    MealIdea(id: title, title: title, category: category, group: group, variants: variants, sortOrder: order)
}

@Test func ideasAreListedInTheOrderTheyCame() {
    let book = MealIdeaBook([
        idea("Toast", order: 0), idea("Pizza", "Italian", "Weekend", order: 1), idea("Tacos", "Mexican", order: 2),
        idea("Pasta", "italian ", order: 3), idea("Risotto", "Italian", "weekend", order: 4),
    ])
    #expect(book.categories.map(\.title) == ["Italian", "Mexican", ""])
    #expect(book.categories[0].groups.map(\.title) == ["", "Weekend"], "The ungrouped ones aren't under a group's heading")
    #expect(book.categories[0].ideas.map(\.title) == ["Pasta", "Pizza", "Risotto"])
}

@Test func searchLooksAtVariationsAndHeadingsToo() {
    let ideas = [idea("Curry + Rice", "Staples", variants: ["Chickpea"]), idea("Pizza", "Italian")]
    #expect(MealIdeaBook(ideas, matching: "chick").categories.flatMap(\.ideas).map(\.title) == ["Curry + Rice"])
    #expect(MealIdeaBook(ideas, matching: "italian piz").categories.flatMap(\.ideas).map(\.title) == ["Pizza"])
    #expect(MealIdeaBook(ideas, matching: "sushi").isEmpty)
}

@Test func suggestionsAsAMealIsTyped() {
    let ideas = [idea("Garlic Bread", order: 1), idea("Bread Soup", order: 2), idea("Curry + Rice", variants: ["Chickpea", "Lentil"], order: 3)]
    func texts(_ typed: String) -> [String] { MealSuggestion.matching(typed, in: ideas).map(\.text) }
    #expect(texts("bre") == ["Bread Soup", "Garlic Bread"], "What starts with it comes first")
    #expect(texts("curry + r") == ["Curry + Rice"])
    #expect(texts("chick") == ["Curry + Rice (Chickpea)"])
    #expect(texts("Pasta + gar") == ["Pasta + Garlic Bread"])
    #expect(texts("garlic bread").isEmpty, "Already typed")
    #expect(texts(" ").isEmpty)
}

@Test func aMealIsItsIdeaWithOrWithoutAVariation() {
    let ideas = [idea("Curry + Rice"), idea("Tacos (soft)")]
    #expect(ideas.idea(for: "curry +rice")?.title == "Curry + Rice")
    #expect(ideas.idea(for: "Curry + Rice (Chickpea)")?.title == "Curry + Rice")
    #expect(ideas.idea(for: "Tacos (Soft)")?.title == "Tacos (soft)")
    #expect(ideas.idea(for: "Curry") == nil)
    #expect(MealTitle("Curry (Chickpea)") == MealTitle(MealTitle.joined("Curry", "Chickpea")))
    #expect(MealTitle("(odd)").variant == nil)
}

@Test func onlyAWebAddressOpens() {
    #expect(MealLink.url("example.com/soup")?.absoluteString == "https://example.com/soup")
    #expect(MealLink.url(" https://example.com ")?.host() == "example.com")
    for text in ["", "soup", "javascript:alert(1)", "file:///etc", "two words.com"] { #expect(MealLink.url(text) == nil, "\(text)") }
}

@Test func variationsAreOneALineAndOnce() {
    #expect(MealIdeaDraft(variantsText: "Chickpea\n\n lentil \nLENTIL").variants == ["Chickpea", "lentil"])
}

// MARK: - Paste a List

private func read(_ text: String, kinds: [String: MealPaste.Kind] = [:]) -> [String] {
    MealPaste(text).ideas(kinds: kinds).map { idea in
        [idea.category, idea.group, idea.title].joined(separator: "/")
            + (idea.variants.isEmpty ? "" : " {\(idea.variants.joined(separator: ","))}")
            + (idea.link.isEmpty ? "" : " <\(idea.link)>")
    }
}

@Test func aNotesListWithATitleCategoriesVariationsAndGroups() {
    let text = """
    Dinner ideas

    Basics

    * Soup + Bread
       * Tomato
       * Leek
    * Rice bowl


    French

    * Everyday
       * Omelette
       * Quiche\u{20}
    * Special
       * Cassoulet
    """
    let paste = MealPaste(text)
    #expect(paste.ignored == ["Dinner ideas"])
    #expect(read(text) == [
        "Basics//Soup + Bread {Tomato,Leek}", "Basics//Rice bowl",
        "French/Everyday/Omelette", "French/Everyday/Quiche", "French/Special/Cassoulet",
    ])
    #expect(read(text, kinds: ["0.0": .group, "1.1": .variants]) == [
        "Basics/Soup + Bread/Tomato", "Basics/Soup + Bread/Leek", "Basics//Rice bowl",
        "French/Everyday/Omelette", "French/Everyday/Quiche", "French//Special {Cassoulet}",
    ])
}

@Test(arguments: ["* ", "- ", "• ", "•\t", "- [ ] ", "- [x] ", "* [X] ", "\u{2043} ", "◦\u{00A0}"])
func everyKindOfBullet(bullet: String) {
    #expect(read("Quick\n\(bullet)Toast\n\t\(bullet)Beans\n\(bullet)Eggs") == ["Quick//Toast {Beans}", "Quick//Eggs"])
}

@Test func anyIndentNestsSpacesOrTabs() {
    #expect(read("A\n - One\n  - x\n\t- y\n - Two") == ["A//One {x,y}", "A//Two"])
    #expect(read("A\n\t•\tOne\n\t\t•\tx\n\t•\tTwo") == ["A//One {x}", "A//Two"])
    // The first bullet's further in than the next: that doesn't make it a parent.
    #expect(read("A\n    - One\n- Two\n- Three") == ["A//One", "A//Two", "A//Three"])
    #expect(read("A\r\n- One\r\n  - x\r\n- Two") == ["A//One {x}", "A//Two"])
}

@Test func whatIsDeeperStillIsKept() {
    #expect(read("A\n- G\n  - One\n    - x\n      - x1\n  - Two\n- H\n  - Three") == ["A/G/One {x,x1}", "A/G/Two", "A/H/Three"])
    let text = "A\n- G\n  - One\n    - x\n- H\n  - Two"
    #expect(read(text, kinds: ["0.0.0": .group]) == ["A/G · One/x", "A/H/Two"])
}

@Test func linksComeOutOfTheTitle() {
    #expect(read("""
    A
    * [Bean Pasta](https://example.com/bean-pasta/)
    * Flat bread: https://example.com/t/Ab1/
    * Stew https://example.com/stew.
    * [Pie](https://example.com/Pie_(dish)) on Sundays
    * https://www.example.com/x
    * [x](https://example.com/y)
    * Ratio 3:1 rice
    """) == [
        "A//Bean Pasta <https://example.com/bean-pasta/>",
        "A//Flat bread <https://example.com/t/Ab1/>",
        "A//Stew <https://example.com/stew>",
        "A//Pie on Sundays <https://example.com/Pie_(dish)>",
        "A//example.com <https://www.example.com/x>",
        "A//x <https://example.com/y>",
        "A//Ratio 3:1 rice",
    ])
    let draft = MealPaste("A\n- Soup\n  - [Leek](https://example.com/leek)\n- Toast").ideas()[0]
    #expect(draft.variants == ["Leek"])
    #expect(draft.notes == "Leek: https://example.com/leek")
}

@Test func headingsLoseTheirMarks() {
    #expect(read("## Soups:\n- Leek\n**Breads**\n- Rye\n- *new* loaf") == ["Soups//Leek", "Breads//Rye", "Breads//*new* loaf"])
    // The same heading twice is one category.
    #expect(MealPaste("Soups\n- Leek\nBreads\n- Rye\nsoups\n- Pea").categories.map(\.title) == ["Soups", "Breads"])
}

@Test func listsWithNoHeadings() {
    #expect(read("- Leek\n- Rye") == ["//Leek", "//Rye"])
    #expect(read("Leek soup\nRye bread") == ["//Leek soup", "//Rye bread"], "Nothing's bulleted, so nothing's a heading")
    #expect(read("- Soups\n  - Leek\n- Breads\n  - Rye") == ["Soups//Leek", "Breads//Rye"], "Bullets as the headings")
    #expect(MealPaste(" \n\n- \n").isEmpty)
    #expect(MealPaste("Soups\n- Leek\nBreads").ignored == ["Breads"])
}

@Test func ideasAlreadyThereAreSkipped() {
    let paste = MealPaste("A\n- Flat Bread\n- Pea  soup\n- Rye\n- G\n  - rye\nB\n- RYE")
    let reviewed = paste.review(existing: ["flatbread", "Pea Soup"])
    #expect(reviewed.filter(\.isNew).map(\.idea.title) == ["Rye", "G"])
    #expect(reviewed.count == 5)
}

@Test func thePreviewLinesUpWithWhatIsSaved() {
    let paste = MealPaste("A\n- G\n  - One\n    - x\n  - Two\n- H\n  - Three\nB\n- Four\n  - y\n- Five")
    for kinds in [[:], ["0.0.0": .group], ["0.1": .variants, "1.0": .group]] as [[String: MealPaste.Kind]] {
        let rows = paste.preview(kinds: kinds, existing: []).flatMap(\.rows)
        let meals = rows.compactMap { row -> MealIdeaDraft? in
            guard case .meal(let node, let reviewed, _) = row else { return nil }
            #expect(node.title == reviewed.idea.title)
            return reviewed.idea
        }
        #expect(meals == paste.ideas(kinds: kinds))
        #expect(Set(rows.map(\.id)).count == rows.count)
    }
}

// The parser against somebody's real list. It's their own, so it's never in
// this repository: point MEAL_IDEAS_FILE at one. Without it this is a named skip.
//
//   TEST_RUNNER_MEAL_IDEAS_FILE=/path/to/list.txt xcodebuild test -scheme MealTracker …
//
// The "TEST_RUNNER_" prefix is how xcodebuild hands a variable to a simulator.

private let realList = ProcessInfo.processInfo.environment["MEAL_IDEAS_FILE"].flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }

@Test(.enabled(if: realList != nil, "Set MEAL_IDEAS_FILE to read a real list of meals"))
func aRealListReadsWithoutLosingAnything() throws {
    let text = try #require(realList)
    let paste = MealPaste(text)
    let ideas = paste.ideas()
    let kept = MealText.squeezed((paste.ignored + ideas.flatMap { [$0.title, $0.category, $0.group, $0.link, $0.notes] + $0.variants }).joined(separator: " "))
    for word in text.components(separatedBy: .whitespacesAndNewlines) {
        // Letters only: bullets and link brackets are read, not kept.
        for piece in word.components(separatedBy: CharacterSet(charactersIn: "*-•[]()")) where piece.contains(where: \.isLetter) {
            #expect(kept.contains(MealText.squeezed(piece.trimmingCharacters(in: CharacterSet(charactersIn: ":")))), "\(piece)")
        }
    }
    #expect(ideas.allSatisfy { !$0.category.isEmpty && !$0.title.contains("http") && !$0.title.contains("](") })
    #expect(ideas.filter { !$0.link.isEmpty }.allSatisfy { MealLink.url($0.link) != nil })
    for category in paste.categories {
        print("LIST \(category.title)")
        for node in category.nodes {
            print("LIST   \(node.title)\(node.children.isEmpty ? "" : " [\(node.kind)] " + node.children.map(\.title).joined(separator: ", "))\(node.link.isEmpty ? "" : " -> link")")
        }
    }
    print("LIST \(ideas.count) ideas, left out: \(paste.ignored), repeated: \(paste.review(existing: []).filter { !$0.isNew }.map(\.idea.title))")
}
