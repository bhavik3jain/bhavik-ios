#if os(iOS)
import Core
import FinanceTracker
import SwiftUI

/// The iPhone's home screen: the day, a dark tile for what matters most, two
/// small ones, a wide one, and the other trackers as icons.
///
/// It reads no store: `HomeView` has the queries, and hands over what each
/// tile says, what its menu offers and what a tap does.
struct PhoneHome<Peek: View, MenuItems: View>: View {
    /// The trackers with a tile, top first.
    let tiles: [SelectedModule]
    /// The rest, in order.
    let others: [SelectedModule]
    /// The day its title names.
    let now: Date
    let tile: (SelectedModule) -> HomeTile
    let perform: (SelectedModule, HomeTile.Action) -> Void
    let openPage: (HomePage) -> Void
    @ViewBuilder let peek: (SelectedModule) -> Peek
    @ViewBuilder let menu: (SelectedModule) -> MenuItems

    @Environment(\.dynamicTypeSize) private var typeSize
    /// Regular on the open iPhone Duo's inner display.
    @Environment(\.horizontalSizeClass) private var widthClass

    private var isWide: Bool { widthClass == .regular }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                LookPageHeader(now.formatted(.dateTime.weekday(.wide))) { addMenu }
                    .padding(.bottom, 14)
                if isWide, !typeSize.isAccessibilitySize, !small.isEmpty {
                    wideTiles
                } else {
                    tileStack
                    othersRow.padding(.top, 32)
                }
            }
            .padding(.horizontal, Look.margin)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .frame(maxWidth: isWide ? 980 : .infinity)
            .frame(maxWidth: .infinity)
        }
        .lookPage()
    }

    /// Everything that can be added, from one place. Each opens that tracker's
    /// own editor over this screen.
    private var addMenu: some View {
        Menu {
            ForEach(tiles + others) { module in
                Button(module.addTitle, systemImage: module.lineIcon) { perform(module, .add()) }
            }
        } label: {
            CircleIcon("plus")
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Add")
    }

    // MARK: Tiles

    private var sized: [(module: SelectedModule, size: HomeTile.Size)] {
        Array(zip(tiles, HomeLayout.sizes(count: tiles.count)))
    }

    private var small: [SelectedModule] { sized.filter { $0.size == .small }.map(\.module) }

    private func first(_ size: HomeTile.Size) -> SelectedModule? { sized.first { $0.size == size }?.module }

    private var tileStack: some View {
        VStack(spacing: Look.gap) {
            if let top = first(.top) { view(top, .top) }
            if !small.isEmpty { smallTiles }
            if let wide = first(.wide) { view(wide, .wide) }
        }
    }

    /// Side by side while the words are a size that fits two across.
    private var smallTiles: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Look.gap)) : AnyLayout(HStackLayout(spacing: Look.gap))
        return layout { ForEach(small) { view($0, .small) } }
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The open Duo: the same four, two columns of them, so the top tile isn't
    /// stretched to twice the width of what it says. The icons go under the
    /// small ones, which are shorter than the other two together.
    private var wideTiles: some View {
        HStack(alignment: .top, spacing: Look.gap) {
            VStack(spacing: Look.gap) {
                if let top = first(.top) { view(top, .top) }
                if let wide = first(.wide) { view(wide, .wide) }
            }
            VStack(spacing: 30) {
                smallTiles
                othersRow
            }
        }
    }

    private func view(_ module: SelectedModule, _ size: HomeTile.Size) -> some View {
        HomeTileView(tile(module), size: size, name: module.accent.name) { perform(module, $0) }
            .overlay(alignment: .topTrailing) { dueBadge(module).offset(x: 6, y: -6) }
            .contentShape(.contextMenuPreview, .rect(cornerRadius: Look.corner))
            .contextMenu {
                menu(module)
                Divider()
                Button("Edit Home", systemImage: "square.grid.2x2") { openPage(.edit) }
            } preview: {
                peek(module)
            }
    }

    // MARK: The others

    @ViewBuilder
    private var othersRow: some View {
        if typeSize.isAccessibilitySize {
            // Five across, a name this size is two letters and a dot.
            RowCard(inset: 40) {
                ForEach(others.prefix(4)) { module in
                    Button { perform(module, .open) } label: { LookRow(module.accent.name, systemImage: module.lineIcon) }
                        .contextMenu { menu(module) } preview: { peek(module) }
                }
                Button { openPage(.more) } label: { LookRow("More", systemImage: "ellipsis") }
            }
            .buttonStyle(.plain)
        } else {
            HStack(alignment: .top, spacing: 0) {
                ForEach(others.prefix(4)) { module in
                    circle(module.accent.name, module.lineIcon) { perform(module, .open) }
                        .overlay(alignment: .top) { dueBadge(module).offset(x: 20, y: -4) }
                        .contextMenu { menu(module) } preview: { peek(module) }
                }
                circle("More", "ellipsis") { openPage(.more) }
                    .overlay(alignment: .top) {
                        // Finance is in there, and the number is its.
                        if others.dropFirst(4).contains(.finance) { perksBadge.offset(x: 20, y: -4) }
                    }
            }
        }
    }

    /// How many card perks there are to use, on Finance: the number on the app's icon,
    /// and where it comes from.
    @ViewBuilder
    private func dueBadge(_ module: SelectedModule) -> some View {
        if module == .finance { perksBadge }
    }

    @ViewBuilder
    private var perksBadge: some View {
        let due = CardPerkReminders.shared.dueCount
        if due > 0 {
            CountBadge(due).accessibilityLabel("\(counted(due, "card perk")) to use")
        }
    }

    private func circle(_ name: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                LookIcon(icon)
                    .frame(width: 52, height: 52)
                    .lookCard(corner: 26)
                Text(name)
                    .lookFont(13, .medium, relativeTo: .footnote)
                    .foregroundStyle(Look.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
    }
}

/// What home opens over itself.
enum HomePage: String, Identifiable {
    case more, edit
    var id: String { rawValue }
}

/// An editor opened from home: a tracker's, and which of them (`Action.add`).
struct HomeAdd: Identifiable {
    let module: SelectedModule
    let what: String
    var id: String { "\(module.rawValue).\(what)" }
}

/// Every tracker without a tile, each with one short fact, then Edit Home and
/// Settings.
struct MoreView: View {
    let others: [SelectedModule]
    let fact: (SelectedModule) -> String
    let open: (SelectedModule) -> Void
    let edit: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    LookPageHeader("More") { CircleButton("xmark", label: "Close") { dismiss() } }
                    if !others.isEmpty {
                        RowCard(inset: 40) {
                            ForEach(others) { module in
                                Button { open(module) } label: {
                                    LookRow(module.accent.name, systemImage: module.lineIcon, value: fact(module))
                                }
                            }
                        }
                    }
                    RowCard(inset: 40) {
                        Button(action: edit) { LookRow("Edit home", systemImage: "square.grid.2x2") }
                        NavigationLink { AppSettingsView() } label: { LookRow("Settings", systemImage: "gearshape") }
                    }
                }
                .buttonStyle(.plain)
                .padding(Look.margin)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .lookPage()
            .toolbar(.hidden, for: .navigationBar)
            .navigationTitle("More")
        }
        .tint(Look.blue)
    }
}
#endif
