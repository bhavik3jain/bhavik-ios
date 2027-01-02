import Core
import SwiftUI

extension ShapeStyle where Self == LayoutColor {
    /// Ordinary words, where the other side of a `?:` is one of these.
    static var modulePlain: LayoutColor { LayoutColor(phone: Look.ink, mac: .primary) }
    static var moduleQuiet: LayoutColor { LayoutColor(phone: Look.secondary, mac: .secondary) }
    /// Behind something that can be picked, and isn't.
    static var moduleSoft: LayoutColor { LayoutColor(phone: Look.soft, mac: .secondary.opacity(0.12)) }
    /// On `moduleAccent`. White on the phone's dark-mode blue was 2.4 to 1.
    static var moduleOnAccent: LayoutColor {
        LayoutColor(phone: Color(light: .white, dark: Color(hex: 0x0E1116)), mac: .white)
    }
}

/// A screen's one big amount.
private struct FinanceFigure: ViewModifier {
    let macSize: CGFloat
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        Group {
            if layout == .sidebar {
                content.font(.system(size: macSize, weight: .bold, design: .rounded))
            } else {
                content.lookFont(40, .semibold, tracking: -1, relativeTo: .largeTitle)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

extension View {
    func financeFigure(macSize: CGFloat = 34) -> some View { modifier(FinanceFigure(macSize: macSize)) }
}

/// An `HStack` whose ends go one above the other at the phone's accessibility
/// sizes, where "$2,540.00" beside a name broke after its first zero.
struct AcrossRow<Content: View>: View {
    var alignment: VerticalAlignment = .center
    var spacing: CGFloat?
    @ViewBuilder let content: Content
    @Environment(\.moduleLayout) private var layout
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if layout == .tabs, typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: alignment, spacing: spacing) { content }
        }
    }
}
