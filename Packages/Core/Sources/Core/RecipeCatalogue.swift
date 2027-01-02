import Foundation
import SwiftUI

/// A saved recipe as another tracker sees it: what to call it, and what it
/// needs done ahead.
public struct RecipeCatalogueItem: Identifiable, Hashable, Sendable {
    /// This device's name for it. Never stored with anything that syncs.
    public let id: String
    public let name: String
    /// The same on everybody's device; empty for one that hasn't been given
    /// one yet (`RecipeCatalogueProviding.linkKey`).
    public let linkKey: String
    public let prep: [PrepStep]

    public init(id: String, name: String, linkKey: String, prep: [PrepStep]) {
        self.id = id
        self.name = name
        self.linkKey = linkKey
        self.prep = prep
    }
}

/// The saved recipes, for a tracker that isn't Recipes. Meals links an idea to
/// one through this: no feature package imports another, so the app fills
/// `\.recipeCatalogue` with Recipes' own.
@MainActor
public protocol RecipeCatalogueProviding {
    /// By name. Reads the store each time, so ask once for a screen.
    func recipes() -> [RecipeCatalogueItem]

    /// The key that means this recipe on every device it's shared with. An
    /// object's own URI is different on each. One written before recipes had
    /// keys is given one here and saved, so call it only when something is
    /// being linked. Empty when it can't be: someone else's, to look at only.
    func linkKey(for id: RecipeCatalogueItem.ID) -> String
}

public extension [RecipeCatalogueItem] {
    /// The recipe a link means, if it's on this device: by its key, or by its
    /// name when none has that. Two people who each linked an old recipe
    /// before either had synced each gave it a key, and only one was kept.
    func linked(key: String, name: String) -> RecipeCatalogueItem? {
        (key.isEmpty ? nil : first { $0.linkKey == key }) ?? named(name)
    }

    func named(_ name: String) -> RecipeCatalogueItem? {
        let name = PrepStep.folded(name)
        return name.isEmpty ? nil : first { PrepStep.folded($0.name) == name }
    }
}

public extension EnvironmentValues {
    /// Nil until the app sets it: a screen then offers no recipes.
    @Entry var recipeCatalogue: (any RecipeCatalogueProviding)?
}
