#if os(iOS)
import Core
import FinanceTracker
import SwiftUI

/// Edit Home: take a tile off, put another tracker in its place, and drag them
/// into order. What's on screen when it closes is what home shows.
struct EditHomeView: View {
    let visible: [SelectedModule]
    /// Whether Customize Trackers hides any, which are missing from here.
    let hidesSome: Bool
    let save: (HomeLayout) -> Void

    @ObservedObject private var store = HomeLayoutStore.shared
    @State private var draft: HomeLayoutDraft
    /// The tile being dragged, the finger, and the places as they were when it
    /// was picked up: each place it passes is worked out from those, or a tile
    /// dragged past two others left both somewhere new.
    @State private var drag: (id: String, at: CGPoint, from: HomeLayoutDraft)?
    /// Falls back to false however a drag ends. One the system cancels never
    /// reaches `onEnded`, and would leave its tile floating.
    @GestureState private var isDragging = false
    @State private var frames: [Int: CGRect] = [:]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(tiles: [SelectedModule], visible: [SelectedModule], hidesSome: Bool, save: @escaping (HomeLayout) -> Void) {
        self.visible = visible
        self.hidesSome = hidesSome
        self.save = save
        _draft = State(initialValue: HomeLayoutDraft(tiles.map(\.rawValue), places: min(visible.count, HomeLayout.count)))
    }

    private var spare: [SelectedModule] { visible.filter { !draft.places.contains($0.rawValue) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                LookPageHeader("Edit home") { DoneButton { dismiss() } }
                    .padding(.bottom, 20)
                places
                    .coordinateSpace(.named(Self.space))
                    .overlay(alignment: .topLeading) { floating }
                Text("Drag to reorder. The top tile gets the dark card.")
                    .lookFont(14, relativeTo: .subheadline)
                    .foregroundStyle(Look.secondary)
                    .padding(.horizontal, 4)
                    .padding(.top, 14)
                if draft.places.contains(SelectedModule.finance.rawValue) { financeChoice.padding(.top, 24) }
                if !spare.isEmpty { addTiles.padding(.top, 30) }
            }
            .padding(Look.margin)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .lookPage()
        .onChange(of: isDragging) { _, isDragging in
            if !isDragging { drag = nil }
        }
        .onDisappear(perform: saveDraft)
        // Left from here, the app can be closed without this screen ever
        // disappearing.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { saveDraft() }
        }
    }

    // MARK: The four places

    private nonisolated static let space = "places"

    private var places: some View {
        let sizes = HomeLayout.sizes(count: draft.places.count)
        let small = sizes.indices.filter { sizes[$0] == .small }
        return VStack(spacing: 14) {
            ForEach(sizes.indices.filter { sizes[$0] == .top }, id: \.self) { place($0, height: 116) }
            if !small.isEmpty {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 14))
                layout { ForEach(small, id: \.self) { place($0, height: 92) } }
            }
            ForEach(sizes.indices.filter { sizes[$0] == .wide }, id: \.self) { place($0, height: 76) }
        }
    }

    @ViewBuilder
    private func place(_ index: Int, height: CGFloat) -> some View {
        Group {
            if let id = draft.places[index], let module = SelectedModule(rawValue: id) {
                tile(module, isTop: index == 0, height: height)
                    .opacity(drag?.id == id ? 0.35 : 1)
                    .overlay(alignment: .topLeading) { removeButton(module) }
                    .overlay(alignment: .trailing) { handle(module) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(module.accent.name)
                    .accessibilityValue(index == 0 ? "Top tile" : "Tile \(index + 1) of \(draft.places.count)")
                    .accessibilityAction(named: "Remove") { change { $0.remove(id) } }
                    .accessibilityAction(named: "Move Earlier") { change { $0.move(id, to: index - 1) } }
                    .accessibilityAction(named: "Move Later") { change { $0.move(id, to: index + 1) } }
            } else {
                Text("Add a tile from below")
                    .lookFont(15, relativeTo: .subheadline)
                    .foregroundStyle(Look.secondary)
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: height)
                    .background {
                        RoundedRectangle(cornerRadius: Look.corner, style: .continuous)
                            .strokeBorder(Look.ring, style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frames[index] = $0 }
    }

    @ViewBuilder
    private func tile(_ module: SelectedModule, isTop: Bool, height: CGFloat) -> some View {
        let content = TileLabel(module: module)
            .padding(.leading, 20)
            .padding(.trailing, 44)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        if isTop { content.navyCard() } else { content.lookCard() }
    }

    private func removeButton(_ module: SelectedModule) -> some View {
        Button { change { $0.remove(module.rawValue) } } label: {
            Image(systemName: "minus")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 25, height: 25)
                .background(Color(hex: 0x5B626D), in: .circle)
                .padding(2.5)
                .background(Look.page, in: .circle)
                // 44 pt to press, 30 to look at.
                .padding(7)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .offset(x: -16, y: -16)
    }

    /// Dragged straight away, with no long press first: that's what a handle
    /// is for, and why it isn't the whole tile, which scrolls the page.
    private func handle(_ module: SelectedModule) -> some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(draft.places.first == module.rawValue ? Look.Tone.navy.secondary : Look.secondary)
            .frame(width: 52)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .highPriorityGesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.space))
                    .updating($isDragging) { _, isDragging, _ in isDragging = true }
                    .onChanged { value in
                        // The one picked up, not `module`: this handle belongs
                        // to a place, and once the tiles shuffle another
                        // tracker is in it, which then got dragged instead.
                        let (id, from) = drag.map { ($0.id, $0.from) } ?? (module.rawValue, draft)
                        drag = (id, value.location, from)
                        guard let index = frames.first(where: { $0.value.contains(value.location) })?.key,
                              draft.places.firstIndex(of: id) != index
                        else { return }
                        change {
                            $0 = from
                            $0.move(id, to: index)
                        }
                    }
            )
    }

    /// The tile under the finger. Its own place keeps a faint one, which moves
    /// as the others make room.
    @ViewBuilder
    private var floating: some View {
        if let drag, let module = SelectedModule(rawValue: drag.id) {
            TileLabel(module: module)
                .padding(.horizontal, 20)
                .frame(width: 190, height: 76, alignment: .leading)
                .lookCard()
                .position(x: drag.at.x - 60, y: drag.at.y)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    // MARK: The rest

    /// What Finance's tile shows, while it has one.
    private var financeChoice: some View {
        RowCard {
            Menu { FinanceTilePicker(store: store) } label: {
                HStack(spacing: 10) {
                    LookRow("Finance shows", value: store.financeStyle.title, showsChevron: false)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Look.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private var addTiles: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a tile")
                .lookFont(20, .bold, tracking: -0.4, relativeTo: .title3)
                .foregroundStyle(Look.ink)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 130 : 72), spacing: 4)], spacing: 20) {
                ForEach(spare) { module in
                    Button { change { $0.add(module.rawValue) } } label: {
                        VStack(spacing: 8) {
                            LookIcon(module.lineIcon, size: 21)
                                .frame(width: 54, height: 54)
                                .background(Look.soft, in: .circle)
                                .overlay(alignment: .topTrailing) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Look.card)
                                        .frame(width: 22, height: 22)
                                        .background(Look.blue, in: .circle)
                                        .offset(x: 4, y: -4)
                                }
                            Text(module.accent.name)
                                .lookFont(13, .medium, relativeTo: .footnote)
                                .foregroundStyle(Look.ink)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Add \(module.accent.name)")
                    .accessibilityHint(draft.isFull ? "Takes the last tile’s place" : "")
                }
            }
            .padding(.vertical, 20)
            .padding(.horizontal, 10)
            .lookCard()
            if hidesSome {
                Text("Trackers hidden in Settings aren’t shown here.")
                    .lookFont(14, relativeTo: .subheadline)
                    .foregroundStyle(Look.secondary)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func saveDraft() {
        save(draft.layout(visible: visible.map(\.rawValue)))
    }

    private func change(_ edit: (inout HomeLayoutDraft) -> Void) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { edit(&draft) }
    }
}

/// The choices for Finance's tile, for a menu. Saved as soon as one's picked.
struct FinanceTilePicker: View {
    @ObservedObject var store: HomeLayoutStore

    var body: some View {
        Picker("Finance shows", selection: Binding { store.financeStyle } set: { store.save($0) }) {
            ForEach(FinanceTileStyle.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.inline)
    }
}

private struct TileLabel: View {
    let module: SelectedModule
    @Environment(\.lookTone) private var tone

    var body: some View {
        HStack(spacing: 12) {
            LookIcon(module.lineIcon)
            Text(module.accent.name)
                .lookFont(17, .semibold, tracking: -0.2)
                .foregroundStyle(tone.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}
#endif
