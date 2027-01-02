import Core
import SwiftUI

/// Where a tapped prep reminder is taking someone, and whether they can be
/// taken there yet.
///
/// A meal opens as a sheet, and one opened over another never shows; worse,
/// closing what someone was typing to make room would lose it. So a tap waits
/// until whatever is open in Meals has been finished with.
@MainActor
@Observable
final class MealRouter {
    /// The meal to open, until the Week screen has.
    var pending: MealDestination?
    private var busy: Set<String> = []
    var isBusy: Bool { !busy.isEmpty }

    func set(_ screen: String, isBusy: Bool) {
        if isBusy { busy.insert(screen) } else { busy.remove(screen) }
    }
}

extension View {
    /// Says that `screen` has something open over it.
    func keepsMealsBusy(_ screen: String, while isBusy: Bool) -> some View {
        modifier(MealBusy(screen: screen, isBusy: isBusy))
    }
}

private struct MealBusy: ViewModifier {
    let screen: String
    let isBusy: Bool
    @Environment(MealRouter.self) private var router: MealRouter?

    func body(content: Content) -> some View {
        content
            .onChange(of: isBusy, initial: true) { router?.set(screen, isBusy: isBusy) }
            .onDisappear { router?.set(screen, isBusy: false) }
    }
}
