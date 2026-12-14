import SwiftUI

public extension View {
    /// Keeps the display awake for as long as this view is on screen:
    /// Recipes' cooking mode, read at arm's length with wet hands, where the
    /// phone locking itself between two lines is the whole problem.
    func keepsScreenOn() -> some View {
        modifier(KeepsScreenOn())
    }
}

private struct KeepsScreenOn: ViewModifier {
    @State private var isHolding = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard !isHolding else { return }
                isHolding = true
                ScreenAwake.hold()
            }
            .onDisappear {
                guard isHolding else { return }
                isHolding = false
                ScreenAwake.release()
            }
    }
}

/// Counts the views asking, so one going away can't let the screen sleep
/// under another that still needs it.
@MainActor
enum ScreenAwake {
    private(set) static var holders = 0
    #if os(macOS)
    private static var activity: NSObjectProtocol?
    #endif

    static func hold() {
        holders += 1
        apply()
    }

    static func release() {
        holders = max(holders - 1, 0)
        apply()
    }

    private static func apply() {
        #if os(macOS)
        if holders > 0, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .userInitiated],
                reason: "Cooking mode keeps the screen on"
            )
        } else if holders == 0, let held = activity {
            ProcessInfo.processInfo.endActivity(held)
            activity = nil
        }
        #else
        UIApplication.shared.isIdleTimerDisabled = holders > 0
        #endif
    }
}
