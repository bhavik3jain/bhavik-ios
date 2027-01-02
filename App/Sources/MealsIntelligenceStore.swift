import Combine
import Foundation
import MealTracker
import SwiftUI

/// Meals' switch under Settings' Apple Intelligence: on unless the person
/// turned it off. Read at the app root into Meals' `\.mealAdvisorEnabled`; off
/// means nothing is sent to the model, and Suggest Meals goes by its plain
/// rules.
///
/// Synced through iCloud key-value storage and mirrored to UserDefaults,
/// exactly like `TripsIntelligenceStore`.
@MainActor
final class MealsIntelligenceStore: ObservableObject {
    static let shared = MealsIntelligenceStore()

    private static let key = "mealsAppleIntelligenceEnabled"

    @Published private(set) var isEnabled: Bool

    private let defaults = UserDefaults.standard
    private let cloud = NSUbiquitousKeyValueStore.default
    private var observer: (any NSObjectProtocol)?

    private init() {
        // Absent means never touched: on. `bool(forKey:)` would read that as off.
        isEnabled = defaults.object(forKey: Self.key) as? Bool ?? true
        adoptCloudValue()
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloud,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.adoptCloudValue() }
        }
        cloud.synchronize()
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.key)
        cloud.set(enabled, forKey: Self.key)
    }

    /// Mirrored locally but not written back, which would only echo it to
    /// every other device.
    private func adoptCloudValue() {
        guard let incoming = cloud.object(forKey: Self.key) as? Bool, incoming != isEnabled else { return }
        isEnabled = incoming
        defaults.set(incoming, forKey: Self.key)
    }
}

/// What Meals reads from the app root, for the main window and the Mac's
/// Settings window alike: the switch, and the stub in Debug runs.
struct MealsAppEnvironment: ViewModifier {
    @ObservedObject private var store = MealsIntelligenceStore.shared

    func body(content: Content) -> some View {
        content
            .environment(\.mealAdvisorEnabled, store.isEnabled)
            #if DEBUG
            .modifier(MealAdvisorStub())
            #endif
    }
}

#if DEBUG
/// `-MealAdvisorStub YES` swaps in a made-up chooser for the whole app, the
/// way `-TripAdvisorStub YES` swaps Trips'.
private struct MealAdvisorStub: ViewModifier {
    func body(content: Content) -> some View {
        if StubMealAdvisor.isRequested {
            content.environment(\.mealAdvisor, StubMealAdvisor(delay: .seconds(1)))
        } else {
            content
        }
    }
}
#endif
