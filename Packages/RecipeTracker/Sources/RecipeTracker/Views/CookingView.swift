import Core
import CoreData
import SwiftUI

/// Cooking: what to take out first, then one line at a time, large enough to
/// read from the stove, with the screen kept on and the timers at the top.
struct CookingView: View {
    @ObservedObject var recipe: SharedRecipe
    @ObservedObject var way: SharedRecipeWay

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.recipesPersistentContainer) private var container
    @Environment(\.moduleLayout) private var layout
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position: CookPosition
    /// On the Gather page, and not at a line.
    @State private var isGathering: Bool

    private var timers: CookTimers { .shared }
    private var ticks: GatherTicks { .shared }

    /// - Parameter startLine: the line to open on, from a time tapped on the
    ///   recipe's page or a timer's notification. Nil carries on from where
    ///   this way was left, or starts with what to take out.
    init(recipe: SharedRecipe, way: SharedRecipeWay, startLine: Int?) {
        self.recipe = recipe
        self.way = way
        let plan = CookPlan(way.parsed)
        let left = CookProgress.shared.position(way: way.uri, in: plan)
        let start = startLine.flatMap(plan.step(forLine:))
        var position = left ?? CookPosition()
        if let start { position.go(to: start, in: plan) }
        _position = State(initialValue: position)
        let opening = CookOpening(
            list: way.gathered,
            isAtALine: left != nil || start != nil,
            hasTimer: CookTimers.shared.timers.contains { CookTimerPlace($0.place)?.way == way.uri }
        )
        _isGathering = State(initialValue: opening == .gather)
    }

    var body: some View {
        Group {
            if recipe.isGone || way.isGone {
                // A partner deleted it mid-cook. Saying so beats a blank screen.
                ContentUnavailableView {
                    Label("This recipe was deleted", systemImage: "trash")
                } actions: {
                    Button("Close") { dismiss() }
                }
            } else {
                let plan = CookPlan(way.parsed)
                if plan.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing to cook from yet", systemImage: "book.closed")
                    } actions: {
                        Button("Close") { dismiss() }
                    }
                } else if isGathering {
                    gather(plan)
                } else {
                    lines(plan)
                }
            }
        }
        .keepsScreenOn()
        .modifier(CookingSheetSize(layout: layout))
        // With the app in front and the phone in a pocket: the notification
        // makes the sound, or `TimerBell` does, and this is the buzz.
        .sensoryFeedback(.warning, trigger: TimerBell.shared.rings)
        .interactiveDismissDisabled()
    }

    // MARK: - Gather

    private func gather(_ plan: CookPlan) -> some View {
        let list = way.gathered
        let ticked = ticks.ticked(way: way.uri)
        return CookingScaffold(name: recipe.displayName, close: { dismiss() }) {
            VStack(spacing: 14) {
                GatherHeader(gathered: list.count(tickedIn: ticked), total: list.items.count)
                // Back here for the cream while the onions fry.
                ForEach(timers.timers) { timer in
                    RunningTimerRow(timer: timer, recipeURI: recipe.uri) { go(to: timer, in: plan) }
                }
            }
        } page: {
            GatherPage(
                list: list,
                ticked: ticked,
                canStartOver: list.count(tickedIn: ticked) > 0 || !position.isUntouched,
                toggle: { item in
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { ticks.toggle(item, way: way.uri) }
                },
                change: canEdit(recipe, in: container) ? { correct($0) } : nil,
                startOver: startOver
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        } foot: {
            // Whatever is ticked: the list is a help, not a gate.
            CookingMainButton(title: position.isUntouched ? "Start Cooking" : "Keep Cooking", symbol: "arrow.right", action: startCooking)
                .keyboardShortcut(.defaultAction)
                // Right is forward here as it is from line to line.
                .background {
                    Button("Start Cooking", action: startCooking)
                        .keyboardShortcut(.rightArrow, modifiers: [])
                        .opacity(0)
                        .accessibilityHidden(true)
                }
        }
        .accessibilityElement(children: .contain)
        .sensoryFeedback(.selection, trigger: ticked)
        // Changes to the list are saved once, on the way out of it: each save is
        // an upload and may alert the partner, and the first time through a
        // recipe there can be five things to take off.
        .onDisappear(perform: saveCorrections)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { saveCorrections() }
        }
    }

    private func correct(_ edit: (inout RecipeCorrections) -> Void) {
        var corrections = way.corrections
        edit(&corrections)
        way.update(note: way.note, corrections: corrections)
    }

    private func saveCorrections() {
        guard !recipe.isGone, !way.isGone else { return }
        try? context.saveIfNeeded()
    }

    private func startCooking() {
        // Remembered from the first line on, so closing there and coming back
        // isn't Gather again.
        CookProgress.shared.save(position, way: way.uri, in: CookPlan(way.parsed))
        isGathering = false
    }

    private func goToGather() {
        isGathering = true
        // Not a line turned: closed here, it opens here.
        if position.isUntouched { CookProgress.shared.clear(way: way.uri) }
    }

    private func startOver() {
        way.forgetCookOnThisDevice()
        timers.clearFinished(forRecipe: recipe.uri)
        position = CookPosition()
    }

    // MARK: - One line

    private func lines(_ plan: CookPlan) -> some View {
        // The note can get shorter under it, from a partner's edit.
        let step = plan.steps[min(max(position.step, 0), plan.steps.count - 1)]
        let here = lineTimers(step.line)
        let main = here.first { $0.timer != nil } ?? here.first
        let others = timers.timers.filter { $0.id != main?.timer?.id }
        let toGather: (() -> Void)? = way.gathered.hasPage ? { goToGather() } : nil

        return CookingScaffold(name: recipe.displayName, close: { dismiss() }) {
            VStack(spacing: 14) {
                if plan.parts.count > 1 {
                    PartSwitcher(plan: plan, current: step.part, gather: toGather) { part in
                        move { $0.go(toPart: part, in: plan) }
                    }
                }
                ForEach(others) { timer in
                    RunningTimerRow(timer: timer, recipeURI: recipe.uri) { go(to: timer, in: plan) }
                }
                if let main {
                    TimerBlock(text: main.text, time: main.time, timer: main.timer) {
                        timers.start(line: step.line, mark: main.mark, way: way, of: recipe)
                    }
                }
            }
        } page: {
            VStack(alignment: .leading, spacing: 18) {
                if let subheading = step.subheading {
                    Text(verbatim: subheading)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(RecipeColors.accentText)
                }
                CookingLine(
                    line: step.line,
                    plainTimes: Set([main?.mark].compactMap { $0 } + here.filter { $0.timer != nil }.map(\.mark))
                ) { mark in
                    timers.start(line: step.line, mark: mark, way: way, of: recipe)
                }
                if let timer = main?.timer, !timer.isFinished(),
                   let part = plan.meanwhile(at: step.id, finished: position.finishedParts(in: plan)) {
                    MeanwhileButton(part: part, words: CookPlan.whileIt(step.line.text)) {
                        move { $0.go(toPart: part.id, in: plan) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // A new line starts at the top of the page, however far the last
            // one was scrolled.
            .id(step.id)
        } foot: {
            HStack(spacing: 10) {
                backButton(plan)
                if position.isLast(in: plan) {
                    CookingMainButton(title: "Done", symbol: "checkmark", action: finish)
                        .keyboardShortcut(.defaultAction)
                } else {
                    CookingMainButton(title: "Next", symbol: "arrow.right") { move { $0.next(in: plan) } }
                        .keyboardShortcut(.rightArrow, modifiers: [])
                        // One button takes one shortcut, and Space is the other
                        // key under a floury thumb.
                        .background {
                            Button("Next") { move { $0.next(in: plan) } }
                                .keyboardShortcut(.space, modifiers: [])
                                .opacity(0)
                                .accessibilityHidden(true)
                        }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .onAppear {
            // Opened at a time further down: closing it without turning a line
            // and coming back would otherwise start at the top again, with that
            // line's timer running.
            if position.step > 0 { CookProgress.shared.save(position, way: way.uri, in: plan) }
        }
    }

    private func backButton(_ plan: CookPlan) -> some View {
        let isFirst = position.isFirst(in: plan)
        // Before the first line is what to take out, when there's anything.
        let leadsToGather = isFirst && way.gathered.hasPage
        let isEnd = isFirst && !leadsToGather
        return Button {
            if leadsToGather { goToGather() } else { move { $0.back(in: plan) } }
        } label: {
            Image(systemName: "chevron.left")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 64, height: 64)
                .background(RecipeColors.quiet, in: Circle())
                .contentShape(Circle())
                .opacity(isEnd ? 0.4 : 1)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.leftArrow, modifiers: [])
        .disabled(isEnd)
        .accessibilityLabel(leadsToGather ? "Back to Gather" : "Back a Line")
    }

    // MARK: - Timers

    private struct LineTimer {
        let mark: Int
        let text: String
        let time: RecipeTime
        let timer: CookTimer?
    }

    private func lineTimers(_ line: RecipeLine) -> [LineTimer] {
        line.times.enumerated().map { mark, found in
            LineTimer(
                mark: mark, text: found.text, time: found.time,
                timer: timers.timer(at: CookTimers.place(line: line, mark: mark, way: way), lineText: line.text)
            )
        }
    }

    private func go(to timer: CookTimer, in plan: CookPlan) {
        guard let place = CookTimerPlace(timer.place), place.way == way.uri, let step = plan.step(forLine: place.line) else { return }
        isGathering = false
        move { $0.go(to: step, in: plan) }
    }

    // MARK: - Moving and finishing

    private func move(_ change: (inout CookPosition) -> Void) {
        change(&position)
        CookProgress.shared.save(position, way: way.uri, in: CookPlan(way.parsed))
    }

    private func finish() {
        // Someone who can only view the cookbook can cook from it, but not
        // write in it.
        if canEdit(recipe, in: container) {
            recipe.recordCook()
            try? context.saveIfNeeded()
        }
        way.forgetCookOnThisDevice()
        timers.clearFinished(forRecipe: recipe.uri)
        dismiss()
    }
}

/// A Mac sheet takes its content's smallest size, which for this is a postcard.
private struct CookingSheetSize: ViewModifier {
    let layout: ModuleLayout

    func body(content: Content) -> some View {
        if layout == .sidebar {
            content.frame(minWidth: 520, idealWidth: 620, minHeight: 560, idealHeight: 720)
        } else {
            content
        }
    }
}

/// The line itself, as large as its length allows.
private struct CookingLine: View {
    let line: RecipeLine
    let plainTimes: Set<Int>
    let start: (Int) -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1

    /// Points, before Dynamic Type. A long sentence at the size of "Salt" ran
    /// off the bottom of the screen.
    static func size(length: Int) -> CGFloat {
        switch length {
        case ..<60: 44
        case ..<120: 36
        case ..<220: 30
        default: 26
        }
    }

    var body: some View {
        // The largest text sizes double it, and then "refrigerate" alone is
        // wider than the phone.
        let size = min(Self.size(length: line.text.count) * scale, 62)
        RecipeLineView(
            line: line,
            style: RecipeLineStyle(
                font: .system(size: size, weight: .bold),
                amount: .system(size: size, weight: .bold),
                space: size * 0.24,
                lineSpacing: size * 0.06,
                showsNightChip: false
            ),
            plainTimes: plainTimes,
            startTimer: start
        )
        .tracking(-size * 0.02)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Pan, Bowl, Final: which part is being cooked, and the way over to another,
/// or back to what had to be taken out.
private struct PartSwitcher: View {
    let plan: CookPlan
    let current: Int
    /// Nil when the note gives nothing to take out.
    let gather: (() -> Void)?
    let select: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            if let gather {
                // Only its icon: the parts' names need the room, and a fourth
                // word beside Pan, Bowl and Final cut them short. Ahead of the
                // row that scrolls, so it's there from the fifth part too.
                Button(action: gather) {
                    Image(systemName: "checklist")
                        .font(.body.weight(.semibold))
                        .frame(width: 44)
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Gather")
                .accessibilityLabel("Gather")
            }
            // Equal thirds when they fit, a row to swipe along when they don't.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 2) {
                    ForEach(plan.parts) { button($0, fills: true) }
                }
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: 2) {
                            ForEach(plan.parts) { button($0, fills: false).id($0.id) }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: current, initial: true) { proxy.scrollTo(current, anchor: .center) }
                }
            }
        }
        .padding(4)
        .background(.black.opacity(0.24), in: Capsule())
        .clipShape(Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Where")
    }

    private func button(_ part: CookPlan.Part, fills: Bool) -> some View {
        let isOn = part.id == current
        return Button { select(part.id) } label: {
            HStack(spacing: 7) {
                if let place = part.place {
                    RecipeGlyphView(RecipeGlyph(place), size: 22)
                }
                Text(verbatim: part.title)
                    .lineLimit(1)
                    .frame(maxWidth: fills ? nil : 180)
                    .fixedSize(horizontal: fills, vertical: false)
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(isOn ? AnyShapeStyle(RecipeColors.onWhite) : AnyShapeStyle(.white))
            .padding(.horizontal, 12)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 44)
            .background(isOn ? .white : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(part.goesInto.map { "\(part.title), goes into \($0)" } ?? part.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// "Bowl, while it simmers": something to get on with.
private struct MeanwhileButton: View {
    let part: CookPlan.Part
    let words: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(RecipeColors.cookingPage)
                    Circle().strokeBorder(RecipeColors.branch, lineWidth: 2.5)
                    RecipeGlyphView(fixed: RecipeGlyph(part.place), size: 24).foregroundStyle(RecipeColors.mark)
                }
                .frame(width: 40, height: 40)
                (Text(verbatim: part.title).fontWeight(.bold) + Text(verbatim: ", \(words)"))
                    .font(.title3)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(RecipeColors.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RecipeColors.cookingCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - The clock

/// The line's timer, as large as the red block: waiting to be started, going,
/// paused, or up.
private struct TimerBlock: View {
    let text: String
    let time: RecipeTime
    let timer: CookTimer?
    let start: () -> Void

    @Environment(\.verticalSizeClass) private var verticalSize

    var body: some View {
        if let timer {
            TimelineView(.periodic(from: timer.startedAt, by: 1)) { context in
                face(CookTimerFace(timer, asOf: context.date))
            }
        } else {
            face(CookTimerFace(waiting: time))
        }
    }

    private func face(_ face: CookTimerFace) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                // Tightened figures are drawn past the edge of their own text,
                // and the last one lost a sliver: a thin space gives it room.
                Text(face.clock + "\u{2009}")
                    .font(.system(size: verticalSize == .compact ? 64 : 124, weight: .bold))
                    .monospacedDigit()
                    .tracking(verticalSize == .compact ? -2 : -5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.35)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(face.spoken)
                    .accessibilityAddTraits(.updatesFrequently)
                controls(face.state)
            }
            .frame(minHeight: 116)
            VStack(spacing: 4) {
                CookingBar(progress: face.progress, tick: face.tick)
                captions(face)
            }
        }
    }

    private func captions(_ face: CookTimerFace) -> some View {
        TimerCaptions(tick: face.tick ?? 1) {
            Text(face.caption)
            Text(face.state == .finished ? "" : face.tickLabel ?? "")
            Text(face.state == .finished ? "" : face.longest)
        }
        .font(.title3.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func controls(_ state: CookTimerFace.State) -> some View {
        switch state {
        case .waiting:
            button("play.fill", "Start \(time.spokenDuration) timer", action: start)
        case .running:
            VStack(spacing: 8) {
                button("pause.fill", "Pause the Timer") { change { CookTimers.shared.pause($0) } }
                stop
            }
        case .paused:
            VStack(spacing: 8) {
                button("play.fill", "Resume the Timer") { change { CookTimers.shared.resume($0) } }
                stop
            }
        case .finished:
            button("checkmark", "Dismiss the Timer") { change { CookTimers.shared.stop($0) } }
        }
    }

    private var stop: some View {
        Button { change { CookTimers.shared.stop($0) } } label: {
            Text("Stop")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(.black.opacity(0.24), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop the Timer")
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .bold))
                .frame(width: 64, height: 64)
                .background(.black.opacity(0.24), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func change(_ act: (UUID) -> Void) {
        if let timer { act(timer.id) }
    }
}

/// The words under the bar: what it's counting to at one end, how long it is at
/// the other, and the first ring's figure under its tick — or as near as it can
/// get without running into the end one, as "6" and "7 mins" did.
private struct TimerCaptions: Layout {
    let tick: Double
    private static let gap: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 300, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let end = subviews[2].sizeThatFits(.unspecified)
        subviews[2].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: ProposedViewSize(end))
        let label = subviews[1].sizeThatFits(.unspecified)
        var limit = bounds.maxX - (end.width > 0 ? end.width + Self.gap : 0)
        if label.width > 0 {
            let x = min(bounds.minX + bounds.width * tick, limit - label.width / 2)
            subviews[1].place(at: CGPoint(x: x, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(label))
            limit = x - label.width / 2 - Self.gap
        } else {
            subviews[1].place(at: bounds.origin, proposal: .zero)
        }
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
            proposal: ProposedViewSize(width: max(limit - bounds.minX, 0), height: bounds.height)
        )
    }
}

/// A timer from another line, kept in sight: the time, what it's for, and a way
/// back to it.
private struct RunningTimerRow: View {
    let timer: CookTimer
    /// The recipe on screen: another one's timer says whose it is.
    let recipeURI: String
    let open: () -> Void

    private var isHere: Bool { timer.recipeURI == recipeURI }

    var body: some View {
        TimelineView(.periodic(from: timer.startedAt, by: 1)) { context in
            let face = CookTimerFace(timer, asOf: context.date)
            HStack(spacing: 4) {
                Button(action: open) {
                    HStack(spacing: 10) {
                        Text(face.state == .finished ? "Up" : face.clock)
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                            .fixedSize()
                        Text(verbatim: isHere ? timer.lineText : timer.recipeName)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // Not `disabled`, which greyed out the time itself.
                .allowsHitTesting(isHere)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(face.spoken). \(isHere ? timer.lineText : timer.recipeName)")
                .accessibilityHint(isHere ? "Goes to its line" : "")
                .accessibilityAddTraits(isHere ? [.isButton, .updatesFrequently] : .updatesFrequently)
                switch face.state {
                case .finished:
                    button("checkmark", "Dismiss the Timer") { CookTimers.shared.stop(timer.id) }
                case .paused:
                    button("play.fill", "Resume the Timer") { CookTimers.shared.resume(timer.id) }
                    button("xmark", "Stop the Timer") { CookTimers.shared.stop(timer.id) }
                default:
                    button("pause.fill", "Pause the Timer") { CookTimers.shared.pause(timer.id) }
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .background(.black.opacity(face.state == .finished ? 0.45 : 0.24), in: Capsule())
        }
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.bold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
