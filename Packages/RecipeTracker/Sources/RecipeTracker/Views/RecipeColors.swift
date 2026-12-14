import Core
import SwiftUI

/// Recipes' colours, light and dark. Every pair that carries text was
/// measured at 4.5 to 1 or better against what it's drawn on.
enum RecipeColors {
    /// Filled with white on it: buttons, the main station's circle, cooking
    /// mode's timer.
    static var accent: Color { RecipeTrackerModule.accent.color }
    /// The same red as words and icons. The dark accent is only 3.8 to 1 on a
    /// dark card, so text there takes a lighter one.
    static let accentText = Color(light: Color(hex: 0xA31A21), dark: Color(hex: 0xEE8286))
    /// A bowl's ring and its line, beside the main one.
    static let branch = Color(light: Color(hex: 0xD69A9D), dark: Color(hex: 0xA0575B))
    /// Behind a timer, an icon tile and a quiet button.
    static let tint = Color(light: Color(hex: 0xF7E6E7), dark: Color(hex: 0x42191C))
    /// "Overnight", which isn't a timer.
    static let night = Color(light: Color(hex: 0xE6E6EC), dark: Color(hex: 0x3A3A3C))
    static let nightText = Color(light: Color(hex: 0x2C2C2E), dark: Color(hex: 0xE5E5EA))
    static let secondary = Color(light: Color(hex: 0x636368), dark: Color(hex: 0xA9A9AE))
    static let dashed = Color(light: Color(hex: 0x8E8E93), dark: Color(hex: 0x8E8E93))

    /// Cooking mode's black button, which is white in the dark.
    static let strong = Color(light: Color(hex: 0x1C1C1E), dark: Color(hex: 0xF2F2F7))
    static let onStrong = Color(light: .white, dark: Color(hex: 0x1C1C1E))
    /// Its round grey one.
    static let quiet = Color(light: Color(hex: 0xE5E5EA), dark: Color(hex: 0x3A3A3C))
    /// The red on a white pill, which is white in the dark too.
    static let onWhite = Color(hex: 0xA31A21)
    static let cookingPage = Color(light: .white, dark: Color(hex: 0x111113))
    static let cookingCard = Color(light: Color(hex: 0xF2F2F7), dark: Color(hex: 0x242426))

    static let page = Color(light: Color(hex: 0xF2F2F7), dark: .black)
    static let card = Color(light: .white, dark: Color(hex: 0x1C1C1E))
    /// A Mac window is already a dark grey in dark mode, and the phone's card
    /// is the very same grey: the stations vanished into it.
    static let cardInWindow = Color(light: .white, dark: Color(hex: 0x2E2E31))
    /// Behind them in the window, whose own white in light appearance left
    /// white cards on white.
    static let window = Color(light: Color(hex: 0xF3F3F6), dark: Color(hex: 0x1E1E20))
}

private struct RecipeCard: ViewModifier {
    let radius: CGFloat
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        content.background(
            layout == .sidebar ? RecipeColors.cardInWindow : RecipeColors.card,
            in: RoundedRectangle(cornerRadius: radius, style: .continuous)
        )
    }
}

private struct RecipePage: ViewModifier {
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        content.background((layout == .sidebar ? RecipeColors.window : RecipeColors.page).ignoresSafeArea())
    }
}

extension View {
    /// The white rounded card everything in a recipe sits on.
    func recipeCard(radius: CGFloat = 22) -> some View { modifier(RecipeCard(radius: radius)) }
    func recipePage() -> some View { modifier(RecipePage()) }
}

/// The pale red pill: Remind Me, Pause, "On stove".
struct RecipeQuietButtonStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(RecipeColors.accentText))
            .background(isOn ? RecipeColors.accent : RecipeColors.tint, in: Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}
