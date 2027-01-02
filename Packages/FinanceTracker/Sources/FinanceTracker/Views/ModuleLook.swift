import Core
import SwiftUI

// This tracker's accent, which only the Mac shows. Everything else its views
// share with the other trackers is Core's `ModuleLook.swift`.

extension ModuleLayout {
    /// What can be tapped: blue on the phone, the tracker's own accent on the Mac.
    var accent: Color { self == .sidebar ? FinanceTrackerModule.accent.color : Look.blue }
}

extension ShapeStyle where Self == LayoutColor {
    static var moduleAccent: LayoutColor { .accent(mac: FinanceTrackerModule.accent.color) }
    /// A symbol that's only there to be recognised.
    static var moduleMark: LayoutColor { .mark(mac: FinanceTrackerModule.accent.color) }
}

private struct ModuleTint: ViewModifier {
    @Environment(\.moduleLayout) private var layout
    func body(content: Content) -> some View { content.tint(layout.accent) }
}

extension View {
    /// Blue controls on the phone, the tracker's accent on the Mac.
    func moduleTint() -> some View { modifier(ModuleTint()) }
    /// `primaryAction` in the same colours.
    func modulePrimaryAction() -> some View { primaryAction(mac: FinanceTrackerModule.accent.color) }
}
