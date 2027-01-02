import Core
import SwiftUI

/// Recipes' colours, light and dark: the phone's shared look, and the Mac's two
/// reds. Every pair that carries text was measured at 4.5 to 1 or better
/// against what it's drawn on.
enum RecipeColors {
    private static func pair(_ phone: Color, mac: Color) -> LayoutColor { LayoutColor(phone: phone, mac: mac) }

    /// Filled, with `onAccent` on it: a picked chip, a tick, a button.
    static let accent = pair(Look.blue, mac: RecipeTrackerModule.accent.color)
    /// White on the phone's dark-mode blue was only 2.4 to 1.
    static let onAccent = pair(Color(light: .white, dark: Color(hex: 0x0E1116)), mac: .white)
    /// The filter that's picked, and the words on it.
    static let chosen = pair(Look.chosen, mac: RecipeTrackerModule.accent.color)
    static let onChosen = pair(.white, mac: .white)
    /// The same red as words and icons. The dark accent is only 3.8 to 1 on a
    /// dark card, so text there takes a lighter one.
    private static let red = Color(light: Color(hex: 0xA31A21), dark: Color(hex: 0xEE8286))
    /// What can be tapped.
    static let accentText = pair(Look.blue, mac: red)
    /// A pan, a pot or a bowl that's only there to be recognised.
    static let mark = pair(Look.ink, mac: red)
    /// The main station's circle and its line, and what's drawn on it.
    static let station = pair(Look.ink, mac: RecipeTrackerModule.accent.color)
    static let onStation = pair(Look.card, mac: .white)
    /// A bowl's ring and its line, beside the main one.
    static let branch = pair(Look.ring, mac: Color(light: Color(hex: 0xD69A9D), dark: Color(hex: 0xA0575B)))
    /// Behind a timer, an icon tile and a quiet button.
    static let tint = pair(Look.soft, mac: Color(light: Color(hex: 0xF7E6E7), dark: Color(hex: 0x42191C)))
    /// "Overnight", which isn't a timer.
    static let night = pair(Look.soft, mac: Color(light: Color(hex: 0xE6E6EC), dark: Color(hex: 0x3A3A3C)))
    static let nightText = pair(Look.ink, mac: Color(light: Color(hex: 0x2C2C2E), dark: Color(hex: 0xE5E5EA)))
    static let secondary = pair(Look.secondary, mac: Color(light: Color(hex: 0x636368), dark: Color(hex: 0xA9A9AE)))
    static let dashed = pair(Look.ring, mac: Color(light: Color(hex: 0x8E8E93), dark: Color(hex: 0x8E8E93)))
    /// Behind cooking mode's name, steps and timer.
    static let stage = pair(Look.navy, mac: RecipeTrackerModule.accent.color)

    /// Cooking mode's black button, which is white in the dark.
    static let strong = Color(light: Color(hex: 0x1C1C1E), dark: Color(hex: 0xF2F2F7))
    static let onStrong = Color(light: .white, dark: Color(hex: 0x1C1C1E))
    /// Its round grey one.
    static let quiet = Color(light: Color(hex: 0xE5E5EA), dark: Color(hex: 0x3A3A3C))
    /// The stage's own colour on a white pill, which is white in the dark too.
    static let onWhite = pair(Look.navy, mac: Color(hex: 0xA31A21))
    static let cookingPage = pair(Look.card, mac: Color(light: .white, dark: Color(hex: 0x111113)))
    static let cookingCard = pair(Look.soft, mac: Color(light: Color(hex: 0xF2F2F7), dark: Color(hex: 0x242426)))

    /// A Mac window is already a dark grey in dark mode, and the phone's card
    /// was the very same grey: the stations vanished into it.
    static let cardInWindow = Color(light: .white, dark: Color(hex: 0x2E2E31))
    /// Behind them in the window, whose own white in light appearance left
    /// white cards on white.
    static let window = Color(light: Color(hex: 0xF3F3F6), dark: Color(hex: 0x1E1E20))
}

private struct RecipeCard: ViewModifier {
    let radius: CGFloat
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        if layout == .sidebar {
            content.background(RecipeColors.cardInWindow, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            content.lookCard()
        }
    }
}

private struct RecipePage: ViewModifier {
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        content.background((layout == .sidebar ? RecipeColors.window : Look.page).ignoresSafeArea())
    }
}

extension View {
    /// The white rounded card everything in a recipe sits on.
    func recipeCard(radius: CGFloat = 22) -> some View { modifier(RecipeCard(radius: radius)) }
    func recipePage() -> some View { modifier(RecipePage()) }
}

/// The pale pill: Remind Me, Pause, "On stove".
struct RecipeQuietButtonStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .foregroundStyle(isOn ? AnyShapeStyle(RecipeColors.onAccent) : AnyShapeStyle(RecipeColors.accentText))
            .background(isOn ? RecipeColors.accent : RecipeColors.tint, in: Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}
