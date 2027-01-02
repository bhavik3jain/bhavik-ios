import Core
import SwiftUI

/// Chips set left to right, on to the next row when one won't fit.
struct MealFlowLayout: Layout {
    var spacing: CGFloat = 8

    private func frames(in width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var (x, y, rowHeight, widest) = (CGFloat.zero, CGFloat.zero, CGFloat.zero, CGFloat.zero)
        for subview in subviews {
            // No wider than the row: at the largest text sizes a name is.
            let ideal = subview.sizeThatFits(.unspecified)
            let size = ideal.width > width ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            if x > 0, x + size.width > width {
                (x, y, rowHeight) = (0, y + rowHeight + spacing, 0)
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (frames, CGSize(width: widest, height: y + rowHeight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        frames(in: proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(in: bounds.width, subviews).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}

/// Something to pick, or picked.
struct MealChip: View {
    let title: String
    var symbol: String?
    var isOn = false
    let action: () -> Void
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.caption)
                        .accessibilityHidden(true)
                }
                Text(title)
            }
            .font(.subheadline)
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(minHeight: layout == .sidebar ? nil : 44)
            .background(isOn ? AnyShapeStyle(.moduleAccent) : AnyShapeStyle(LayoutColor(phone: Look.soft, mac: .secondary.opacity(0.15))), in: .capsule)
            .contentShape(.capsule)
        }
        // Several share a list row, which would otherwise press them all.
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
