import SwiftUI

/// Liquid Glass where the system has it, and a sensible equivalent where it
/// doesn't.
///
/// The app deploys to iOS 18, so it can't call the iOS 26 glass APIs directly.
/// Keeping the availability checks here means the screens read as intent —
/// "this is the primary action" — rather than being peppered with version
/// checks, and the fallback is decided once instead of per call site.
public extension View {
    /// The main call to action on a screen.
    ///
    /// Glass belongs to controls floating above content, which is exactly what
    /// a primary button is; content itself is deliberately left alone.
    @ViewBuilder
    func primaryActionStyle(tint: Color) -> some View {
        if #available(iOS 26, macOS 26, *) {
            buttonStyle(.glassProminent).tint(tint)
        } else {
            buttonStyle(.borderedProminent).tint(tint)
        }
    }

    /// Hides the system's tab bar: a module's sections are in a floating pill
    /// instead (`ModuleTabView`). A Mac window has none to hide.
    @ViewBuilder
    func hidesTabBar() -> some View {
        #if os(iOS)
        toolbar(.hidden, for: .tabBar)
        #else
        self
        #endif
    }

    /// No bar of its own over the page, above something fixed under it.
    @ViewBuilder
    func hidesNavigationBarBackground() -> some View {
        #if os(iOS)
        if #available(iOS 26, *) {
            toolbarBackgroundVisibility(.hidden, for: .navigationBar).scrollEdgeEffectHidden(true, for: .top)
        } else {
            toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        }
        #else
        self
        #endif
    }

    /// Keeps the last row of this screen, and of every screen pushed over it,
    /// clear of something floating at the bottom. It's set on the navigation
    /// controller: a `safeAreaInset` or `safeAreaPadding` around a
    /// `NavigationStack` never reached the lists inside, and their last line
    /// stayed under the section pill.
    ///
    /// When `returns` goes up, whatever was pushed over this screen is popped.
    @ViewBuilder
    func navigationBottomRoom(_ height: CGFloat, returns: Int = 0) -> some View {
        #if os(iOS)
        background(NavigationBottomRoom(height: height, returns: returns).accessibilityHidden(true))
        #else
        self
        #endif
    }

    /// Whether the keyboard is on screen. Never on a Mac.
    @ViewBuilder
    func tracksKeyboard(_ isShown: Binding<Bool>) -> some View {
        #if os(iOS)
        onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isShown.wrappedValue = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isShown.wrappedValue = false }
        #else
        self
        #endif
    }
}

#if os(iOS)
private struct NavigationBottomRoom: UIViewControllerRepresentable {
    let height: CGFloat
    let returns: Int

    func makeUIViewController(context: Context) -> Probe { Probe() }

    func updateUIViewController(_ probe: Probe, context: Context) {
        probe.height = height
        probe.apply()
        probe.goBack(returns)
    }

    final class Probe: UIViewController {
        var height: CGFloat = 0
        private var returns: Int?
        private var keyboardRoom: CGFloat?

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(keyboardShows(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
            center.addObserver(self, selector: #selector(typed), name: UITextField.textDidChangeNotification, object: nil)
            center.addObserver(self, selector: #selector(typed), name: UITextView.textDidChangeNotification, object: nil)
            center.addObserver(self, selector: #selector(keyboardHides(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
        }

        // With any room of its own a screen's list never learnt the keyboard was
        // there, and a field low in it was typed in behind the keyboard. So while
        // it's up the room is the keyboard's, and the field is brought over it.
        @objc private func keyboardShows(_ note: Notification) {
            guard height > 0, let navigation = navigationController, let window = navigation.view.window,
                  let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            else { return }
            let keyboard = navigation.view.convert(window.convert(frame, from: window.screen.coordinateSpace), from: window)
            let covered = navigation.view.bounds.maxY - navigation.view.safeAreaInsets.bottom
                + navigation.additionalSafeAreaInsets.bottom - keyboard.minY
            keyboardRoom = max(covered, 0)
            apply()
            showField()
        }

        /// A to-do added from the line a day ends in pushed that line down
        /// behind the keyboard again.
        @objc private func typed() {
            if keyboardRoom != nil { showField() }
        }

        private func showField() {
            Task { [weak self] in
                // The list lays itself out for the new room, or row, first.
                try? await Task.sleep(for: .seconds(0.05))
                guard let view = self?.navigationController?.topViewController?.view else { return }
                view.layoutIfNeeded()
                view.showFirstResponder()
            }
        }

        @objc private func keyboardHides(_ note: Notification) {
            keyboardRoom = nil
            apply()
        }

        // It has no navigation controller yet when it's first updated.
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            apply()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        func goBack(_ count: Int) {
            defer { returns = count }
            guard let returns, count > returns else { return }
            navigationController?.popToRootViewController(animated: !UIAccessibility.isReduceMotionEnabled)
        }

        func apply() {
            let room = height > 0 ? keyboardRoom ?? height : 0
            guard let navigation = navigationController, navigation.additionalSafeAreaInsets.bottom != room else { return }
            navigation.additionalSafeAreaInsets.bottom = room
        }
    }
}

private extension UIView {
    var firstResponder: UIView? {
        if isFirstResponder { return self }
        for view in subviews { if let found = view.firstResponder { return found } }
        return nil
    }

    /// Scrolls the field being typed in to where it can be seen.
    func showFirstResponder() {
        guard let field = firstResponder else { return }
        var ancestor = field.superview
        while let view = ancestor {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.width, !(view is UITextView) {
                let rect = scroll.convert(field.bounds, from: field).insetBy(dx: 0, dy: -16)
                scroll.scrollRectToVisible(rect, animated: !UIAccessibility.isReduceMotionEnabled)
                return
            }
            ancestor = view.superview
        }
    }
}
#endif
