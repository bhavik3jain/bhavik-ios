import SwiftUI

/// One of a module's own screens: an item in the floating pill on iOS, a
/// segment in the window's toolbar on the Mac.
///
/// Declared once per module (`<Module>TrackerModule.sections`) and read by
/// both, so a pill's item and a segment can't drift apart in name, symbol or value.
public struct ModuleSection: Identifiable, Hashable, Sendable {
    /// The selection's value. Stored nowhere, so renaming one only moves
    /// which screen a module opens on.
    public let id: String
    public let title: String
    public let systemImage: String
    /// A tracker's settings: a section on the phone, where there is nowhere else
    /// for them, but on the Mac a tab of the Settings window (⌘,) — not a
    /// segment beside the tracker's own screens, where "Settings" sat next to
    /// "Up Next" as if it were something to watch.
    public let isSettings: Bool

    public init(_ id: String, title: String, systemImage: String, isSettings: Bool = false) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.isSettings = isSettings
    }
}

/// How a module is being shown, set by whoever embeds it.
///
/// On the phone a module is a full-screen cover with a chevron back to the home
/// screen and a floating pill for its sections. On the Mac it sits in a split
/// view's detail pane, with its sections as a segmented control in the
/// window's toolbar — and nothing to go back to, so no chevron.
///
/// An environment value rather than `#if os(macOS)` so the feature packages
/// stay free of platform conditionals: they ask how they are being shown, not
/// where they are running.
public enum ModuleLayout: Sendable {
    /// A back chevron and a pill of sections — the iPhone and iPad.
    case tabs
    /// Neither; the sidebar picks the module and the toolbar its section.
    /// The Mac.
    case sidebar
}

public extension ModuleLayout {
    /// Where a module's lesser toolbar buttons go (Share, Rename): the phone's
    /// overflow on iOS, but beside the primary buttons on the Mac. As
    /// `.secondaryAction` there they sat on their own beside the section
    /// switcher in the middle of the toolbar.
    var secondaryToolbarPlacement: ToolbarItemPlacement {
        self == .sidebar ? .primaryAction : .secondaryAction
    }
}

private extension ModuleLayout {
    /// Where nothing set it: Home's Add Transaction sheet and the Settings
    /// window are outside the Mac's split view, and got the phone's look.
    static var platformDefault: ModuleLayout {
        #if os(macOS)
        .sidebar
        #else
        .tabs
        #endif
    }
}

public extension EnvironmentValues {
    /// See `ModuleLayout`. Defaults to `.tabs`, so nothing changes for a
    /// module that is never told otherwise.
    @Entry var moduleLayout: ModuleLayout = .platformDefault
}

/// A module's root: its sections behind a floating pill, or — in the sidebar
/// layout — just the selected section, full size.
///
/// Every module's root view goes through this, so the phone's chrome is built
/// in one place and can't be got wrong by a new module. A full-screen cover has
/// no way out of its own: each section's first screen carries `moduleScreen()`,
/// which puts the chevron home in its navigation bar, and a section that never
/// says it has one gets a floating chevron from here. A module always opens on
/// its first section, or the one it was asked for.
public struct ModuleTabView<Content: View>: View {
    @Binding var selection: String
    let sections: [ModuleSection]
    /// How many things to do are in a section, by its id.
    let badges: [String: Int]
    let content: (ModuleSection) -> Content

    @Environment(\.moduleLayout) private var layout

    public init(
        selection: Binding<String>,
        sections: [ModuleSection],
        badges: [String: Int] = [:],
        @ViewBuilder content: @escaping (ModuleSection) -> Content
    ) {
        precondition(!sections.isEmpty, "A module needs at least one section to open on.")
        _selection = selection
        self.sections = sections
        self.badges = badges
        self.content = content
    }

    private var current: ModuleSection {
        let shown = layout == .sidebar ? macSections : sections
        return shown.first { $0.id == selection } ?? shown[0]
    }

    /// The sections the Mac's toolbar switches between: not settings, which
    /// are in the Settings window there. Never empty — a module whose only
    /// section were settings would keep it.
    private var macSections: [ModuleSection] {
        let screens = sections.filter { !$0.isSettings }
        return screens.isEmpty ? sections : screens
    }

    public var body: some View {
        switch layout {
        case .sidebar:
            content(current)
                // A fresh identity per section, as a tab switch gives each
                // tab its own, so one screen's scroll position and pushed
                // detail don't carry over into the next.
                .id(current.id)
                .toolbar {
                    // The sections live in the tracker, centred in the window's
                    // toolbar the way Apple's own apps switch views. They used
                    // to be rows nested under the tracker in the sidebar, which
                    // grew and shrank the sidebar with every tracker picked and
                    // read as a second level of navigation.
                    if macSections.count > 1 {
                        ToolbarItem(placement: .principal) {
                            Picker("Section", selection: $selection) {
                                ForEach(macSections) { section in
                                    // A segment can only be words.
                                    Text(badges[section.id].map { $0 > 0 ? "\(section.title) (\($0))" : section.title } ?? section.title).tag(section.id)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                }
        case .tabs:
            PhoneSections(selection: $selection, sections: sections, badges: badges, content: content)
        }
    }
}

/// The way out of a module on the phone, and which of its sections have put
/// one on screen.
@MainActor
@Observable
public final class ModuleHome {
    fileprivate var sections: Set<String> = []
    /// Room under a screen's last row for the pill, which floats over whatever
    /// is behind it.
    fileprivate var bottomRoom: CGFloat = 0
    /// How often each section's own item was tapped while it was open, which
    /// goes back to its first screen, as a tab bar's does.
    fileprivate var returns: [String: Int] = [:]
    @ObservationIgnored fileprivate var dismiss: () -> Void = {}

    fileprivate init() {}

    /// Closes the module, back to the home screen.
    public func leave() { dismiss() }
}

private extension EnvironmentValues {
    @Entry var moduleSectionID = ""
}

public extension EnvironmentValues {
    /// Set inside a module on the phone, nil everywhere else. A sheet that
    /// shows one of a module's sections as a screen of its own sets it back to
    /// nil, or its chevron would close the whole module.
    @Entry var moduleHome: ModuleHome?
}

private struct PhoneSections<Content: View>: View {
    @Binding var selection: String
    let sections: [ModuleSection]
    let badges: [String: Int]
    let content: (ModuleSection) -> Content

    @Environment(\.dismiss) private var dismiss
    @State private var home = ModuleHome()
    /// Given to the sections a moment after they're first on screen, so the
    /// stand-in chevron never flashes up before the real one.
    @State private var hasSettled = false
    /// A pill left floating over the keyboard covered the field being typed in.
    @State private var isTyping = false

    private var current: ModuleSection { sections.first { $0.id == selection } ?? sections[0] }
    private var showsPill: Bool { sections.count > 1 && !isTyping }

    var body: some View {
        Group {
            if sections.count > 1 {
                // Still the system's `TabView`, with its bar hidden: it makes a
                // section only when it's first opened, and keeps its scroll
                // position and pushed screens from then on.
                TabView(selection: Binding { current.id } set: { selection = $0 }) {
                    ForEach(sections) { section in
                        Tab(section.title, systemImage: section.systemImage, value: section.id) {
                            shown(section)
                                .hidesTabBar()
                        }
                    }
                }
            } else {
                shown(sections[0])
            }
        }
        .overlay(alignment: .bottom) {
            if showsPill {
                SectionPill(
                    selection: Binding { current.id } set: { id in
                        if id == current.id { home.returns[id, default: 0] += 1 } else { selection = id }
                    },
                    items: sections.map { .init($0.id, title: $0.title, systemImage: $0.systemImage, badge: badges[$0.id] ?? 0) }
                )
                .padding(.bottom, 4)
                .transition(.opacity)
            }
        }
        .overlay(alignment: .topLeading) {
            if hasSettled, !home.sections.contains(current.id) {
                CircleButton("chevron.left", label: "Home") { dismiss() }.padding(.leading, Look.margin)
            }
        }
        .tint(Look.blue)
        .environment(\.moduleHome, home)
        .onAppear { home.dismiss = { dismiss() } }
        .onChange(of: sections.count > 1, initial: true) { _, hasPill in home.bottomRoom = hasPill ? 72 : 0 }
        .tracksKeyboard($isTyping)
        .task {
            try? await Task.sleep(for: .seconds(1))
            hasSettled = true
        }
    }

    private func shown(_ section: ModuleSection) -> some View {
        content(section).environment(\.moduleSectionID, section.id)
    }
}

private struct ModuleScreen: ViewModifier {
    @Environment(\.moduleHome) private var home
    @Environment(\.moduleLayout) private var layout
    @Environment(\.moduleSectionID) private var sectionID

    func body(content: Content) -> some View {
        if layout == .tabs {
            content
                .navigationBarTitleDisplayMode(.inline)
                .lookPage()
                .toolbar {
                    if let home {
                        ToolbarItem(placement: .navigation) {
                            Button("Home", systemImage: "chevron.left") { home.leave() }.tint(Look.ink)
                        }
                    }
                }
                .navigationBottomRoom(home?.bottomRoom ?? 0, returns: home?.returns[sectionID] ?? 0)
                .onAppear { home?.sections.insert(sectionID) }
        } else {
            content
        }
    }
}

private struct ModuleSubtitle: ViewModifier {
    let subtitle: String?
    @Environment(\.moduleLayout) private var layout

    func body(content: Content) -> some View {
        if layout == .sidebar, let subtitle, !subtitle.isEmpty, #available(iOS 26, macOS 11, *) {
            content.navigationSubtitle(subtitle)
        } else {
            content
        }
    }
}

public extension View {
    /// The first screen of one of a module's sections, on the phone: the
    /// chevron home, a small centred title and the soft grey page. Goes inside
    /// the section's `NavigationStack`, on the screen itself. Nothing at all
    /// on the Mac.
    func moduleScreen() -> some View {
        modifier(ModuleScreen())
    }

    /// The grey line under a screen's title in the Mac's toolbar — "Italy ·
    /// 6–14 Jun · Day 3 of 9". Only in the sidebar layout: iOS 26 draws a
    /// subtitle under the navigation bar's title too, and the phone screens
    /// already say the same thing in their own headers.
    func moduleSubtitle(_ subtitle: String?) -> some View {
        modifier(ModuleSubtitle(subtitle: subtitle))
    }
}
