import Core
import CoreData
import Foundation
import Testing
@testable import RecipeTracker

@MainActor
@Test func theTileShowsWhatWasCookedLast() {
    let now = Date.now
    let cookbook = makeCookbook()
    let toast = SharedRecipe(name: "Toast", cookbook: cookbook)
    let soup = SharedRecipe(name: "Soup", cookbook: cookbook)
    #expect(RecipeTrackerModule.homeTile(recipes: [toast, soup], asOf: now).state == .quiet, "Written, never cooked")

    soup.addWay(note: "* leeks")
    soup.recordCook(asOf: Calendar.current.date(byAdding: .day, value: -1, to: now)!)
    let tile = RecipeTrackerModule.homeTile(recipes: [toast, soup], asOf: now)
    #expect(tile.state == .active)
    #expect(tile.top.title == "Soup")
    #expect(tile.small.subtitle == "Cooked yesterday")
    #expect(tile.small.figure == .init("2", "recipes"))
    #expect(tile.fact == "2 recipes")
}

@MainActor
@Test func noRecipesOffersTheFirst() {
    let tile = RecipeTrackerModule.homeTile(recipes: [], asOf: .now)
    #expect(tile.state == .unused)
    #expect(tile.wide.detail == .button("Add", .add()))
}
