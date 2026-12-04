import AppKit
import Foundation
import OSLog
import SIHMonitorCore
@preconcurrency import UserNotifications

@MainActor
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    private static let logger = Logger(subsystem: "com.ayush.SIHMonitor", category: "notifications")
    private var isBundledApp: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    func configure() {
        guard isBundledApp else {
            Self.logger.notice("Skipping UNUserNotificationCenter setup outside .app bundle")
            return
        }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        Task {
            await refreshAuthorizationStatus()
        }
    }

    func requestPermissionIfNeeded() async -> Bool {
        guard isBundledApp else { return false }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus

        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                await refreshAuthorizationStatus()
                return granted
            } catch {
                Self.logger.error("Notification permission request failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    func refreshAuthorizationStatus() async {
        guard isBundledApp else { return }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    func sendChangeNotification(events: [ChangeEvent]) async {
        guard isBundledApp, !events.isEmpty else { return }
        let granted = await requestPermissionIfNeeded()
        guard granted else { return }

        let content = UNMutableNotificationContent()
        let isPriority = events.contains(where: \.matchesPriorityKeyword)
        let matchedTerms = Array(Set(events.flatMap(\.matchedTerms))).sorted()

        if events.count == 1, let first = events.first {
            if !matchedTerms.isEmpty {
                content.title = "SIH Team / PS Match Found!"
            } else {
                content.title = isPriority ? "SIH Result / Priority Update" : "SIH Website Updated"
            }
            content.subtitle = first.targetName
            content.body = ([first.summary] + first.details.prefix(2)).joined(separator: "\n")
            content.userInfo = ["url": first.urlString]
        } else {
            if !matchedTerms.isEmpty {
                content.title = "SIH Team / PS Match Found! (\(events.count) updates)"
            } else {
                content.title = isPriority ? "SIH Priority Updates Detected (\(events.count))" : "SIH Website Updated (\(events.count) changes)"
            }
            content.body = events.prefix(3).map { "• \($0.summary)" }.joined(separator: "\n")
            content.userInfo = ["url": events.first?.urlString ?? "https://www.sih.gov.in/"]
        }

        content.sound = .default
        if isPriority {
            content.interruptionLevel = .timeSensitive
        }

        let request = UNNotificationRequest(
            identifier: "sih-change-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )

        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            Self.logger.error("Failed to post notification: \(error.localizedDescription, privacy: .public)")
        }
    }

    func sendTestNotification() async -> String? {
        guard isBundledApp else {
            return "Run from the packaged SIH Monitor.app bundle to test macOS notifications."
        }
        let granted = await requestPermissionIfNeeded()
        guard granted else {
            return "Notifications are disabled in macOS System Settings for SIH Monitor."
        }

        let content = UNMutableNotificationContent()
        content.title = "SIH Monitor Test Alert"
        content.body = "You will be notified immediately when sih.gov.in updates or publishes results."
        content.sound = .default
        content.userInfo = ["url": "https://www.sih.gov.in/"]

        let request = UNNotificationRequest(
            identifier: "sih-test-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        do {
            try await UNUserNotificationCenter.current().add(request)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let urlString = response.notification.request.content.userInfo["url"] as? String
        await MainActor.run {
            guard let urlString, let url = URL(string: urlString) else { return }
            NSWorkspace.shared.open(url)
        }
    }
}
