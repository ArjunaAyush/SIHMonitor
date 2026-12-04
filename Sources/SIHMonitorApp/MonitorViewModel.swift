import AppKit
import Foundation
import Observation
import OSLog
import SIHMonitorCore

enum PopoverTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case changes = "Changes"
    case settings = "Settings"

    var id: String { rawValue }
}

enum CheckPhase: Equatable {
    case idle
    case checking
    case retrying(attempt: Int, maxAttempts: Int, nextRetryAt: Date, reason: String)
    case failed(String)

    var isBusy: Bool {
        self == .checking
    }
}

@MainActor
@Observable
final class MonitorViewModel {
    private static let logger = Logger(subsystem: "com.ayush.SIHMonitor", category: "viewmodel")

    var state: MonitorPersistedState
    var preferences: MonitorPreferences
    var phase: CheckPhase = .idle
    var selectedTab: PopoverTab = .overview
    var nextCheckAt: Date?
    var bannerNotice: String?
    var launchAtLoginStatus: LaunchAtLoginStatus

    private let persistence: PersistenceStore
    private let service: SIHCheckService
    private let notifications: NotificationManager
    private let launchService: LaunchAtLoginService

    private var schedulerTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    private var hasStarted = false
    private var consecutiveTransientFailures = 0
    private static let retryBackoffDelays: [TimeInterval] = [60, 120, 240]

    init(
        persistence: PersistenceStore = PersistenceStore(),
        service: SIHCheckService = SIHCheckService(),
        notifications: NotificationManager = NotificationManager(),
        launchService: LaunchAtLoginService = LaunchAtLoginService()
    ) {
        self.persistence = persistence
        self.service = service
        self.notifications = notifications
        self.launchService = launchService
        self.state = persistence.loadState()
        self.preferences = persistence.loadPreferences()
        self.launchAtLoginStatus = launchService.currentStatus()
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true

        notifications.configure()
        if preferences.notificationsEnabled {
            Task {
                _ = await notifications.requestPermissionIfNeeded()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSystemWake()
            }
        }

        rescheduleTimer(runImmediately: true)
    }

    func stop() {
        schedulerTask?.cancel()
        schedulerTask = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    func checkNow() {
        guard phase != .checking else { return }
        Task {
            await performCheckAndReschedule()
        }
    }

    func markChangesAsRead() {
        guard state.unreadChangeCount > 0 else { return }
        state.unreadChangeCount = 0
        saveState()
    }

    func clearChangeHistory() {
        state.changeHistory.removeAll()
        state.unreadChangeCount = 0
        saveState()
    }

    func updatePreferences(_ mutate: (inout MonitorPreferences) -> Void) {
        let oldInterval = preferences.checkIntervalSeconds
        mutate(&preferences)
        do {
            try persistence.savePreferences(preferences)
        } catch {
            Self.logger.error("Failed saving preferences: \(error.localizedDescription, privacy: .public)")
            bannerNotice = "Could not save settings: \(error.localizedDescription)"
        }

        if preferences.notificationsEnabled {
            Task {
                _ = await notifications.requestPermissionIfNeeded()
            }
        }

        if oldInterval != preferences.checkIntervalSeconds {
            rescheduleTimer(runImmediately: false)
        }
    }

    func addCustomTarget(name: String, urlString: String) -> String? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else {
            return "Enter a valid URL."
        }
        if !trimmedURL.lowercased().hasPrefix("http://") && !trimmedURL.lowercased().hasPrefix("https://") {
            trimmedURL = "https://\(trimmedURL)"
        }
        guard let parsed = URL(string: trimmedURL), parsed.host != nil else {
            return "Enter a valid URL such as https://www.sih.gov.in/..."
        }
        let targetName = trimmedName.isEmpty ? (parsed.host ?? trimmedURL) : trimmedName
        let newTarget = WatchTarget(
            id: "custom-\(UUID().uuidString)",
            name: targetName,
            urlString: parsed.absoluteString,
            kind: .custom
        )
        updatePreferences { prefs in
            prefs.customTargets.append(newTarget)
        }
        checkNow()
        return nil
    }

    func removeCustomTarget(id: String) {
        updatePreferences { prefs in
            prefs.customTargets.removeAll { $0.id == id }
        }
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginStatus = launchService.setEnabled(enabled)
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLoginStatus = launchService.currentStatus()
    }

    func sendTestNotification() {
        Task {
            bannerNotice = await notifications.sendTestNotification()
            if bannerNotice == nil {
                bannerNotice = "Test notification sent."
            }
        }
    }

    func copyChangeEventForTeam(_ event: ChangeEvent) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(event.formatShareableMessage(), forType: .string)
    }

    func openURL(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Computed Display Properties

    /// Latest known timestamp representing when SIH content or server files changed.
    var effectiveLastUpdatedAt: Date? {
        switch (state.lastDetectedChangeAt, state.latestServerAsset?.lastModified) {
        case (.some(let detected), .some(let asset)):
            return max(detected, asset)
        case (.some(let detected), .none):
            return detected
        case (.none, .some(let asset)):
            return asset
        case (.none, .none):
            return nil
        }
    }

    var menuBarText: String {
        switch preferences.menuBarDisplayMode {
        case .iconOnly:
            return state.unreadChangeCount > 0 ? "\(state.unreadChangeCount)" : ""
        case .iconAndDate:
            if state.unreadChangeCount > 0 {
                return "SIH · New!"
            }
            if case .failed = phase {
                return "SIH · Err"
            }
            if case .retrying = phase {
                return "SIH · Retry"
            }
            guard let updatedAt = effectiveLastUpdatedAt else {
                return "SIH"
            }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "d MMM"
            return "SIH · \(formatter.string(from: updatedAt))"
        case .iconAndRelative:
            if state.unreadChangeCount > 0 {
                return "SIH · New!"
            }
            if case .failed = phase {
                return "SIH · Err"
            }
            if case .retrying = phase {
                return "SIH · Retry"
            }
            guard let updatedAt = effectiveLastUpdatedAt else {
                return "SIH"
            }
            return "SIH · \(Self.compactRelative(from: updatedAt))"
        }
    }

    var menuBarSymbolName: String {
        if state.unreadChangeCount > 0 {
            return "bell.badge.fill"
        }
        if case .failed = phase {
            return "exclamationmark.triangle.fill"
        }
        if case .retrying = phase {
            return "arrow.triangle.2.circlepath"
        }
        return "clock.badge.checkmark"
    }

    var sortedTargetSnapshots: [TargetSnapshot] {
        let priorityOrder: [TargetKind: Int] = [
            .homepage: 0,
            .problemStatements: 1,
            .login: 2,
            .custom: 3,
            .candidateResultRoute: 4
        ]
        return state.targetSnapshots.values.sorted { lhs, rhs in
            let leftRank = priorityOrder[lhs.kind] ?? 99
            let rightRank = priorityOrder[rhs.kind] ?? 99
            if leftRank != rightRank {
                return leftRank < rightRank
            }
            return lhs.targetName < rhs.targetName
        }
    }

    var liveCandidateRoutesCount: Int {
        state.targetSnapshots.values.count {
            $0.kind == .candidateResultRoute && (200...399).contains($0.httpStatus)
        }
    }

    var totalCandidateRoutesCount: Int {
        state.targetSnapshots.values.count { $0.kind == .candidateResultRoute }
    }

    // MARK: - Scheduling & Check Execution

    private func handleSystemWake() {
        guard preferences.checkIntervalSeconds > 0 else { return }
        if let lastCheck = state.lastSuccessfulCheckAt {
            if Date.now.timeIntervalSince(lastCheck) >= 60 {
                rescheduleTimer(runImmediately: true)
            }
        } else {
            rescheduleTimer(runImmediately: true)
        }
    }

    private func rescheduleTimer(runImmediately: Bool) {
        schedulerTask?.cancel()
        let interval = preferences.checkIntervalSeconds

        schedulerTask = Task { [weak self] in
            guard let self else { return }
            if runImmediately {
                await self.runCheckCycle()
            }

            guard interval > 0 else {
                self.nextCheckAt = nil
                return
            }

            while !Task.isCancelled {
                let waitSeconds: TimeInterval
                if case .retrying(_, _, let nextRetryAt, _) = self.phase {
                    waitSeconds = max(5, nextRetryAt.timeIntervalSinceNow)
                    self.nextCheckAt = nextRetryAt
                } else {
                    waitSeconds = interval
                    self.nextCheckAt = Date.now.addingTimeInterval(interval)
                }

                do {
                    try await Task.sleep(for: .seconds(waitSeconds))
                } catch {
                    break
                }
                guard !Task.isCancelled else { break }
                await self.runCheckCycle()
            }
        }
    }

    private func performCheckAndReschedule() async {
        schedulerTask?.cancel()
        await runCheckCycle()
        rescheduleTimer(runImmediately: false)
    }

    private func runCheckCycle() async {
        guard phase != .checking else { return }
        phase = .checking
        bannerNotice = nil

        let result = await service.performCheck(
            previousState: state,
            preferences: preferences,
            now: .now
        )

        state = result.updatedState
        saveState()

        switch result.outcome {
        case .baselineCaptured:
            consecutiveTransientFailures = 0
            phase = .idle
            Self.logger.info("Baseline snapshot captured for sih.gov.in")
        case .noChanges:
            consecutiveTransientFailures = 0
            phase = .idle
        case .changesDetected(let events):
            consecutiveTransientFailures = 0
            phase = .idle
            Self.logger.notice("Detected \(events.count) SIH update(s)")
            if preferences.notificationsEnabled {
                let toNotify = preferences.priorityKeywordsOnly
                    ? events.filter(\.matchesPriorityKeyword)
                    : events
                if !toNotify.isEmpty {
                    await notifications.sendChangeNotification(events: toNotify)
                }
            }
        case .failed(let errorMessage, let isTransient):
            if isTransient && consecutiveTransientFailures < Self.retryBackoffDelays.count {
                let delay = Self.retryBackoffDelays[consecutiveTransientFailures]
                consecutiveTransientFailures += 1
                let retryDate = Date.now.addingTimeInterval(delay)
                phase = .retrying(
                    attempt: consecutiveTransientFailures,
                    maxAttempts: Self.retryBackoffDelays.count,
                    nextRetryAt: retryDate,
                    reason: errorMessage
                )
            } else {
                consecutiveTransientFailures = 0
                phase = .failed(errorMessage)
            }
        }

        if !result.warningMessages.isEmpty && phase == .idle {
            bannerNotice = result.warningMessages.first
        }
    }

    private func saveState() {
        do {
            try persistence.saveState(state)
        } catch {
            Self.logger.error("Failed saving state: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func compactRelative(from date: Date, relativeTo now: Date = .now) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "now" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        return "\(days)d"
    }
}
