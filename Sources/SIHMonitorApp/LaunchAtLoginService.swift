import Foundation
import OSLog
import ServiceManagement

enum LaunchAtLoginStatus: Equatable {
    case enabled
    case disabled
    case requiresApproval
    case unavailable(String)

    var isEnabled: Bool {
        switch self {
        case .enabled, .requiresApproval: true
        case .disabled, .unavailable: false
        }
    }

    var helperText: String? {
        switch self {
        case .enabled:
            nil
        case .disabled:
            nil
        case .requiresApproval:
            "Approve SIH Monitor in System Settings → General → Login Items."
        case .unavailable(let reason):
            reason
        }
    }
}

struct LaunchAtLoginService {
    private static let logger = Logger(subsystem: "com.ayush.SIHMonitor", category: "loginItem")

    private var isBundledApp: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    func currentStatus() -> LaunchAtLoginStatus {
        guard isBundledApp else {
            return .unavailable("Available when running from SIH Monitor.app.")
        }
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .notRegistered:
            return .disabled
        case .requiresApproval:
            return .requiresApproval
        case .notFound:
            return .unavailable("App bundle registration not found.")
        @unknown default:
            return .disabled
        }
    }

    func setEnabled(_ enabled: Bool) -> LaunchAtLoginStatus {
        guard isBundledApp else {
            return .unavailable("Available when running from SIH Monitor.app.")
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Self.logger.error("Launch at login update failed: \(error.localizedDescription, privacy: .public)")
            return .unavailable("Could not update login item: \(error.localizedDescription)")
        }
        return currentStatus()
    }
}
