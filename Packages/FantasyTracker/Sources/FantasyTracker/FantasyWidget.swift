import Core
import Foundation

public extension FantasyTrackerModule {
    /// The Home Screen widget's lines: who has won the most weeks.
    @MainActor
    static func widgetLines(seasons: [SharedFantasySeason], asOf now: Date) -> [WidgetLine] {
        FantasyGlance(SeasonLedger.all(seasons), asOf: now).leaders.prefix(3).map {
            WidgetLine($0.name, value: counted($0.wins, "win"))
        }
    }
}
