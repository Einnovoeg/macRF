import Foundation
import UserNotifications
import SDRKit

/// Posts macOS notifications for alerts the operator asked to be notified about.
///
/// The in-app alert log never depends on this class. If permission is refused,
/// or macOS will not deliver a notification to this build, the alert still
/// appears in the Alerts screen. The class reports the permission state instead
/// of pretending a notification was shown.
final class AlertNotifier {
    /// Touched only through `isAvailable`: asking for the notification centre
    /// from a process that is not an app bundle raises instead of failing.
    private lazy var center = UNUserNotificationCenter.current()

    /// macOS delivers notifications only to an application bundle. A bare
    /// executable, such as `swift run macRF`, gets the honest message instead of
    /// a crash, and the in-app log still works.
    private var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    private static let unavailable = "Notifications need the app bundle. Open macRF.app to allow them."

    /// Current permission, worded for the interface.
    func status(completion: @escaping (String) -> Void) {
        guard isAvailable else {
            completion(Self.unavailable)
            return
        }
        center.getNotificationSettings { settings in
            let text = Self.describe(settings.authorizationStatus)
            DispatchQueue.main.async { completion(text) }
        }
    }

    /// Asks once, when the operator presses the button. Asking at launch would
    /// be a prompt with no context.
    func request(completion: @escaping (String) -> Void) {
        guard isAvailable else {
            completion(Self.unavailable)
            return
        }
        center.requestAuthorization(options: [.alert, .sound]) { _, error in
            if let error {
                let text = "Notifications are unavailable: \(error.localizedDescription)"
                DispatchQueue.main.async { completion(text) }
                return
            }
            self.center.getNotificationSettings { settings in
                let text = Self.describe(settings.authorizationStatus)
                DispatchQueue.main.async { completion(text) }
            }
        }
    }

    /// Posts one notification. Delivery is macOS's decision; a failure here does
    /// not touch the alert that is already in the in-app log.
    func post(_ event: AlertEvent) {
        guard isAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = event.detail.isEmpty ? event.ruleName : event.detail
        content.sound = .default
        content.threadIdentifier = event.kind.rawValue
        let request = UNNotificationRequest(identifier: event.id.uuidString,
                                           content: content,
                                           trigger: nil)
        center.add(request) { _ in }
    }

    static func describe(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized, .provisional, .ephemeral:
            return "Notifications are allowed."
        case .denied:
            return "Notifications are denied. Turn macRF on in System Settings → Notifications."
        case .notDetermined:
            return "Notifications are not enabled yet."
        @unknown default:
            return "Notification permission could not be read."
        }
    }
}
