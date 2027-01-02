import SwiftUI

// How a tracker's shared views take the phone's look and leave the Mac's
// alone: they ask for a colour or a container, and `\.moduleLayout` decides.
// The pieces in `LookPieces.swift` don't ask, so they're for views only the
// phone shows. Each package adds its own accent, in its `Views/ModuleLook.swift`.

public extension ModuleLayout {
    /// How tall something to tap is at least: 44 pt under a finger, as it was
    /// under a pointer.
    func tapHeight(mac: CGFloat) -> CGFloat { self == .sidebar ? mac : 44 }
    /// A menu of what else there is to do. The phone's buttons are circles
    /// already, and the circled dots were a ring inside one.
    var moreSymbol: String { self == .sidebar ? "ellipsis.circle" : "ellipsis" }
}

/// A colour that differs between the phone and the Mac.
public struct LayoutColor: ShapeStyle {
    public let phone: Color
    public let mac: Color
    /// On the phone's navy card, where blue and red can't be read.
    private let phoneOnNavy: Color

    public init(phone: Color, mac: Color, phoneOnNavy: Color? = nil) {
        self.phone = phone
        self.mac = mac
        self.phoneOnNavy = phoneOnNavy ?? phone
    }

    public func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        let color = environment.moduleLayout == .sidebar ? mac : environment.lookTone.isNavy ? phoneOnNavy : phone
        return color.resolve(in: environment)
    }
}

public extension ShapeStyle where Self == LayoutColor {
    /// What can be tapped, and how far along something is: the tracker's own
    /// accent on the Mac, the one blue on the phone.
    static func accent(mac: Color) -> LayoutColor { LayoutColor(phone: Look.blue, mac: mac, phoneOnNavy: .white) }
    /// A symbol that's only there to be recognised: plain ink on the phone.
    static func mark(mac: Color) -> LayoutColor { LayoutColor(phone: Look.ink, mac: mac, phoneOnNavy: .white) }
    /// Late, missing, owed or wrong. Orange on the Mac; the phone keeps to one
    /// red.
    static var moduleWarning: LayoutColor { LayoutColor(phone: Look.red, mac: .orange) }
    static var moduleGood: LayoutColor { LayoutColor(phone: Look.green, mac: .green) }
    static var moduleBad: LayoutColor { LayoutColor(phone: Look.red, mac: .red) }
}

private struct PhonePage: ViewModifier {
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        if layout == .sidebar {
            content
        } else {
            #if os(iOS)
            content.listSectionSpacing(Look.gap).headerProminence(.increased).lookPage().tint(Look.blue)
            #else
            content.lookPage().tint(Look.blue)
            #endif
        }
    }
}

private struct SecondaryAction: ViewModifier {
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        if layout == .sidebar { content.buttonStyle(.bordered) } else { content.buttonStyle(SoftButtonStyle()) }
    }
}

private struct HeaderDetail: ViewModifier {
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        if layout == .sidebar { content } else { content.font(.subheadline).foregroundStyle(Look.secondary) }
    }
}

private struct ProminentAction: ViewModifier {
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        if layout == .sidebar { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(BlueButtonStyle()) }
    }
}

private struct PrimaryAction: ViewModifier {
    let mac: Color
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        if layout == .sidebar { content.primaryActionStyle(tint: mac) } else { content.buttonStyle(BlueButtonStyle()) }
    }
}

private struct BlueButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Blue(configuration: configuration) }

    private struct Blue: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                // The words say it; with an icon beside them two of these broke
                // onto second lines.
                .labelStyle(.titleOnly)
                .lookFont(15, .semibold, tracking: -0.1, relativeTo: .subheadline)
                .foregroundStyle(isEnabled ? .white : Look.secondary)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .background(isEnabled ? Look.blueButton : Look.soft, in: .rect(cornerRadius: 22))
                .contentShape(.rect(cornerRadius: 22))
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}

private struct SoftButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Soft(configuration: configuration) }

    private struct Soft: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                // The words say it; with an icon beside them two of these broke
                // onto second lines.
                .labelStyle(.titleOnly)
                .lookFont(15, .semibold, tracking: -0.1, relativeTo: .subheadline)
                .foregroundStyle(isEnabled ? Look.blue : Look.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .background(Look.soft, in: .rect(cornerRadius: 22))
                .contentShape(.rect(cornerRadius: 22))
                .opacity(configuration.isPressed ? 0.6 : 1)
        }
    }
}

public extension View {
    /// The phone's grey page and blue controls, for a `List`, a `Form` or a
    /// screen of its own. Nothing on the Mac.
    func phonePage() -> some View { modifier(PhonePage()) }

    /// A button beside the main one, or in a row: blue words on a quiet
    /// capsule on the phone, the system's bordered one on the Mac.
    func moduleSecondaryAction() -> some View { modifier(SecondaryAction()) }

    /// The main button of a card: a blue capsule as tall as the quiet one
    /// beside it on the phone, the system's prominent one on the Mac.
    func moduleProminentAction() -> some View { modifier(ProminentAction()) }

    /// The one thing to do on a screen: the same capsule on the phone, glass in
    /// the tracker's colour on the Mac.
    func primaryAction(mac tint: Color) -> some View { modifier(PrimaryAction(mac: tint)) }

    /// The figure across from a section's title. The phone's titles are large, and
    /// it came out as large as they are.
    func headerDetail() -> some View { modifier(HeaderDetail()) }

    /// Lets a row in a card be swiped like one in a `List`, where the system
    /// can (iOS 27). Before that the same actions are in the row's menu.
    @ViewBuilder
    func swipesRows() -> some View {
        if #available(iOS 27, macOS 27, *) { swipeActionsContainer() } else { self }
    }
}

/// A `List` that is white cards on the grey page on the phone, and the
/// system's own on the Mac.
public struct ModuleList<Content: View>: View {
    @Environment(\.moduleLayout) private var layout
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        if layout == .sidebar {
            List { content }
        } else {
            List { Group { content }.listRowBackground(Look.card) }
                .phonePage()
        }
    }
}

/// The same for a `Form`.
public struct ModuleForm<Content: View>: View {
    @Environment(\.moduleLayout) private var layout
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        if layout == .sidebar {
            Form { content }
        } else {
            Form { Group { content }.listRowBackground(Look.card) }
                .phonePage()
        }
    }
}

/// A screen with nothing on it yet: a white card at the top on the phone,
/// with what there is to do about it, and the system's own on the Mac.
public struct ModuleEmpty<Actions: View>: View {
    private let title: String
    private let systemImage: String
    private let message: String
    private let actions: Actions
    @Environment(\.moduleLayout) private var layout

    public init(_ title: String, systemImage: String, message: String, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title
        self.systemImage = systemImage
        self.message = message
        self.actions = actions()
    }

    public var body: some View {
        if layout == .sidebar {
            ContentUnavailableView {
                Label(title, systemImage: systemImage)
            } description: {
                Text(message)
            } actions: {
                actions
            }
        } else {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .lookFont(19, .semibold, tracking: -0.4, relativeTo: .title3)
                        .foregroundStyle(Look.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(message)
                        .lookFont(15, relativeTo: .subheadline)
                        .foregroundStyle(Look.secondary)
                    VStack(alignment: .leading, spacing: 10) { actions }
                        .controlSize(.large)
                        .padding(.top, 10)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .lookCard()
                Spacer(minLength: 0)
            }
            .padding(Look.margin)
        }
    }
}

/// A phone screen of cards: one column, no wider than is comfortable to read on
/// the open iPhone Duo.
public struct CardPage<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.gap) { content }
                .padding(.horizontal, Look.margin)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
        }
        .swipesRows()
        .lookPage()
    }
}

/// A heading on the page over a card of rows, with a line under it if there's
/// something to explain.
public struct CardGroup<Content: View, Trailing: View>: View {
    private let title: String
    private let footer: String
    private let inset: CGFloat
    private let content: Content
    private let trailing: Trailing

    public init(_ title: String = "", footer: String = "", inset: CGFloat = 0, @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.footer = footer
        self.inset = inset
        self.content = content()
        self.trailing = trailing()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !title.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title)
                        .lookFont(19, .semibold, tracking: -0.4, relativeTo: .title3)
                        .foregroundStyle(Look.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    trailing
                }
                .padding(.horizontal, 4)
                .padding(.top, 10)
            }
            RowCard(inset: inset) { content }
            if !footer.isEmpty { PageNote(footer) }
        }
    }
}

public extension CardGroup where Trailing == EmptyView {
    init(_ title: String = "", footer: String = "", inset: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.init(title, footer: footer, inset: inset, content: content) { EmptyView() }
    }
}

/// A quiet line on the page, under a card.
public struct PageNote: View {
    private let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Text(text)
            .lookFont(13, relativeTo: .footnote)
            .foregroundStyle(Look.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

/// A row's name over a quieter line about it.
public struct RowText: View {
    private let title: String
    private let detail: String
    private let isDone: Bool
    @Environment(\.lookTone) private var tone

    public init(_ title: String, detail: String = "", isDone: Bool = false) {
        self.title = title
        self.detail = detail
        self.isDone = isDone
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .lookFont(17, .medium, tracking: -0.2)
                .strikethrough(isDone)
                .foregroundStyle(isDone ? tone.secondary : tone.ink)
            if !detail.isEmpty {
                Text(detail)
                    .lookFont(14, relativeTo: .subheadline)
                    .foregroundStyle(tone.secondary)
                    .lineLimit(3)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A `ToolbarItem` for what a screen does (its +, its share button, its more
/// menu): plain ink on the phone, like the chevron beside it, where blue is
/// kept for finishing something. On the Mac, just a `ToolbarItem`.
public struct BarItem<Content: View>: ToolbarContent {
    private let placement: ToolbarItemPlacement
    private let content: Content

    public init(_ placement: ToolbarItemPlacement = .primaryAction, @ViewBuilder content: () -> Content) {
        self.placement = placement
        self.content = content()
    }

    public var body: some ToolbarContent {
        ToolbarItem(placement: placement) { content.modifier(BarInk()) }
    }
}

private struct BarInk: ViewModifier {
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        if layout == .sidebar { content } else { content.tint(Look.ink) }
    }
}
