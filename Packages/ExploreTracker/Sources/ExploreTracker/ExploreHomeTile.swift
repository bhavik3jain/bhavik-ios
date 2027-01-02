import Core
import CoreData
import SwiftUI

public extension ExploreTrackerModule {
    /// Explore on the home screen: the pinned guide, or the one with the most
    /// still to try.
    @MainActor
    static func homeTile(guides: [SharedGuide]) -> HomeTile {
        let pinDates = guides.first?.managedObjectContext.map(GuidePins.pinDates(in:)) ?? [:]
        return ExploreTile.make(GuideSummary.all(guides, pinDates: pinDates))
    }

    /// A new guide on its own, over whatever's on screen.
    @MainActor
    static func addView(context: NSManagedObjectContext, container: NSPersistentCloudKitContainer) -> some View {
        GuideFormView(guide: nil)
            .environment(\.managedObjectContext, context)
            .environment(\.explorePersistentContainer, container)
    }
}

enum ExploreTile {
    static func make(_ guides: [GuideSummary]) -> HomeTile {
        guard !guides.isEmpty else {
            return .prompt(.unused, name: "Explore", title: "No guides yet", message: "Places to try, somewhere you know or don’t", button: "Start a guide", shortButton: "Start", fact: "No guides yet")
        }
        guard let guide = lead(guides) else {
            let tried = guides.reduce(0) { $0 + $1.triedCount }
            let message = tried > 0 ? "\(counted(tried, "place")) tried" : counted(guides.count, "guide")
            return .prompt(.quiet, name: "Explore", title: "Nothing left to try", message: message, smallMessage: message, button: "Add a place", shortButton: "Add", action: .open, fact: message)
        }
        return tile(guide, left: guides.reduce(0) { $0 + left($1) })
    }

    private static func left(_ guide: GuideSummary) -> Int { max(guide.placeCount - guide.triedCount, 0) }

    /// The pinned guide with something left to try, or else the one with the
    /// most.
    static func lead(_ guides: [GuideSummary]) -> GuideSummary? {
        if let pinned = guides.first(where: { $0.isPinned && left($0) > 0 }) { return pinned }
        return guides.max { left($0) < left($1) }.flatMap { left($0) > 0 ? $0 : nil }
    }

    /// One guide's tile, which the list of guides leads with too. `all` is
    /// what's left to try across every guide, when it speaks for them all.
    static func tile(_ guide: GuideSummary, left all: Int? = nil) -> HomeTile {
        let progress = LookProgress(done: guide.triedCount, total: guide.placeCount)
        let area = guide.areaLabel.trimmingCharacters(in: .whitespaces)
        return HomeTile(
            top: .init(
                eyebrow: "Explore",
                title: guide.name,
                subtitle: area,
                figure: .init("\(guide.placeCount)", guide.placeCount == 1 ? "place" : "places"),
                detail: .dots(progress, done: "\(guide.triedCount) tried", left: "\(left(guide)) to go")
            ),
            small: .init(
                eyebrow: "Explore",
                title: guide.name,
                subtitle: "\(guide.triedCount) of \(counted(guide.placeCount, "place")) tried",
                detail: .dots(progress)
            ),
            wide: .init(
                title: guide.name,
                subtitle: area.isEmpty ? "Explore" : area,
                figure: .init("\(left(guide))", "to go"),
                detail: .progress(progress)
            ),
            fact: "\(counted(all ?? left(guide), "place")) to try"
        )
    }
}
