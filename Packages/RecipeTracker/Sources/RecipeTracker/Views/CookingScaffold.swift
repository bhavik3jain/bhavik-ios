import Core
import SwiftUI

/// Cooking mode's frame: the navy block (the Mac's is red) with the recipe's name at the top, a
/// page that scrolls, and the big buttons pinned to the foot. Every page of
/// cooking mode is one of these, so what comes before the first line is
/// another of them, not another screen.
struct CookingScaffold<Head: View, Page: View, Foot: View>: View {
    let name: String
    let close: () -> Void
    @ViewBuilder let head: Head
    @ViewBuilder let page: Page
    @ViewBuilder let foot: Foot

    @Environment(\.moduleLayout) private var layout
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                topBar
                head
            }
            .padding(.horizontal, 16)
            .padding(.top, layout == .sidebar ? 16 : 8)
            .padding(.bottom, 20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .foregroundStyle(.white)
            .background(Rectangle().fill(RecipeColors.stage).ignoresSafeArea(edges: [.top, .horizontal]))

            ScrollView {
                page
                    .padding(.horizontal, 20)
                    .padding(.vertical, 24)
                    .frame(maxWidth: 760, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)

            foot
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, layout == .sidebar ? 16 : 8)
                .frame(maxWidth: 760)
        }
        .background(Rectangle().fill(RecipeColors.cookingPage).ignoresSafeArea())
        .moduleTint()
    }

    /// Past the everyday text sizes the two words took the name's room, and
    /// were drawn over it.
    private var saysScreenOn: Bool { typeSize <= .xLarge }

    private var topBar: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.24), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Stop Cooking")
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "sun.max")
                if saysScreenOn { Text("Screen on") }
            }
            .font(.subheadline.weight(.semibold))
            // Past this the sun ran into the name.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Screen stays on")
        }
        .overlay {
            Text(verbatim: name)
                .font(.title3.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, saysScreenOn ? 104 : 56)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// The black button along the foot: Next, and Done.
struct CookingMainButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                // Two lines of "Start Cooking" at the largest text sizes took the
                // page's room.
                Text(title).lineLimit(1).minimumScaleFactor(0.5)
                Image(systemName: symbol).fontWeight(.bold).imageScale(.medium)
            }
            .font(.title2.weight(.bold))
            .foregroundStyle(RecipeColors.onStrong)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(RecipeColors.strong, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// How far along something is, white on the coloured block.
struct CookingBar: View {
    let progress: Double
    /// A mark part of the way: the first ring of "3-4 mins".
    var tick: Double?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.black.opacity(0.28))
                if progress > 0 {
                    Capsule().fill(.white).frame(width: max(proxy.size.width * progress, 12))
                }
                if let tick {
                    // White on white once the bar is past it: dark there.
                    Capsule()
                        .fill(progress > tick ? AnyShapeStyle(RecipeColors.stage) : AnyShapeStyle(.white))
                        .frame(width: 4, height: 20)
                        .offset(x: proxy.size.width * tick - 2)
                }
            }
            .frame(height: 12)
            .frame(maxHeight: .infinity)
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }
}
