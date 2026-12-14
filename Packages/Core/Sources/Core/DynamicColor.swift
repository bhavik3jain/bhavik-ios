import SwiftUI

public extension Color {
    /// One colour in light appearance and another in dark, for a module whose
    /// accent can't be both: Recipes' chilli red is unreadable as text on
    /// black, and the red that reads there is too pale on white. Resolved by
    /// the system wherever it's drawn, so nothing has to watch `colorScheme`.
    init(light: Color, dark: Color) {
        #if os(macOS)
        let (light, dark) = (NSColor(light), NSColor(dark))
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
        #else
        let (light, dark) = (UIColor(light), UIColor(dark))
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
        #endif
    }

    /// A colour as it's written on a design: `Color(hex: 0xA31A21)`.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
