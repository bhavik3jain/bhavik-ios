import Foundation
#if os(iOS)
import UIKit
#endif

public extension SharedChangeNotifications {
    /// This app's page in the system's settings, where notifications that were
    /// refused are turned back on: nothing in the app can do it.
    @MainActor
    static var systemSettingsURL: URL? {
        #if os(iOS)
        URL(string: UIApplication.openNotificationSettingsURLString)
        #else
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        #endif
    }
}
