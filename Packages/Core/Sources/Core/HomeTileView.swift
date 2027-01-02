import SwiftUI

/// Draws a tracker's `HomeTile` at one of its three sizes: navy at the top,
/// white below. Tapping it opens the tracker; a tick or a button on it does
/// its own thing.
public struct HomeTileView: View {
    private let tile: HomeTile
    private let size: HomeTile.Size
    private let name: String
    private let perform: (HomeTile.Action) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameter name: the tracker's, for VoiceOver.
    public init(_ tile: HomeTile, size: HomeTile.Size, name: String, perform: @escaping (HomeTile.Action) -> Void) {
        self.tile = tile
        self.size = size
        self.name = name
        self.perform = perform
    }

    private var content: HomeTile.Content { tile.content(size) }

    /// A card with a control of its own can't be one big button: VoiceOver
    /// would read it as one, and the control could never be reached.
    private var hasControls: Bool {
        switch content.detail {
        case .checks(let checks, _): !checks.isEmpty
        case .button: true
        default: false
        }
    }

    public var body: some View {
        if hasControls {
            card
                .onTapGesture { perform(.open) }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(name)
                .accessibilityAction(named: "Open \(name)") { perform(.open) }
        } else {
            Button { perform(.open) } label: { card }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens \(name)")
        }
    }

    @ViewBuilder
    private var card: some View {
        switch size {
        case .top:
            TopTile(content: content, perform: perform)
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: 204, maxHeight: .infinity, alignment: .topLeading)
                .navyCard()
                .contentShape(.rect(cornerRadius: Look.corner))
        case .small:
            SmallTile(content: content, perform: perform)
                .padding(18)
                .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? nil : 198, maxHeight: .infinity, alignment: .topLeading)
                .lookCard()
                .contentShape(.rect(cornerRadius: Look.corner))
        case .wide:
            WideTile(content: content, perform: perform)
                .padding(18)
                .frame(maxWidth: .infinity, minHeight: 106, alignment: .leading)
                .lookCard()
                .contentShape(.rect(cornerRadius: Look.corner))
        }
    }
}

// MARK: - Top

private struct TopTile: View {
    let content: HomeTile.Content
    let perform: (HomeTile.Action) -> Void
    @Environment(\.lookTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize

    /// With a line above it a name sits a size smaller; a prompt, which has
    /// only words, a size bigger.
    private var titleSize: CGFloat {
        switch content.detail {
        case .button: 26
        case .rows where content.figure == nil && content.subtitle.isEmpty: 30
        default: content.eyebrow.isEmpty ? 22 : 24
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Side by side a big number left the name a column one word wide.
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 0) {
                    if !content.eyebrow.isEmpty {
                        HStack(spacing: 8) {
                            Text(content.eyebrow).foregroundStyle(tone.secondary)
                            if !content.aside.isEmpty {
                                Spacer(minLength: 8)
                                Text(content.aside).foregroundStyle(content.detail.isLeaders ? tone.ink : tone.secondary)
                            }
                        }
                        .lookFont(15, relativeTo: .subheadline)
                        .padding(.bottom, content.title.isEmpty ? 0 : 5)
                    }
                    if !content.title.isEmpty {
                        Text(content.title)
                            .lookFont(content.isAmount ? 40 : titleSize, .semibold, tracking: content.isAmount ? -1 : -0.5, relativeTo: .title2)
                            .foregroundStyle(tone.ink)
                            .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                            .minimumScaleFactor(0.7)
                    }
                    if !content.subtitle.isEmpty {
                        Text(content.subtitle)
                            .lookFont(15, relativeTo: .subheadline)
                            .foregroundStyle(tone.secondary)
                            .padding(.top, 3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let figure = content.figure {
                    CornerFigure(figure: figure)
                }
            }
            if content.detail != .none {
                Spacer(minLength: 14)
                detail
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch content.detail {
        case .none: EmptyView()
        case .rows(let rows):
            VStack(spacing: 9) {
                LookHairline().padding(.bottom, 4)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in TileRow(row: row) }
            }
        case .checks(let checks, _):
            VStack(alignment: .leading, spacing: 0) {
                // One on its own is the thing to do next, under a line.
                if !content.title.isEmpty { LookHairline().padding(.bottom, 8) }
                ForEach(checks) { check in
                    TileCheck(check: check, size: content.title.isEmpty ? 19 : 17, ringSize: 22) { perform(.tick(check.id)) }
                        .frame(minHeight: content.title.isEmpty ? 44 : 36)
                }
            }
            .padding(.bottom, content.title.isEmpty ? 0 : -6)
        case .leaders(let leaders, _):
            VStack(spacing: 0) {
                ForEach(leaders) { leader in
                    HStack(spacing: 14) {
                        Text(leader.name)
                            .lookFont(18, .semibold, tracking: -0.2)
                            .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 92, alignment: .leading)
                            .lineLimit(1)
                        if !typeSize.isAccessibilitySize { LookBar(leader.fraction).scaleEffect(y: 1.5) }
                        Text(leader.value)
                            .lookFont(15, .medium, relativeTo: .subheadline)
                            .lineLimit(1)
                            .fixedSize()
                            // "2 wins" and "1 win": bars that start and end
                            // together can be compared.
                            .frame(minWidth: 50, alignment: .trailing)
                    }
                    .foregroundStyle(tone.ink)
                    .frame(minHeight: 42)
                }
            }
        case .progress(let progress, let row):
            VStack(spacing: 14) {
                ProgressSegments(progress)
                if let row { TileRow(row: row) }
            }
        case .dots(let progress, let done, let left):
            VStack(spacing: 14) {
                TileDots(progress: progress, size: 9, perRow: progress.total)
                HStack {
                    Text(done).foregroundStyle(tone.ink)
                    Spacer(minLength: 8)
                    Text(left).foregroundStyle(tone.secondary)
                }
                .lookFont(15, relativeTo: .subheadline)
            }
        case .week(let days):
            TileWeek(days: days, size: 22)
        case .bars(let values, let caption):
            HStack(alignment: .bottom, spacing: 16) {
                TileBars(values: values, width: 18, height: 62)
                Spacer(minLength: 0)
                if let caption {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(caption.value).lookFont(17, .semibold).foregroundStyle(tone.ink)
                        Text(caption.unit).lookFont(13, .medium, relativeTo: .footnote).foregroundStyle(tone.secondary)
                    }
                }
            }
        case .pace(let pace):
            PaceChart(pace: pace).frame(height: 84)
        case .flight(let flight):
            FlightArc(flight: flight)
        case .button(let title, let action):
            SoftButton(title, fills: true) { perform(action) }
        }
    }
}

private extension HomeTile.Detail {
    var isLeaders: Bool {
        if case .leaders = self { true } else { false }
    }
}

/// The big number in the top tile's corner, over what it counts.
private struct CornerFigure: View {
    let figure: HomeTile.Figure
    @Environment(\.lookTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 0) {
            Text(figure.value)
                .lookFont(figure.value.count > 3 ? 32 : 40, .semibold, tracking: -1, relativeTo: .largeTitle)
                .foregroundStyle(tone.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !figure.unit.isEmpty {
                Text(figure.unit)
                    .lookFont(13, .medium, relativeTo: .footnote)
                    .foregroundStyle(tone.secondary)
            }
        }
        .layoutPriority(1)
    }
}

// MARK: - Small

private struct SmallTile: View {
    let content: HomeTile.Content
    let perform: (HomeTile.Action) -> Void
    @Environment(\.lookTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(content.eyebrow)
                .lookFont(15, .semibold, tracking: -0.1, relativeTo: .subheadline)
                .foregroundStyle(tone.ink)
                .lineLimit(1)
                .padding(.bottom, content.isAmount ? 6 : content.title.isEmpty ? 8 : 12)
            if !content.title.isEmpty {
                Text(content.title)
                    .lookFont(content.isAmount ? 29 : 19, .semibold, tracking: content.isAmount ? -0.8 : -0.4, relativeTo: .title3)
                    .foregroundStyle(tone.ink)
                    .lineLimit(content.isAmount ? 1 : 2)
                    .minimumScaleFactor(content.isAmount ? 0.6 : 0.85)
            }
            if !content.subtitle.isEmpty {
                Text(content.subtitle)
                    .lookFont(14, relativeTo: .subheadline)
                    .foregroundStyle(tone.secondary)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                    .padding(.top, 3)
            }
            if content.detail != .none || content.figure != nil {
                // Lists start right under the title; the rest sits at the foot.
                if !isList { Spacer(minLength: 12) }
                detail
            }
        }
    }

    private var isList: Bool {
        switch content.detail {
        case .checks, .leaders: true
        default: false
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch content.detail {
        case .none, .flight:
            if let figure = content.figure { FootFigure(figure: figure) }
        case .rows(let rows):
            if let row = rows.first {
                VStack(alignment: .leading, spacing: 2) {
                    if !row.title.isEmpty {
                        Text(row.title)
                            .lookFont(13, relativeTo: .footnote)
                            .foregroundStyle(row.isLate ? Look.red : tone.secondary)
                    }
                    Text(row.value)
                        .lookFont(15, .medium, tracking: -0.1, relativeTo: .subheadline)
                        .foregroundStyle(tone.ink)
                }
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            }
        case .checks(let checks, let footer):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(checks) { check in
                    TileCheck(check: check, size: 15, ringSize: 20) { perform(.tick(check.id)) }
                        .frame(minHeight: 36)
                }
                FootNote(text: footer)
            }
        case .leaders(let leaders, let footer):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(leaders.enumerated()), id: \.element.id) { index, leader in
                    HStack(spacing: 8) {
                        Text(leader.name).lookFont(15, index == 0 ? .semibold : .regular, relativeTo: .subheadline)
                        Spacer(minLength: 4)
                        Text(leader.value)
                            .lookFont(15, index == 0 ? .medium : .regular, relativeTo: .subheadline)
                            .foregroundStyle(index == 0 ? tone.ink : tone.secondary)
                            .layoutPriority(1)
                    }
                    .foregroundStyle(tone.ink)
                    .lineLimit(1)
                    .frame(minHeight: 34)
                }
                FootNote(text: footer)
            }
        case .progress(let progress, _):
            VStack(alignment: .leading, spacing: 12) {
                if let figure = content.figure { FootFigure(figure: figure, size: 24) }
                ProgressSegments(progress)
            }
        case .dots(let progress, _, _):
            TileDots(progress: progress, size: 11, perRow: 8)
        case .week(let days):
            TileWeek(days: days, size: 14)
        case .bars(let values, _):
            VStack(alignment: .leading, spacing: 10) {
                TileBars(values: values, width: 11, height: 38)
                if let figure = content.figure { FootFigure(figure: figure, size: 27) }
            }
        case .pace(let pace):
            PaceChart(pace: pace).frame(height: 84)
        case .button(let title, let action):
            SoftButton(title, fills: true) { perform(action) }
        }
    }
}

/// The number at the foot of a small tile, with what it counts beside it.
private struct FootFigure: View {
    let figure: HomeTile.Figure
    var size: CGFloat?
    @Environment(\.lookTone) private var tone

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(figure.value)
                .lookFont(size ?? (figure.value.count > 3 ? 27 : 32), .semibold, tracking: -0.7, relativeTo: .title)
                .foregroundStyle(tone.ink)
                .layoutPriority(1)
            if !figure.unit.isEmpty {
                Text(figure.unit)
                    .lookFont(14, relativeTo: .subheadline)
                    .foregroundStyle(tone.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// "2 done today", at the foot of a small tile's list.
private struct FootNote: View {
    let text: String
    @Environment(\.lookTone) private var tone

    var body: some View {
        if !text.isEmpty {
            Spacer(minLength: 8)
            Text(text)
                .lookFont(13, relativeTo: .footnote)
                .foregroundStyle(tone.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: - Wide

private struct WideTile: View {
    let content: HomeTile.Content
    let perform: (HomeTile.Action) -> Void
    @Environment(\.lookTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        switch content.detail {
        case .rows(let rows):
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { LookHairline() }
                    TileRow(row: row, isLead: index == 0).frame(minHeight: 36)
                }
            }
        case .button(let title, let action):
            layout {
                heading
                SoftButton(title, fills: typeSize.isAccessibilitySize) { perform(action) }
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
            }
        default:
            VStack(alignment: .leading, spacing: 17) {
                layout {
                    heading
                    if let figure = content.figure {
                        Text([figure.value, figure.unit].filter { !$0.isEmpty }.joined(separator: " "))
                            .lookFont(22, .semibold, tracking: -0.6, relativeTo: .title2)
                            .foregroundStyle(tone.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .layoutPriority(1)
                    }
                }
                switch content.detail {
                case .progress(let progress, _), .dots(let progress, _, _): ProgressSegments(progress)
                case .week(let days): WeekSegments(days: days)
                case .pace(let pace): LookBar(pace.points.last?.y ?? 0, color: pace.meaning.line)
                default: EmptyView()
                }
            }
        }
    }

    private var layout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(content.title)
                .lookFont(17, .semibold, tracking: -0.2)
                .foregroundStyle(tone.ink)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            if !content.subtitle.isEmpty {
                Text(content.subtitle)
                    .lookFont(14, relativeTo: .subheadline)
                    .foregroundStyle(tone.secondary)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Pieces

private struct TileRow: View {
    let row: HomeTile.Row
    /// The first of a wide tile's two, which carries its news.
    var isLead = false
    @Environment(\.lookTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(row.title)
                .foregroundStyle(row.isLate ? lateColor : isLead || !row.emphasizesValue && !isSecond ? tone.ink : tone.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.value)
                .foregroundStyle(isLead || row.emphasizesValue ? tone.ink : tone.secondary)
                .lineLimit(1)
                .layoutPriority(row.emphasizesValue ? 0 : 1)
        }
        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
        .lookFont(isLead ? 17 : 15, isLead ? .semibold : .regular, tracking: isLead ? -0.2 : 0, relativeTo: isLead ? .body : .subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A white card's second row is all in grey.
    private var isSecond: Bool { !isLead && !tone.isNavy }
    /// Red on navy is unreadable; there it's said in words.
    private var lateColor: Color { tone.isNavy ? tone.ink : Look.red }
}

private struct TileCheck: View {
    let check: HomeTile.Check
    let size: CGFloat
    let ringSize: CGFloat
    let tick: () -> Void
    @Environment(\.lookTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    /// Filled at once, before the to-do has been saved and the tile redrawn.
    @State private var isTicked = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                isTicked = true
                tick()
            } label: {
                LookCheckMark(isDone: isTicked, ring: tone.isNavy ? tone.secondary : check.isLate ? Look.red : nil)
                    .frame(width: ringSize * min(scale, 1.6), height: ringSize * min(scale, 1.6))
                    // 44 pt across, and as tall as rows this close allow.
                    .padding(.horizontal, (44 - ringSize) / 2)
                    .padding(.vertical, 8)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, -(44 - ringSize) / 2)
            .padding(.vertical, -8)
            .accessibilityLabel("Tick off \(check.title)\(check.isLate ? ", overdue" : "")")
            Text(check.title)
                .lookFont(size, tracking: -0.2)
                .foregroundStyle(tone.ink)
                // On one line a folded Duo's small tile said "Return libra…".
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                .minimumScaleFactor(0.9)
                .layoutPriority(1)
            Spacer(minLength: 0)
            if !check.note.isEmpty, !typeSize.isAccessibilitySize {
                Text(check.note)
                    .lookFont(15, relativeTo: .subheadline)
                    .foregroundStyle(tone.secondary)
                    .lineLimit(1)
            }
        }
        .sensoryFeedback(.success, trigger: isTicked) { _, ticked in ticked }
        // Still here a moment later, it wasn't theirs to tick.
        .task(id: isTicked) {
            guard isTicked, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            isTicked = false
        }
    }
}

private struct TileDots: View {
    let progress: LookProgress
    let size: CGFloat
    let perRow: Int
    @Environment(\.lookTone) private var tone

    var body: some View {
        if let total = progress.segments {
            let columns = max(perRow, 1)
            VStack(alignment: .leading, spacing: 7) {
                ForEach(0..<((total + columns - 1) / columns), id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<columns, id: \.self) { column in
                            let index = row * columns + column
                            Circle()
                                .fill(index < progress.done ? tone.progress : tone.track)
                                .frame(maxWidth: size)
                                .frame(height: size)
                                .opacity(index < total ? 1 : 0)
                            // Spread across the card, but a handful of them
                            // stay together.
                            if column < columns - 1 { Spacer(minLength: 2).frame(maxWidth: columns < 12 && perRow == total ? 10 : nil) }
                        }
                        if columns < 12, perRow == total { Spacer(minLength: 0) }
                    }
                }
            }
            .accessibilityHidden(true)
        } else {
            ProgressSegments(progress)
        }
    }
}

private struct TileWeek: View {
    let days: [HomeTile.Day]
    let size: CGFloat
    @Environment(\.lookTone) private var tone

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                VStack(spacing: 7) {
                    Circle().fill(day.isDone ? tone.progress : tone.track).frame(width: size, height: size)
                    Text(day.initial)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(tone.secondary)
                }
                if index < days.count - 1 { Spacer(minLength: 0) }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A wide tile's week: a piece for each day, in its own place.
private struct WeekSegments: View {
    let days: [HomeTile.Day]
    @Environment(\.lookTone) private var tone

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                Capsule().fill(day.isDone ? tone.progress : tone.track)
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

private struct TileBars: View {
    let values: [Double]
    let width: CGFloat
    let height: CGFloat
    @Environment(\.lookTone) private var tone

    var body: some View {
        let most = values.max() ?? 0
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                RoundedRectangle(cornerRadius: min(4, width / 3), style: .continuous)
                    .fill(index == values.count - 1 ? tone.progress : tone.track)
                    .frame(width: width, height: most > 0 ? max(height * value / most, 6) : 6)
            }
        }
        .frame(height: height, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

private extension HomeTile.Pace.Meaning {
    var line: Color {
        switch self {
        case .under: Look.green
        case .ahead: Look.ink
        case .over: Look.red
        }
    }

    var fill: Color {
        switch self {
        case .under: Look.greenFill
        case .ahead: Look.soft
        case .over: Look.redFill
        }
    }
}

/// Spending so far as a line against a dotted even pace: green at or under it,
/// ink ahead of it, red over budget, white on navy. Also for a screen's own card, at any size.
public struct PaceChart: View {
    private let pace: HomeTile.Pace
    @Environment(\.lookTone) private var tone

    public init(pace: HomeTile.Pace) {
        self.pace = pace
    }

    public var body: some View {
        let isOnNavy = tone.isNavy
        let line = isOnNavy ? Color.white : pace.meaning.line
        let fill = isOnNavy ? Color.white.opacity(0.14) : pace.meaning.fill
        let window = pace.window
        GeometryReader { proxy in
            // Room for the dot at the end of the line, and for going over.
            let inset: CGFloat = 5
            let size = CGSize(width: proxy.size.width - inset, height: proxy.size.height - inset * 2)
            let most = max(window, pace.points.map(\.y).max() ?? window)
            let place = { (point: HomeTile.Pace.Point) in
                CGPoint(x: size.width * min(max(point.x / window, 0), 1), y: inset + size.height * (1 - max(point.y, 0) / most))
            }
            let points = pace.points.map(place)
            Path { path in
                path.move(to: place(.init(x: 0, y: 0)))
                path.addLine(to: place(.init(x: window, y: window)))
            }
            .stroke(tone.secondary.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.5, 5]))
            if let first = points.first, let last = points.last, points.count > 1 {
                Path { path in
                    path.addLines(points)
                    path.addLine(to: CGPoint(x: last.x, y: inset + size.height))
                    path.addLine(to: CGPoint(x: first.x, y: inset + size.height))
                    path.closeSubpath()
                }
                .fill(fill)
                Path { $0.addLines(points) }
                    .stroke(line, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                Circle().fill(line)
                    .frame(width: 8, height: 8)
                    .padding(2)
                    .background(isOnNavy ? Look.navy : Look.card, in: .circle)
                    .position(last)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct FlightArc: View {
    let flight: HomeTile.Flight
    @Environment(\.lookTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .bottom, spacing: 18) {
            end(flight.from, flight.departs, .leading)
            if typeSize.isAccessibilitySize {
                Spacer(minLength: 0)
            } else {
                arc.frame(height: 50).padding(.bottom, 8)
            }
            end(flight.to, flight.arrives, .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        let leaves = [flight.from, flight.departs].filter { !$0.isEmpty }.joined(separator: " at ")
        let lands = [flight.to, flight.arrives].filter { !$0.isEmpty }.joined(separator: " at ")
        return "Flight from \(leaves) to \(lands)"
    }

    private func end(_ code: String, _ time: String, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(code).lookFont(22, .semibold, tracking: -0.4, relativeTo: .title2).foregroundStyle(tone.ink)
            if !time.isEmpty {
                Text(time).lookFont(15, relativeTo: .subheadline).foregroundStyle(tone.secondary)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private var arc: some View {
        GeometryReader { proxy in
            let (width, height) = (proxy.size.width, proxy.size.height)
            let (start, finish) = (CGPoint(x: 5, y: height - 5), CGPoint(x: width - 5, y: height - 5))
            // A quadratic curve peaks halfway to its control point.
            let peak: CGFloat = 8
            Path { path in
                path.move(to: start)
                path.addQuadCurve(to: finish, control: CGPoint(x: width / 2, y: 2 * peak - start.y))
            }
            .stroke(tone.secondary.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.5, 5]))
            Circle().fill(.white).frame(width: 7, height: 7).position(start)
            Circle().strokeBorder(.white, lineWidth: 2).frame(width: 9, height: 9).background(Look.navy, in: .circle).position(finish)
            Image(systemName: "airplane")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 3)
                .position(x: width / 2, y: peak)
        }
    }
}
