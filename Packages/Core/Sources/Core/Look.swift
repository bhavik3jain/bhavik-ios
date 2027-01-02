import SwiftUI

/// The phone's look: its colours and measures, in one place.
///
/// A soft grey page with white cards on it, at most one navy card a screen for
/// what matters most, and colour only where it says something: blue for
/// progress and what can be tapped, green for under budget, red for overdue or
/// over. A tracker's own accent stays on the Mac.
public enum Look {
    // MARK: Colours

    public static let page = Color(light: Color(hex: 0xF2F3F5), dark: .black)
    public static let card = Color(light: .white, dark: Color(hex: 0x17191D))
    /// Titles and figures.
    public static let ink = Color(light: Color(hex: 0x0E1116), dark: Color(hex: 0xF5F6F8))
    /// Everything said beside them.
    public static let secondary = Color(light: Color(hex: 0x646B76), dark: Color(hex: 0x9AA1AC))
    /// Lines between rows, and what's left of a progress bar.
    public static let hairline = Color(light: Color(hex: 0xE6E8EC), dark: Color(hex: 0x2A2D33))
    /// A quiet button, the chosen section, an icon's circle on a card.
    public static let soft = Color(light: Color(hex: 0xECEEF1), dark: Color(hex: 0x22252A))
    public static let blue = Color(light: Color(hex: 0x0B62E0), dark: Color(hex: 0x6AA9FF))
    /// Words on `blue`: white on the dark's lighter blue was 2.4 to 1.
    public static let onBlue = Color(light: .white, dark: Color(hex: 0x08182E))
    /// Behind white words: the same blue in the dark too.
    public static let blueButton = Color(hex: 0x0B62E0)
    public static let green = Color(light: Color(hex: 0x16804A), dark: Color(hex: 0x4CC581))
    public static let greenFill = Color(light: Color(hex: 0xE5F3EA), dark: Color(hex: 0x16291E))
    public static let red = Color(light: Color(hex: 0xC4281C), dark: Color(hex: 0xFF7B70))
    public static let redFill = Color(light: Color(hex: 0xFBE9E7), dark: Color(hex: 0x331B19))
    /// An empty checkbox.
    public static let ring = Color(light: Color(hex: 0x8A929E), dark: Color(hex: 0x69707C))
    /// The chosen day, and the words on a white button on navy.
    public static let navy = Color(hex: 0x14223D)
    /// Behind the chosen day or filter, under white words. The navy is nearly
    /// black, so on the dark page it's the lighter one of the dark card there.
    public static let chosen = Color(light: navy, dark: Color(hex: 0x22365E))
    static let navyTop = Color(light: Color(hex: 0x1B2B4B), dark: Color(hex: 0x22365E))
    static let navyBottom = Color(light: Color(hex: 0x0F1A30), dark: Color(hex: 0x141F38))

    // MARK: Measures

    public static let corner: CGFloat = 26
    /// From the edge of the screen to a card.
    public static let margin: CGFloat = 16
    /// Between two cards.
    public static let gap: CGFloat = 12

    /// What colours a card's contents take, by what the card is.
    public struct Tone: Sendable {
        public let ink: Color
        public let secondary: Color
        public let hairline: Color
        /// The part of a bar or a row of dots that's done.
        public let progress: Color
        /// The part that isn't.
        public let track: Color
        /// Blue, green and red can't be read on navy: there it's said in white,
        /// and in words.
        public let isNavy: Bool

        public static let card = Tone(ink: Look.ink, secondary: Look.secondary, hairline: Look.hairline, progress: Look.blue, track: Look.hairline, isNavy: false)
        public static let navy = Tone(
            ink: .white,
            secondary: Color(hex: 0xAEBBD3),
            hairline: .white.opacity(0.14),
            progress: .white,
            track: .white.opacity(0.22),
            isNavy: true
        )
    }
}

public extension EnvironmentValues {
    /// The colours of the card this is on: `.card`, or `.navy` inside
    /// `navyCard()`.
    @Entry var lookTone: Look.Tone = .card
}

private struct LookFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let tracking: CGFloat

    init(_ size: CGFloat, _ weight: Font.Weight, _ tracking: CGFloat, _ style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.tracking = tracking
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight)).tracking(tracking)
    }
}

private struct LookCard: ViewModifier {
    let isNavy: Bool
    let corner: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        let isLight = colorScheme == .light
        content
            .environment(\.lookTone, isNavy ? .navy : .card)
            .background {
                if isNavy {
                    shape
                        .fill(LinearGradient(colors: [Look.navyTop, Look.navyBottom], startPoint: UnitPoint(x: 0.37, y: 0), endPoint: UnitPoint(x: 0.63, y: 1)))
                        .shadow(color: Color(hex: 0x0F1A30).opacity(isLight ? 0.22 : 0), radius: 14, y: 10)
                } else {
                    shape
                        .fill(Look.card)
                        .shadow(color: Color(hex: 0x101828).opacity(isLight ? 0.04 : 0), radius: 1, y: 1)
                        .shadow(color: Color(hex: 0x101828).opacity(isLight ? 0.05 : 0), radius: 10, y: 6)
                }
            }
            .menuPreviewShape(shape)
    }
}

private extension View {
    /// A card held down lifts in its own shape: left alone it came up with
    /// square corners.
    @ViewBuilder
    func menuPreviewShape(_ shape: RoundedRectangle) -> some View {
        #if os(iOS)
        contentShape(.contextMenuPreview, shape)
        #else
        self
        #endif
    }
}

public extension View {
    /// A size off the drawings that still grows with the reader's text size.
    /// `style` is the system style nearest to it, whose curve it grows by.
    func lookFont(_ size: CGFloat, _ weight: Font.Weight = .regular, tracking: CGFloat = 0, relativeTo style: Font.TextStyle = .body) -> some View {
        modifier(LookFont(size, weight, tracking, style))
    }

    /// The soft grey page (black in dark), behind the whole screen. Also takes
    /// the system's own background off a `List` or `Form`.
    func lookPage() -> some View {
        scrollContentBackground(.hidden).background(Look.page.ignoresSafeArea())
    }

    /// A white card. Pad the contents first.
    func lookCard(corner: CGFloat = Look.corner) -> some View {
        modifier(LookCard(isNavy: false, corner: corner))
    }

    /// The one dark card a screen may have. What's inside reads its colours
    /// from `\.lookTone`.
    func navyCard(corner: CGFloat = Look.corner) -> some View {
        modifier(LookCard(isNavy: true, corner: corner))
    }
}
