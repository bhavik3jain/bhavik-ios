import Core
import Foundation

public extension ExploreTrackerModule {
    /// The Home Screen widget's lines: the guides with the most in them.
    @MainActor
    static func widgetLines(guides: [SharedGuide]) -> [WidgetLine] {
        guides.map(GuideShare.init).sorted { $0.placeCount > $1.placeCount }.prefix(3).map {
            WidgetLine($0.name, value: counted($0.placeCount, "place"))
        }
    }
}
