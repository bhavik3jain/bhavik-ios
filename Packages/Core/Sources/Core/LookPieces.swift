import SwiftUI

// The pieces the phone's screens are made of. Each reads its colours from
// `\.lookTone`, so the same one works on a white card and on the navy one.

/// A card's small heading over a big plain value: "Left to spend", "$2,316".
public struct CardHeading: View {
    private let title: String
    private let value: String
    private let subtitle: String
    @Environment(\.lookTone) private var tone

    public init(_ title: String, value: String, subtitle: String = "") {
        self.title = title
        self.value = value
        self.subtitle = subtitle
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .lookFont(15, relativeTo: .subheadline)
                .foregroundStyle(tone.secondary)
            Text(value)
                .lookFont(40, .semibold, tracking: -1, relativeTo: .largeTitle)
                .foregroundStyle(tone.ink)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .lookFont(15, relativeTo: .subheadline)
                    .foregroundStyle(tone.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// How far along something is, as pieces ("3 of 4") or as one bar when there
/// are too many to tell apart.
public struct LookProgress: Equatable, Sendable {
    public let done: Int
    public let total: Int

    /// More than this on a phone's width are slivers.
    public static let mostSegments = 24

    public init(done: Int, total: Int) {
        self.total = max(total, 0)
        self.done = min(max(done, 0), self.total)
    }

    public var fraction: Double { total > 0 ? Double(done) / Double(total) : 0 }
    /// Nil for one continuous bar.
    public var segments: Int? { (1...Self.mostSegments).contains(total) ? total : nil }
}

/// A row of 4 pt pieces, the done ones filled; one bar past 24 of them.
public struct ProgressSegments: View {
    private let progress: LookProgress
    @Environment(\.lookTone) private var tone

    public init(_ progress: LookProgress) {
        self.progress = progress
    }

    public var body: some View {
        if let count = progress.segments {
            HStack(spacing: count > 12 ? 3 : 4) {
                ForEach(0..<count, id: \.self) { index in
                    Capsule().fill(index < progress.done ? tone.progress : tone.track)
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
        } else {
            LookBar(progress.fraction)
        }
    }
}

/// One thin bar, `fraction` of it filled. Blue unless a colour says more:
/// green under budget, red over.
public struct LookBar: View {
    private let fraction: Double
    private let color: Color?
    @Environment(\.lookTone) private var tone

    public init(_ fraction: Double, color: Color? = nil) {
        self.fraction = min(max(fraction, 0), 1)
        self.color = color
    }

    public var body: some View {
        GeometryReader { proxy in
            Capsule().fill(tone.track)
                .overlay(alignment: .leading) {
                    Capsule().fill(color ?? tone.progress).frame(width: proxy.size.width * fraction)
                }
                .clipShape(.capsule)
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// An empty ring to tick something off with, or a blue disc once it's done.
/// Its target is 44 pt however small it's drawn.
public struct LookCheck: View {
    private let label: String
    private let isDone: Bool
    private let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 22
    @Environment(\.lookTone) private var tone

    public init(_ label: String, isDone: Bool = false, action: @escaping () -> Void) {
        self.label = label
        self.isDone = isDone
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            LookCheckMark(isDone: isDone)
                .frame(width: size, height: size)
                .padding(12)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(-12)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isDone ? .isSelected : [])
        .sensoryFeedback(.success, trigger: isDone) { _, done in done }
    }
}

/// The ring itself, for a row that is a button as a whole.
public struct LookCheckMark: View {
    private let isDone: Bool
    private let ring: Color?
    @Environment(\.lookTone) private var tone

    public init(isDone: Bool, ring: Color? = nil) {
        self.isDone = isDone
        self.ring = ring
    }

    public var body: some View {
        if isDone {
            Image(systemName: "checkmark.circle.fill").resizable().foregroundStyle(tone.progress)
        } else {
            Circle().strokeBorder(ring ?? Look.ring, lineWidth: 1.75)
        }
    }
}

/// A row of a card: an icon if it has one, a name, a short fact and a chevron.
/// Put several in a `RowCard`. Wrap it in a `Button` or `NavigationLink`.
public struct LookRow: View {
    private let title: String
    private let systemImage: String?
    private let value: String
    private let showsChevron: Bool
    @Environment(\.lookTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(_ title: String, systemImage: String? = nil, value: String = "", showsChevron: Bool = true) {
        self.title = title
        self.systemImage = systemImage
        self.value = value
        self.showsChevron = showsChevron
    }

    public var body: some View {
        HStack(spacing: 14) {
            if let systemImage {
                LookIcon(systemImage).frame(width: 26)
            }
            // Side by side a long fact squeezed the name to a letter a line.
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            layout {
                Text(title)
                    .lookFont(17, .medium, tracking: -0.2)
                    .foregroundStyle(tone.ink)
                    .layoutPriority(1)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if !value.isEmpty {
                    Text(value)
                        .lookFont(15, relativeTo: .subheadline)
                        .foregroundStyle(tone.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(tone.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A plain line icon at a card's size, grown with the text but not past what a
/// circle holds.
public struct LookIcon: View {
    private let systemName: String
    private let size: CGFloat
    @Environment(\.lookTone) private var tone

    public init(_ systemName: String, size: CGFloat = 21) {
        self.systemName = systemName
        self.size = size
    }

    public var body: some View {
        Image(systemName: systemName)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: size, weight: .regular))
            .foregroundStyle(tone.ink)
            .accessibilityHidden(true)
    }
}

/// A white card of rows with a hairline between them, starting `inset` in
/// (40 clears a `LookRow`'s icon).
public struct RowCard<Content: View>: View {
    private let inset: CGFloat
    private let content: Content

    public init(inset: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.inset = inset
        self.content = content()
    }

    public var body: some View {
        Group(subviews: content) { rows in
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    row
                    if row.id != rows.last?.id { LookHairline().padding(.leading, inset) }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 4)
        .lookCard()
    }
}

/// The 1 pt line between two rows.
public struct LookHairline: View {
    @Environment(\.lookTone) private var tone
    public init() {}
    public var body: some View { Rectangle().fill(tone.hairline).frame(height: 1).accessibilityHidden(true) }
}

/// A round 44 pt button on the page, like the + and the back chevron.
public struct CircleButton: View {
    private let systemImage: String
    private let label: String
    private let action: () -> Void

    public init(_ systemImage: String, label: String, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.label = label
        self.action = action
    }

    public var body: some View {
        Button(action: action) { CircleIcon(systemImage) }
            .buttonStyle(.pressable)
            .accessibilityLabel(label)
    }
}

/// The circle on its own, for a `Menu`'s label.
public struct CircleIcon: View {
    private let systemImage: String

    public init(_ systemImage: String) {
        self.systemImage = systemImage
    }

    public var body: some View {
        LookIcon(systemImage, size: 19)
            .frame(width: 44, height: 44)
            .lookCard(corner: 22)
            .contentShape(.circle)
    }
}

/// A page's big title with one control across from it: home's day, More, Edit
/// Home.
public struct LookPageHeader<Trailing: View>: View {
    private let title: String
    private let trailing: Trailing

    public init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .lookFont(28, .bold, tracking: -0.6, relativeTo: .title)
                .foregroundStyle(Look.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            trailing
        }
        .padding(.leading, 4)
        .frame(minHeight: 44)
    }
}

/// A screen's header when it has no navigation bar of its own: back chevron,
/// centred title, and whatever goes on the right.
public struct LookBackHeader<Trailing: View>: View {
    private let title: String
    private let backLabel: String
    private let back: () -> Void
    private let trailing: Trailing

    public init(_ title: String, backLabel: String = "Home", back: @escaping () -> Void, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.backLabel = backLabel
        self.back = back
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: 8) {
            CircleButton("chevron.left", label: backLabel, action: back)
            Text(title)
                .lookFont(17, .semibold, tracking: -0.2, relativeTo: .headline)
                .foregroundStyle(Look.ink)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            // As wide as the chevron even when empty, or the title sits off
            // centre.
            trailing.frame(minWidth: 44, minHeight: 44)
        }
    }
}

/// What a card says when there's nothing in it yet, with the one thing to do
/// about it.
public struct EmptyStateCard: View {
    private let title: String
    private let message: String
    private let button: String
    private let action: (() -> Void)?

    public init(_ title: String, message: String = "", button: String = "", action: (() -> Void)? = nil) {
        self.title = title
        self.message = message
        self.button = button
        self.action = action
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .lookFont(19, .semibold, tracking: -0.4, relativeTo: .title3)
                .foregroundStyle(Look.ink)
                .accessibilityAddTraits(.isHeader)
            if !message.isEmpty {
                Text(message)
                    .lookFont(15, relativeTo: .subheadline)
                    .foregroundStyle(Look.secondary)
            }
            if let action, !button.isEmpty {
                SoftButton(button, fills: true, action: action).padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .lookCard()
    }
}

/// A quiet capsule button: blue words on grey, or navy words on white on the
/// navy card.
public struct SoftButton: View {
    private let title: String
    private let fills: Bool
    private let action: () -> Void
    @Environment(\.lookTone) private var tone

    public init(_ title: String, fills: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.fills = fills
        self.action = action
    }

    private var isOnNavy: Bool { tone.isNavy }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .lookFont(15, .semibold, tracking: -0.1, relativeTo: .subheadline)
                .foregroundStyle(isOnNavy ? Look.navy : Look.blue)
                .multilineTextAlignment(.center)
                .padding(.horizontal, fills ? 12 : 18)
                .padding(.vertical, 10)
                .frame(maxWidth: fills ? .infinity : nil, minHeight: isOnNavy ? 46 : 44)
                .background(isOnNavy ? Color.white : Look.soft, in: .rect(cornerRadius: 23))
                .contentShape(.rect(cornerRadius: 23))
        }
        .buttonStyle(.pressable)
    }
}

/// The blue capsule that finishes something: Edit Home's Done.
public struct DoneButton: View {
    private let title: String
    private let action: () -> Void

    public init(_ title: String = "Done", action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .lookFont(16, .semibold, relativeTo: .callout)
                .foregroundStyle(Look.onBlue)
                .padding(.horizontal, 20)
                .frame(minHeight: 44)
                .background(Look.blue, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
    }
}

/// Shrinks a little under the finger, or only dims with Reduce Motion on.
public struct PressableStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View { Pressed(configuration: configuration) }

    private struct Pressed: View {
        let configuration: Configuration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .opacity(configuration.isPressed ? 0.85 : 1)
                .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
        }
    }
}

public extension ButtonStyle where Self == PressableStyle {
    /// A card or capsule that gives a little when it's pressed.
    static var pressable: PressableStyle { PressableStyle() }
}

/// A white number on red: how many things there are to do behind whatever it
/// sits on. Nothing at all for none.
public struct CountBadge: View {
    private let count: Int

    public init(_ count: Int) { self.count = count }

    public var body: some View {
        if count > 0 {
            Text("\(count)")
                .lookFont(12, .semibold, relativeTo: .caption)
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .frame(minWidth: 20, minHeight: 20)
                .background(Look.red, in: .capsule)
        }
    }
}

/// The small floating pill that switches a screen's sections, in place of a
/// tab bar. Sections past what fits go in `more`, under a last item of that
/// name which takes the chosen one's name while it's open.
public struct SectionPill<ID: Hashable>: View {
    public struct Item: Identifiable {
        public let id: ID
        public let title: String
        public let systemImage: String
        /// How many things to do are in it.
        public let badge: Int

        public init(_ id: ID, title: String, systemImage: String = "", badge: Int = 0) {
            self.id = id
            self.title = title
            self.systemImage = systemImage
            self.badge = badge
        }
    }

    @Binding private var selection: ID
    private let items: [Item]
    private let more: [Item]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var namespace

    public init(selection: Binding<ID>, items: [Item], more: [Item] = []) {
        _selection = selection
        self.items = items
        self.more = more
    }

    public var body: some View {
        // Words that don't fit at their own size get smaller margins, and
        // then a row that scrolls.
        ViewThatFits(in: .horizontal) {
            row(padding: 17)
            row(padding: 11)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) { row(padding: 14) }
                    .scrollIndicators(.hidden)
                    .onChange(of: selection, initial: true) { _, id in proxy.scrollTo(id, anchor: .center) }
            }
        }
        .padding(4)
        .clipShape(.capsule)
        .background {
            Capsule().fill(Look.card)
                .overlay { Capsule().strokeBorder(Look.hairline, lineWidth: colorScheme == .dark ? 1 : 0) }
                .shadow(color: Color(hex: 0x101828).opacity(colorScheme == .dark ? 0 : 0.14), radius: 14, y: 6)
        }
        .padding(.horizontal, Look.margin)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
        // The system's own tab bar stops growing here too: past it three
        // names no longer fit side by side.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func row(padding: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                Button { select(item.id) } label: { label(item.title, isSelected: item.id == selection, padding: padding, badge: item.badge) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item.id == selection ? .isSelected : [])
                    .id(item.id)
            }
            if !more.isEmpty {
                let chosen = more.first { $0.id == selection }
                Menu {
                    Picker("More", selection: Binding { selection } set: { select($0) }) {
                        ForEach(more) { Label($0.title, systemImage: $0.systemImage).tag($0.id) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    label(chosen?.title ?? "More", isSelected: chosen != nil, padding: padding)
                }
                // It opens upwards, which turned the list upside down.
                .menuOrder(.fixed)
                .buttonStyle(.plain)
                .accessibilityLabel(chosen.map { "More sections, \($0.title)" } ?? "More sections")
            }
        }
    }

    private func label(_ title: String, isSelected: Bool, padding: CGFloat, badge: Int = 0) -> some View {
        Text(title)
            .lookFont(15, .semibold, tracking: -0.1, relativeTo: .subheadline)
            .foregroundStyle(isSelected ? Look.ink : Look.secondary)
            .lineLimit(1)
            .fixedSize()
            // On the corner: beside the word it pushed the last section, the
            // one it was on, off the end of the pill.
            .overlay(alignment: .topTrailing) { CountBadge(badge).fixedSize().scaleEffect(0.85).offset(x: 13, y: -11) }
            .padding(.horizontal, padding)
            .frame(minHeight: 44)
            .background {
                if isSelected { Capsule().fill(Look.soft).matchedGeometryEffect(id: "chosen", in: namespace) }
            }
            .contentShape(.capsule)
    }

    private func select(_ id: ID) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { selection = id }
    }
}
