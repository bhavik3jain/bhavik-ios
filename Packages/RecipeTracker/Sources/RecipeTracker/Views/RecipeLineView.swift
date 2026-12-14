import Core
import SwiftUI

/// How a line's words are set: on the recipe's page, or read across a kitchen.
struct RecipeLineStyle {
    var font: Font = .body
    var amount: Font = .body.weight(.semibold)
    /// The width of a space, for a font whose size is already worked out. Nil
    /// for body text's, which grows with Dynamic Type.
    var space: CGFloat?
    var lineSpacing: CGFloat = 4
    /// The page's own. The Mac's body text is 13 points, which is for reading a
    /// window from a chair, and this is read from the counter beside it.
    static func page(_ layout: ModuleLayout) -> Self {
        layout == .sidebar ? Self(font: .system(size: 16), amount: .system(size: 16, weight: .semibold)) : Self()
    }

    /// Cooking mode says these words large enough without a chip round them.
    var showsNightChip = true
}

/// One line of a note, exactly as typed, with its amounts in bold and its
/// times as buttons.
struct RecipeLineView: View {
    let line: RecipeLine
    var style = RecipeLineStyle()
    /// Which of the line's times are shown as plain words: cooking mode already
    /// has that one's clock on screen.
    var plainTimes: Set<Int> = []
    /// Starts a timer. Nil where nothing can be started, in the editor.
    var startTimer: ((Int) -> Void)?

    var body: some View {
        if RecipeLineToken.needsTokens(line) {
            flow
        } else {
            Text(attributed)
                .font(style.font)
                .lineSpacing(style.lineSpacing)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var attributed: AttributedString {
        line.segments.reduce(into: AttributedString()) { text, segment in
            var piece = AttributedString(segment.text)
            if segment.mark != nil { piece.font = style.amount }
            text += piece
        }
    }

    private var flow: some View {
        let tokens = RecipeLineToken.tokens(of: line)
        // VoiceOver gets the line once, whole, from its first word. Word by
        // word it read "Lid", "on", "leave", "for".
        let spoken = tokens.first { if case .word = $0.kind { true } else { false } }?.id
        return ScaledSpace(fixed: style.space) { space in
            RecipeFlowLayout(wordSpacing: space, lineSpacing: style.lineSpacing) {
                ForEach(tokens) { token in
                    piece(token, isSpoken: token.id == spoken)
                        .layoutValue(key: RecipeFlowLayout.SpaceBefore.self, value: token.hasSpaceBefore)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func piece(_ token: RecipeLineToken, isSpoken: Bool) -> some View {
        switch token.kind {
        case .word(let isAmount):
            let word = Text(verbatim: token.text).font(isAmount ? style.amount : style.font)
            if isSpoken {
                word
                    .accessibilityLabel(line.text)
                    // Ahead of its own chip, which is taller and so higher.
                    .accessibilitySortPriority(1)
            } else {
                word.accessibilityHidden(true)
            }
        case .time(let time, let mark):
            if plainTimes.contains(mark) {
                Text(verbatim: token.text)
                    .font(style.font)
                    .accessibilityHidden(isSpokenElsewhere)
            } else {
                TimerChip(text: token.text, time: time, font: style.amount, start: startTimer.map { start in { start(mark) } })
            }
        case .nightBefore:
            if style.showsNightChip {
                NightChip(text: token.text, font: style.amount)
                    .accessibilityHidden(isSpokenElsewhere)
            } else {
                Text(verbatim: token.text)
                    .font(style.amount)
                    .accessibilityHidden(isSpokenElsewhere)
            }
        case .transfer(let transfer):
            TransferMark(transfer: transfer)
        }
    }

    /// Whether some word of the line speaks for all of it.
    private var isSpokenElsewhere: Bool {
        RecipeLineToken.tokens(of: line).contains { if case .word = $0.kind { true } else { false } }
    }
}

/// A space as wide as the one in the text around it.
private struct ScaledSpace<Content: View>: View {
    let fixed: CGFloat?
    @ViewBuilder let content: (CGFloat) -> Content
    @ScaledMetric(relativeTo: .body) private var bodySpace: CGFloat = 3.9

    var body: some View { content(fixed ?? bodySpace) }
}

/// A time in a line, to tap.
struct TimerChip: View {
    let text: String
    let time: RecipeTime
    var font: Font = .body.weight(.semibold)
    let start: (() -> Void)?

    var body: some View {
        if let start {
            Button(action: start) { label }
                .buttonStyle(.plain)
                .accessibilityLabel("Start \(time.spokenDuration) timer")
        } else {
            label.accessibilityElement(children: .ignore).accessibilityLabel("\(time.spokenDuration) timer")
        }
    }

    private var label: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Image(systemName: "stopwatch")
                .font(font)
                .imageScale(.small)
            Text(verbatim: text)
        }
        .font(font)
        .foregroundStyle(RecipeColors.accentText)
        .padding(.vertical, 1)
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .background(RecipeColors.tint, in: Capsule())
        // The pill is as tall as a line of text; the finger needs 44 points.
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .padding(.vertical, -9)
    }
}

/// "Overnight": not something to time, something to have started.
private struct NightChip: View {
    let text: String
    let font: Font

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Image(systemName: "moon.fill")
                .font(font)
                .imageScale(.small)
                .accessibilityHidden(true)
            Text(verbatim: text)
        }
        .font(font)
        .foregroundStyle(RecipeColors.nightText)
        .padding(.vertical, 1)
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .background(RecipeColors.night, in: Capsule())
    }
}

/// The bowl going into the pan, after the line that says so.
private struct TransferMark: View {
    let transfer: RecipeTransfer

    var body: some View {
        HStack(spacing: 3) {
            RecipeGlyphView(RecipeGlyph(transfer.from), size: 16, weight: 2.1)
            Image(systemName: "arrow.right")
                .font(.caption2.weight(.bold))
                .imageScale(.small)
            RecipeGlyphView(RecipeGlyph(transfer.to), size: 16, weight: 2.1)
        }
        .foregroundStyle(RecipeColors.accentText)
        .padding(.vertical, 2)
        .padding(.horizontal, 7)
        .background(RecipeColors.tint, in: Capsule())
        .alignmentGuide(.firstTextBaseline) { $0.height * 0.74 }
        .accessibilityHidden(true)
    }
}
