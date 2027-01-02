import Core
import SwiftUI

public extension ParcelTrackerModule {
    /// Orders on the home screen: the one that's nearly here.
    ///
    /// - Parameters:
    ///   - parcels: the ones not archived.
    ///   - hasArchived: whether there are any others, or someone who files
    ///     every order away would be told they had never had one.
    @MainActor
    static func homeTile(parcels: [Parcel], hasArchived: Bool = false, asOf now: Date, calendar: Calendar = .current) -> HomeTile {
        func facts(_ parcel: Parcel) -> OrderFacts { OrderFacts(parcel: parcel, now: now, calendar: calendar) }

        guard !parcels.isEmpty || hasArchived else {
            return .prompt(.unused, name: "Orders", title: "No orders yet", message: "Add a tracking number", button: "Add an order", shortButton: "Add order", fact: "No orders yet")
        }
        let coming = OrderFacts.coming(parcels, asOf: now, calendar: calendar)
        guard let next = coming.first else {
            // The newest event is the delivery itself.
            let arrived = parcels
                .compactMap { parcel in parcel.orderedEvents.first.map { (parcel, $0.occurredAt) } }
                .max { $0.1 < $1.1 }
            var tile = HomeTile.prompt(.quiet, name: "Orders", title: "Nothing on its way", button: "Add order", fact: "Nothing on its way")
            if let (parcel, date) = arrived {
                let text = "\(facts(parcel).name) arrived \(TileDay.inSentence(date, asOf: now, calendar: calendar))"
                tile.top.subtitle = text
                tile.wide.subtitle = text
                tile.small.detail = .rows([.init("Arrived \(TileDay.inSentence(date, asOf: now, calendar: calendar))", facts(parcel).name)])
            }
            return tile
        }
        let lead = facts(next)
        let figure = lead.dueText.isEmpty ? nil : HomeTile.Figure(lead.dueText)
        let status = lead.status
        let then = coming.dropFirst().first.map(facts).map { HomeTile.Row($0.name, $0.dueText.isEmpty ? $0.parcel.status.displayName : $0.dueText) }
        return HomeTile(
            top: .init(title: lead.name, subtitle: status, figure: figure, detail: .progress(lead.progress, row: then)),
            small: .init(eyebrow: "Orders", title: lead.name, subtitle: status, figure: figure, detail: .progress(lead.progress)),
            wide: .init(title: lead.name, subtitle: status, figure: figure, detail: .progress(lead.progress)),
            fact: "\(coming.count) on the way"
        )
    }

    /// A new order on its own, over whatever's on screen.
    @MainActor
    static func addView() -> some View {
        AddParcelView()
    }
}

extension ParcelStatus {
    /// How many of its four steps it has taken: made, moving, out for
    /// delivery, here.
    var stage: Int {
        switch self {
        case .pending, .unknown: 1
        case .inTransit, .exception: 2
        case .outForDelivery: 3
        case .delivered: 4
        }
    }
}
