import SwiftUI

/// A multi-line editor that keeps its hands off what's typed.
///
/// SwiftUI's `TextEditor` can turn autocorrection off but not smart quotes
/// and dashes, which rewrote a recipe's "3-4 mins" and "don't" into
/// characters nobody typed. Here they're off, and so are autocorrection, the
/// spelling underlines and inline prediction: a note full of words no
/// dictionary has is not a page of mistakes.
///
/// It grows with its text from `minHeight` to `maxHeight`, then scrolls
/// inside itself, so the line being typed is always in view.
public struct PlainTextEditor: View {
    @Binding var text: String
    @Binding var goToLine: Int?
    let prompt: String
    let minHeight: CGFloat
    let maxHeight: CGFloat
    let accessibilityLabel: String

    /// - Parameter goToLine: set to a line number, counting from zero, to
    ///   put the insertion point at the end of that line and start typing
    ///   there. Cleared once it has.
    public init(
        text: Binding<String>,
        goToLine: Binding<Int?> = .constant(nil),
        prompt: String,
        minHeight: CGFloat = 120,
        maxHeight: CGFloat = 320,
        accessibilityLabel: String
    ) {
        _text = text
        _goToLine = goToLine
        self.prompt = prompt
        self.minHeight = minHeight
        self.maxHeight = max(minHeight, maxHeight)
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        PlatformPlainTextEditor(text: $text, goToLine: $goToLine, minHeight: minHeight, maxHeight: maxHeight, label: accessibilityLabel)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(prompt)
                        .foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }

    /// Where the end of line `number` is, in the UTF-16 units UIKit and AppKit
    /// count in. The end of the text for a line it doesn't have.
    nonisolated static func endOfLine(_ number: Int, in text: String) -> Int {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.indices.contains(number) else { return text.utf16.count }
        return lines[number].endIndex.utf16Offset(in: text)
    }
}

#if os(macOS)
private struct PlatformPlainTextEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var goToLine: Int?
    let minHeight: CGFloat
    let maxHeight: CGFloat
    let label: String

    /// Hands a scroll it has no use for to the form around it. A plain
    /// `NSScrollView` swallowed the wheel whenever the pointer was over a
    /// note that fits.
    final class PassingScrollView: NSScrollView {
        override func scrollWheel(with event: NSEvent) {
            if let documentView, documentView.frame.height > contentSize.height + 1 {
                super.scrollWheel(with: event)
            } else {
                nextResponder?.scrollWheel(with: event)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> PassingScrollView {
        let textView = NSTextView(usingTextLayoutManager: false)
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = .preferredFont(forTextStyle: .body)
        textView.textColor = .labelColor
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.setAccessibilityLabel(label)
        textView.string = text

        let scroll = PassingScrollView()
        scroll.documentView = textView
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        return scroll
    }

    func updateNSView(_ scroll: PassingScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scroll.documentView as? NSTextView else { return }
        if textView.string != text {
            let selection = textView.selectedRange()
            textView.string = text
            textView.setSelectedRange(NSRange(location: min(selection.location, text.utf16.count), length: 0))
        }
        if let line = goToLine {
            let end = PlainTextEditor.endOfLine(line, in: text)
            Task { @MainActor in
                goToLine = nil
                textView.window?.makeFirstResponder(textView)
                textView.setSelectedRange(NSRange(location: end, length: 0))
                textView.scrollRangeToVisible(NSRange(location: end, length: 0))
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: PassingScrollView, context: Context) -> CGSize? {
        guard let textView = scroll.documentView as? NSTextView, let container = textView.textContainer,
              let manager = textView.layoutManager else { return nil }
        let width = proposal.width.map { $0.isFinite ? max($0, 1) : 400 } ?? 400
        if container.size.width != width { container.size = NSSize(width: width, height: .greatestFiniteMagnitude) }
        manager.ensureLayout(for: container)
        let height = manager.usedRect(for: container).height
        return CGSize(width: width, height: min(max(height.rounded(.up), minHeight), maxHeight))
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PlatformPlainTextEditor
        init(_ parent: PlatformPlainTextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }
    }
}
#else
private struct PlatformPlainTextEditor: UIViewRepresentable {
    @Binding var text: String
    @Binding var goToLine: Int?
    let minHeight: CGFloat
    let maxHeight: CGFloat
    let label: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.textColor = .label
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.autocorrectionType = .no
        textView.spellCheckingType = .no
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.inlinePredictionType = .no
        textView.writingToolsBehavior = .none
        textView.alwaysBounceVertical = false
        textView.accessibilityLabel = label
        textView.text = text
        // Its own text would otherwise hold the form as wide as its longest line.
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.followKeyboard(for: textView)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.parent = self
        if textView.text != text {
            let selection = textView.selectedRange
            textView.text = text
            textView.selectedRange = NSRange(location: min(selection.location, text.utf16.count), length: 0)
            textView.invalidateIntrinsicContentSize()
        }
        if let line = goToLine {
            let end = PlainTextEditor.endOfLine(line, in: text)
            Task { @MainActor in
                goToLine = nil
                textView.becomeFirstResponder()
                textView.selectedRange = NSRange(location: end, length: 0)
                textView.scrollRangeToVisible(NSRange(location: end, length: 0))
                Self.reveal(textView)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView textView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? max($0, 1) : 320 } ?? 320
        let fitting = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: min(max(fitting, minHeight), maxHeight))
    }

    /// Scrolls the form this sits in until the insertion point shows. SwiftUI
    /// does that for its own fields and not for a UIKit one, so a note typed
    /// past the top of the keyboard went on being typed behind it.
    static func reveal(_ textView: UITextView) {
        // Once the form has taken in the new height.
        Task { @MainActor in
            guard textView.isFirstResponder, let end = textView.selectedTextRange?.end else { return }
            let caret = textView.caretRect(for: end)
            guard caret.origin.y.isFinite else { return }
            var ancestor = textView.superview
            while let view = ancestor {
                if let form = view as? UIScrollView {
                    form.scrollRectToVisible(form.convert(caret.insetBy(dx: 0, dy: -16), from: textView), animated: true)
                    return
                }
                ancestor = view.superview
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: PlatformPlainTextEditor
        private weak var textView: UITextView?
        /// Editing has begun and the keyboard is on its way up. Only then is
        /// its arrival worth scrolling for: the system posts the same notice
        /// when a drag moves the form under it, and the form sprang back.
        private var isBeginning = false
        init(_ parent: PlatformPlainTextEditor) { self.parent = parent }

        func followKeyboard(for textView: UITextView) {
            self.textView = textView
            NotificationCenter.default.addObserver(
                self, selector: #selector(keyboardShown), name: UIResponder.keyboardDidShowNotification, object: nil
            )
        }

        @objc private func keyboardShown() {
            guard isBeginning, let textView else { return }
            isBeginning = false
            reveal(textView)
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            isBeginning = true
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            textView.invalidateIntrinsicContentSize()
            reveal(textView)
        }
    }
}
#endif
