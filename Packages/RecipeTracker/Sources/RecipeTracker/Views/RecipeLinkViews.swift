import SwiftUI

/// A web address among the lines: where it goes, and a button to go there.
struct RecipeLinkRow: View {
    let link: RecipeLink
    let open: ((RecipeLink) -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                RecipeTile(icon: link.isVideo ? .video : .link)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: link.title ?? link.host)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                    Text(verbatim: link.title == nil ? link.address : link.host)
                        .font(.footnote)
                        .foregroundStyle(RecipeColors.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Link, \(link.title ?? link.host)")
            if let open {
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Button(link.isVideo ? "Watch" : "Open") { open(link) }
                    .buttonStyle(RecipeQuietButtonStyle())
                    .accessibilityLabel(link.isVideo ? "Watch on \(link.host)" : "Open \(link.host)")
            }
        }
    }
}

/// The only thing in a recipe so far: the address in full, and one big button.
struct RecipeLinkCard: View {
    let link: RecipeLink
    let open: (RecipeLink) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                RecipeTile(icon: link.isVideo ? .video : .link, size: 60)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: link.title ?? link.host)
                        .font(.body.weight(.semibold))
                    Text(verbatim: link.address)
                        .font(.footnote)
                        .foregroundStyle(RecipeColors.secondary)
                        .lineLimit(4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Link, \(link.title ?? link.host)")
            Button { open(link) } label: {
                Label(link.isVideo ? "Watch" : "Open", systemImage: link.isVideo ? "play.fill" : "safari")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(RecipeColors.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(RecipeColors.accent, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .recipeCard()
    }
}

/// The rounded square beside a recipe's name.
struct RecipeTile: View {
    let icon: RecipeIcon
    var size: CGFloat = 44
    /// On the Mac's selected row, which is red already.
    var isSelected = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        ZStack {
            if icon == .title {
                shape.strokeBorder(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(RecipeColors.dashed), style: StrokeStyle(lineWidth: size > 60 ? 2 : 1.5, dash: [3.5, 2.5]))
            } else {
                shape.fill(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(RecipeColors.tint))
            }
            picture
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(icon.spokenName)
    }

    @ViewBuilder
    private var picture: some View {
        let ink = isSelected ? RecipeColors.onWhite : RecipeColors.mark
        switch icon {
        case .place(let place):
            RecipeGlyphView(fixed: RecipeGlyph(place), size: size * 0.68, weight: 1.7).foregroundStyle(ink)
        case .list:
            RecipeGlyphView(fixed: .list, size: size * 0.68, weight: 1.7).foregroundStyle(ink)
        case .title:
            Image(systemName: "pencil")
                .font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(RecipeColors.secondary))
        case .video:
            Image(systemName: "play.fill").font(.system(size: size * 0.4)).foregroundStyle(ink)
        case .link:
            Image(systemName: "link").font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(ink)
        }
    }
}

extension RecipeIcon {
    var spokenName: String {
        switch self {
        case .place(let place): place.spokenName
        case .list: "A list"
        case .title: "Only a title"
        case .video: "A video"
        case .link: "A link"
        }
    }
}
