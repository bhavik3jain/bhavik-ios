import SwiftUI

/// Words and chips set like a paragraph: left to right, baselines in line,
/// on to the next row when one won't fit. A `Text` can't hold a button, and a
/// timer has to be one.
struct RecipeFlowLayout: Layout {
    /// The width of a space.
    var wordSpacing: CGFloat
    var lineSpacing: CGFloat

    /// False for a piece with no space in front of it in the note, which
    /// stays with the one before: "(" and "overnight".
    struct SpaceBefore: LayoutValueKey {
        static let defaultValue = true
    }

    private struct Item {
        let index: Int
        let x: CGFloat
        let size: CGSize
        let ascent: CGFloat
    }

    private struct Row {
        var items: [Item] = []
        var width: CGFloat = 0
        var ascent: CGFloat { items.map(\.ascent).max() ?? 0 }
        var descent: CGFloat { items.map { $0.size.height - $0.ascent }.max() ?? 0 }
        var height: CGFloat { ascent + descent }
    }

    private func rows(in width: CGFloat, _ subviews: Subviews) -> [Row] {
        let proposal = ProposedViewSize(width: width.isFinite ? width : nil, height: nil)
        let dimensions = subviews.map { $0.dimensions(in: proposal) }

        // Pieces that stay together move to the next row together.
        var groups: [[Int]] = []
        for index in subviews.indices {
            if index > 0, !subviews[index][SpaceBefore.self] {
                groups[groups.count - 1].append(index)
            } else {
                groups.append([index])
            }
        }

        var rows = [Row()]
        for group in groups {
            let groupWidth = group.reduce(0) { $0 + dimensions[$1].width }
            let gap = rows[rows.count - 1].items.isEmpty ? 0 : wordSpacing
            if rows[rows.count - 1].width + gap + groupWidth > width, !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            for (position, index) in group.enumerated() {
                let size = CGSize(width: dimensions[index].width, height: dimensions[index].height)
                var row = rows[rows.count - 1]
                var x = row.width + (position == 0 && !row.items.isEmpty ? wordSpacing : 0)
                // Too wide even on a row of its own: it has to break somewhere.
                if x + size.width > width, !row.items.isEmpty, groupWidth > width {
                    rows.append(Row())
                    row = Row()
                    x = 0
                }
                row.items.append(Item(index: index, x: x, size: size, ascent: dimensions[index][.firstTextBaseline]))
                row.width = x + size.width
                rows[rows.count - 1] = row
            }
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(in: proposal.width ?? .infinity, subviews)
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(rows.count - 1) * lineSpacing
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(in: bounds.width, subviews) {
            for item in row.items {
                subviews[item.index].place(
                    at: CGPoint(x: bounds.minX + item.x, y: y + row.ascent - item.ascent),
                    proposal: ProposedViewSize(width: item.size.width, height: item.size.height)
                )
            }
            y += row.height + lineSpacing
        }
    }

    /// The first row's baseline, so a step's number sits level with its words.
    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard guide == .firstTextBaseline else { return nil }
        return rows(in: bounds.width, subviews).first.map { bounds.minY + $0.ascent }
    }
}
