import SwiftUI

extension View {
    /// Keeps `today` right while a screen stays open: at midnight, on coming
    /// back to the app, and after a flight. Without it yesterday stayed
    /// "Today" for as long as the app was left running.
    func keepsCurrent(_ today: Binding<TodoDay>) -> some View {
        modifier(TodayWatch(today: today))
    }
}

private struct TodayWatch: ViewModifier {
    @Binding var today: TodoDay
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            // Neither is promised on the main thread.
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in update() }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).receive(on: DispatchQueue.main)) { _ in update() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { update() }
            }
            .onAppear(perform: update)
    }

    private func update() {
        let now = TodoDay(.now)
        if today != now { today = now }
    }
}
