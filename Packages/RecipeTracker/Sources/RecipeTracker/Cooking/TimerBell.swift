import Core
import Foundation
import Observation

/// Rings with the app in front. The notification does it when it can —
/// Core lets a timer's through even with Recipes on screen — so this one only
/// makes a sound when notifications are off or silent, or had no room for the
/// ring, and counts it either way, for cooking mode to buzz on.
///
/// Not a view's job: a timer rings just the same on the list, the editor and
/// a cooking screen that has been closed.
@MainActor
@Observable
final class TimerBell {
    static let shared = TimerBell()

    /// How many rings have gone by with the app running.
    private(set) var rings = 0

    @ObservationIgnored private var waiting: Task<Void, Never>?

    /// Waits for the next ring of `CookTimers.shared`. Called whenever its
    /// timers change, so a paused one is never waited for.
    func arm(asOf now: Date = .now) {
        waiting?.cancel()
        guard let next = CookTimers.shared.nextRing(after: now) else { return }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(next.timeIntervalSinceNow, 0)))
            guard !Task.isCancelled else { return }
            await self?.ring(due: next)
        }
    }

    private func ring(due: Date) async {
        if Self.isOnTime(due) {
            rings += 1
            if await !RecipeAlerts.willBeHeard(due) { TimerSound.play() }
        }
        arm()
        RecipeAlerts.refill()
    }

    /// The phone was asleep with the app behind it, and the wait ran out when it
    /// came back: the notification rang at the time, and ringing now would say
    /// a pan is ready that was ready ten minutes ago.
    static func isOnTime(_ due: Date, asOf now: Date = .now) -> Bool {
        now.timeIntervalSince(due) < 3
    }
}
