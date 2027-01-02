import Core
import SwiftUI

/// The one navy card on the phone's Orders: the order that's nearest, and on
/// an order's own page, that order.
struct OrderLeadCard: View {
    let facts: OrderFacts
    /// On the order's own page, whose title already says its name.
    var isOwnPage = false

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(isOwnPage ? facts.status : facts.name)
                        .lookFont(22, .semibold, tracking: -0.5, relativeTo: .title2)
                        .foregroundStyle(.white)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    Text(isOwnPage ? facts.carrier : facts.status)
                        .lookFont(15, relativeTo: .subheadline)
                        .foregroundStyle(Look.Tone.navy.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !figure.isEmpty {
                    Text(figure)
                        .lookFont(28, .semibold, tracking: -0.8, relativeTo: .title)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            ProgressSegments(facts.progress)
        }
        .padding(20)
        .navyCard()
        .accessibilityElement(children: .combine)
    }

    private var figure: String { facts.parcel.status == .delivered ? facts.arrivedText : facts.dueText }
}

/// An order in the phone's list.
struct OrderRow: View {
    let facts: OrderFacts
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isHere = facts.parcel.status == .delivered
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(facts.name)
                    .lookFont(17, .medium, tracking: -0.2)
                    .foregroundStyle(Look.ink)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                Text(isHere ? facts.carrier : "\(facts.status) · \(facts.carrier)")
                    .lookFont(14, relativeTo: .subheadline)
                    .foregroundStyle(facts.parcel.status == .exception ? Look.red : Look.secondary)
                if !facts.parcel.lastErrorMessage.isEmpty {
                    OrderProblem(message: facts.parcel.lastErrorMessage)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let day = isHere ? facts.arrivedText : facts.dueText
            if !day.isEmpty {
                Text(day)
                    .lookFont(15, .medium, relativeTo: .subheadline)
                    .foregroundStyle(isHere ? Look.secondary : Look.ink)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// The last check failed, so the status is an older one.
struct OrderProblem: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .lookFont(13, relativeTo: .footnote)
            .foregroundStyle(Look.red)
            .lineLimit(3)
    }
}
