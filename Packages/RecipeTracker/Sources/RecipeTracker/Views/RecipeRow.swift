import SwiftUI

/// One recipe in the list: where it's made, its name, and its parts.
struct RecipeRow: View {
    let entry: RecipeListEntry
    /// The Mac's shorter row, in a list beside the recipe.
    var isCompact = false
    /// The Mac's selected row: white on red.
    var isSelected = false

    @Environment(\.dynamicTypeSize) private var typeSize

    private var outline: RecipeOutline { entry.outline }

    var body: some View {
        HStack(spacing: isCompact ? 10 : 12) {
            RecipeTile(icon: outline.icon, size: isCompact ? 34 : 44, isSelected: isSelected)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: entry.name)
                    .font(isCompact ? .body.weight(.medium) : .body.weight(.semibold))
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                Text(verbatim: outline.detail)
                    .font(isCompact ? .callout : .subheadline)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.9)) : AnyShapeStyle(RecipeColors.secondary))
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                // Beside the name they left it two letters wide.
                if typeSize.isAccessibilitySize { marks }
            }
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize { marks }
        }
        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .accessibilityElement(children: .combine)
    }

    private var marks: some View {
        HStack(spacing: 8) {
            if outline.startsNightBefore {
                Image(systemName: "moon.fill")
                    .accessibilityLabel("Starts the night before")
            }
            if outline.hasLink {
                Image(systemName: "link")
                    .accessibilityLabel("Has a link")
            }
            if outline.wayCount >= 2 {
                Text("\(outline.wayCount) ways")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 2)
                    .background(isSelected ? AnyShapeStyle(.black.opacity(0.22)) : AnyShapeStyle(RecipeColors.night), in: Capsule())
                    .fixedSize()
            }
        }
        .font(.subheadline)
        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(RecipeColors.nightText))
    }
}
