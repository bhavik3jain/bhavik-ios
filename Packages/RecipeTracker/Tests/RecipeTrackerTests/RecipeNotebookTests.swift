import Foundation
import Testing
@testable import RecipeTracker

// The parser against somebody's real notes. They're their own recipes, so
// they're never in this repository: point RECIPE_NOTES_FILE at a file of
// them, where each recipe starts at a line "=== Name". Without one this is a
// named skip.
//
//   TEST_RUNNER_RECIPE_NOTES_FILE=/path/to/notes.md xcodebuild test -scheme RecipeTracker …
//
// The "TEST_RUNNER_" prefix is how xcodebuild hands a variable to a simulator.

private struct Notebook {
    struct Entry: CustomTestStringConvertible {
        let name: String
        let note: String
        var testDescription: String { name }
    }

    static let path = ProcessInfo.processInfo.environment["RECIPE_NOTES_FILE"]
    static let entries: [Entry] = {
        guard let path, let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        return entries(in: text)
    }()

    /// Words in brackets after a name are about the note, not in it, and so is
    /// a line that's nothing but bracketed words.
    static func entries(in text: String) -> [Entry] {
        text.components(separatedBy: "\n=== ").dropFirst().map { chunk in
            let lines = chunk.components(separatedBy: "\n")
            let name = lines[0].components(separatedBy: "   (")[0].trimmingCharacters(in: .whitespaces)
            let body = lines.dropFirst().filter { !($0.hasPrefix("(") && $0.hasSuffix(")")) }
            return Entry(name: name, note: body.joined(separator: "\n").trimmingCharacters(in: .newlines))
        }
    }
}

@Test(
    .enabled(if: !Notebook.entries.isEmpty, "Set RECIPE_NOTES_FILE to read a notebook of real recipes"),
    arguments: Notebook.entries
)
private func aRealNoteReadsWithoutLosingAnything(entry: Notebook.Entry) {
    let note = RecipeNote.parse(entry.note)
    #expect(characters(note.typedLines.joined()) == characters(entry.note))
    print(describe(entry.name, note))
    print(gathered(entry.name, note))

    for (index, way) in (RecipePaste.ways(in: entry.note) ?? []).enumerated() {
        let parsed = RecipeNote.parse(way)
        #expect(characters(parsed.typedLines.joined()) == characters(way))
        print(describe("\(entry.name), way \(index + 1)", parsed))
        print(gathered("\(entry.name), way \(index + 1)", parsed))
    }
}

/// What the Gather page would say to take out, and that every word of it is in
/// the line it came from.
private func gathered(_ name: String, _ note: RecipeNote) -> String {
    let list = GatherList(note)
    for item in list.items { #expect(item.line?.contains(item.text) == true) }
    #expect(Set(list.items.map(\.id)).count == list.items.count)
    return (["", "GATHER \(name): \(list.isEmpty ? "nothing, straight to the first line" : "\(list.items.count)")"] + list.groups.map { group in
        "GATHER   [\(group.title ?? "no heading")] \(group.items.map(\.text).joined(separator: " | "))"
    }).joined(separator: "\n")
}

func characters(_ text: String) -> String { text.filter { !$0.isWhitespace && !$0.isNewline } }

/// The note as the parser sees it, to be read by eye.
func describe(_ name: String, _ note: RecipeNote) -> String {
    let outline = RecipeOutline(notes: [note])
    var out = ["", "##### \(name)", "icon \(outline.icon), detail \"\(outline.detail)\"\(outline.startsNightBefore ? ", NIGHT BEFORE" : "")\(outline.hasLink ? ", has link" : "")\(outline.isUnwritten ? ", unwritten" : "")"]
    let plan = RecipeStationPlan(note)
    out.append("style \(plan.style), wide rows \(plan.wideRows.map { $0.map(\.id) })\(plan.endsWithJoin ? ", ends with join" : "")")
    for station in plan.stations {
        let group = station.group
        var head = "[\(group.id)] \(group.title ?? "(no heading)")  place=\(group.place.map(\.rawValue) ?? "-")\(group.inheritsPlace ? " (carried on)" : "")"
        if let into = group.goesInto { head += "  goes into [\(into)]" }
        if let at = group.joinsAt { head += " joining at [\(at)]" }
        head += "  lane=\(station.lane)"
        out.append(head)
        for block in group.blocks {
            if let subheading = block.subheading { out.append("    <\(subheading.title)>") }
            for line in block.lines {
                let text = line.segments.map { segment -> String in
                    switch segment.mark?.kind {
                    case .amount: "**\(segment.text)**"
                    case .time(let time): "{timer \(time.minSeconds)-\(time.maxSeconds)s: \(segment.text)}"
                    case .nightBefore: "{moon: \(segment.text)}"
                    case nil: segment.text
                    }
                }.joined()
                let transfer = line.transfer.map { "   => \($0.from.rawValue) into \($0.to.rawValue)" } ?? ""
                let link = line.link.map { "   => link \($0.host) title=\($0.title ?? "-")" } ?? ""
                out.append("    " + String(repeating: "    ", count: line.level) + (line.marker.map { "\($0) " } ?? "") + text + transfer + link)
            }
        }
    }
    return out.joined(separator: "\n")
}
