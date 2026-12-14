import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import RecipeTracker

// What the screens are drawn from: a line's pieces, the joining lines' path,
// the folding cards and the board's icons.

private func tokens(_ text: String) -> [RecipeLineToken] { RecipeLineToken.tokens(of: RecipeNote.parse(text).lines[0]) }

// MARK: - A line's pieces

@Test func aLineWithATimeIsCutIntoWordsAndAChip() {
    let pieces = tokens("* Simmer for 3-4 mins, then stir")
    #expect(pieces.map(\.text) == ["Simmer", "for", "3-4 mins", ",", "then", "stir"])
    #expect(pieces[2].kind == .time(RecipeTime(minSeconds: 180, maxSeconds: 240), mark: 0))
    #expect(pieces.map(\.hasSpaceBefore) == [false, true, true, false, true, true], "The comma stays with its chip")
    #expect(pieces.map(\.id) == Array(0..<6))
}

@Test func bracketsStayWithWhatTheyHold() {
    let pieces = tokens("* soak beans (overnight) 2/3 cup")
    #expect(pieces.map(\.text) == ["soak", "beans", "(", "overnight", ")", "2/3", "cup"])
    #expect(pieces.map(\.hasSpaceBefore) == [false, true, true, false, false, true, true])
    #expect(pieces[5].kind == .word(isAmount: true))
}

@Test func twoTimesAreCounted() {
    let line = RecipeNote.parse("fry 30 secs then rest 2 mins").lines[0]
    #expect(line.times.map(\.text) == ["30 secs", "2 mins"])
    let marks = RecipeLineToken.tokens(of: line).compactMap { if case .time(_, let mark) = $0.kind { mark } else { nil } }
    #expect(marks == [0, 1])
}

@Test func onlyALineWithAChipIsCutUp() {
    #expect(!RecipeLineToken.needsTokens(RecipeNote.parse("* 2 cups rice").lines[0]), "Bold is still one run of text")
    #expect(RecipeLineToken.needsTokens(RecipeNote.parse("* 5 mins").lines[0]))
    let note = RecipeNote.parse("Bowl:\n* salt\n\nPan:\n* scrape bowl into pan")
    #expect(RecipeLineToken.tokens(of: note.lines[1]).last?.kind == .transfer(RecipeTransfer(from: .bowl, to: .pan)))
}

#if DEBUG
/// Word for word: the pieces on screen are the line, spaces aside.
@Test(arguments: RecipeSamples.all.flatMap(\.ways))
func noWordIsLostCuttingUpALine(note: String) {
    for line in RecipeNote.parse(note).lines {
        #expect(characters(RecipeLineToken.tokens(of: line).map(\.text).joined()) == characters(line.text))
    }
}

// MARK: - Parts that fold

@Test func theFirstPartStandsAloneAndTheRestShareACard() {
    func cards(_ sample: RecipeSamples.Sample) -> [[Int]] {
        RecipeStationPlan(RecipeNote.parse(sample.ways[0])).partCards.map { $0.map(\.id) }
    }
    #expect(cards(RecipeSamples.fishTacos) == [[0], [1, 2, 3]])
    #expect(cards(RecipeSamples.peanutNoodles) == [[0], [1], [2]], "The address, then the parts")
    let stray = RecipeNote.parse("A:\nIngredients:\n* x\n\nB:\nIngredients:\n* y\nserve it warm, on the big plate\n\nC:\nMethod:\n* z")
    #expect(RecipeStationPlan(stray).partCards.map { $0.map(\.group.title) } == [["A"], ["B"], [nil], ["C"]])
}
#endif

@Test func aFoldedPartSaysWhatIsInIt() {
    let note = RecipeNote.parse("For plates\nIngredients:\nMethod:\n\nFor fish\nIngredients:\nLime\nSalt")
    #expect(note.groups.map(\.preview) == ["Ingredients, Method", "Lime, Salt"])
}

// MARK: - The joining lines

private let bowlIntoPan = RecipeStationPlan(RecipeNote.parse("Pan:\n* oil\n\nBowl:\n* salt\n\nFinal:\n* scrape bowl into pan"))

private func icon(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 36, height: 36) }

@Test func onThePhoneTheBowlsLineCurvesIntoThePans() throws {
    let lines = RecipeStationLines(plan: bowlIntoPan, icons: [0: icon(0, 0), 1: icon(46, 300), 2: icon(0, 600)], foot: 800)
    #expect(lines.main == [[.move(CGPoint(x: 18, y: 18)), .line(CGPoint(x: 18, y: 618))]], "Straight through, from the pan to the pan")
    let branch = try #require(lines.branches.first)
    #expect(lines.branches.count == 1)
    #expect(branch.first == .move(CGPoint(x: 64, y: 318)))
    #expect(branch[1] == .line(CGPoint(x: 64, y: 560)))
    guard case .curve(let end, _, _) = branch[2] else { Issue.record("Not a curve"); return }
    #expect(end == CGPoint(x: 18, y: 600), "At the top of the icon it joins")
}

@Test func onAWideWindowItCrossesUnderTheCards() throws {
    let lines = RecipeStationLines(plan: bowlIntoPan, icons: [0: icon(0, 0), 1: icon(460, 0), 2: icon(0, 400)], foot: 600)
    let branch = try #require(lines.branches.first)
    #expect(branch.first == .move(CGPoint(x: 478, y: 18)))
    #expect(branch.last == .line(CGPoint(x: 18, y: 400)))
    #expect(branch.contains(.line(CGPoint(x: 38, y: 368))), "Level, between the two cards and the one below")
}

@Test func aBowlThatNeverSaysWhenMeetsThePanAtTheFoot() throws {
    var corrections = RecipeCorrections()
    corrections.setGoesInto(.heading("pan"), forHeading: "bowl")
    let plan = RecipeStationPlan(RecipeNote.parse("Pan:\n* oil\n\nBowl:\n* salt", corrections: corrections))
    let lines = RecipeStationLines(plan: plan, icons: [0: icon(0, 0), 1: icon(46, 200)], foot: 400)
    #expect(lines.main == [[.move(CGPoint(x: 18, y: 18)), .line(CGPoint(x: 18, y: 400))]])
    guard case .curve(let end, _, _)? = lines.branches.first?.last else { Issue.record("No branch"); return }
    #expect(end == CGPoint(x: 18, y: 400))
}

@Test func withNothingJoinedOrNothingLaidOutThereAreNoLines() {
    let plan = RecipeStationPlan(RecipeNote.parse("Stove:\n* oil\n\nInstant pot:\n* salt"))
    let lines = RecipeStationLines(plan: plan, icons: [0: icon(0, 0), 1: icon(0, 200)], foot: 400)
    #expect(lines.main.isEmpty && lines.branches.isEmpty)
    let early = RecipeStationLines(plan: bowlIntoPan, icons: [:], foot: 0)
    #expect(early.main.isEmpty && early.branches.isEmpty, "Before the icons have been placed")
}

// MARK: - The icons

/// Read from the board's own path data: every one of them fills its 24 by 24
/// square, and none runs outside it.
@Test(arguments: RecipeGlyph.allCases)
func everyIconIsDrawnInsideItsSquare(glyph: RecipeGlyph) {
    let bounds = glyph.path.boundingRect
    #expect(!glyph.path.isEmpty)
    #expect(bounds.width > 12 || bounds.height > 12)
    #expect(CGRect(x: 0, y: 0, width: 24, height: 24).contains(bounds), "\(glyph) is \(bounds)")
}

@Test func pathsReadAsSVGWritesThem() {
    // Packed numbers, a relative line, and a close back to the start.
    let square = VectorPath.path(from: "M1.5.5h2v2h-2z")
    #expect(square.boundingRect == CGRect(x: 1.5, y: 0.5, width: 2, height: 2))
    let more = VectorPath.path(from: "M0 0 4 0 4 4")
    #expect(more.boundingRect == CGRect(x: 0, y: 0, width: 4, height: 4), "Pairs after a move are lines")
    // Half a circle of radius 2, over the top.
    let arc = VectorPath.path(from: "M0 2a2 2 0 0 1 4 0").boundingRect
    #expect(abs(arc.minY) < 0.01 && abs(arc.width - 4) < 0.01)
    #expect(VectorPath.path(from: "").isEmpty)
}
