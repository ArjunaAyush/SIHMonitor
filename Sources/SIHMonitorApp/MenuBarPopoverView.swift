import AppKit
import SIHMonitorCore
import SwiftUI

@MainActor
struct MenuBarPopoverView: View {
    @Bindable var viewModel: MonitorViewModel

    @State private var newTargetName = ""
    @State private var newTargetURL = ""
    @State private var customTargetError: String?
    @State private var showAllCandidateRoutes = false
    @State private var keywordsDraft = ""
    @State private var copiedEventID: UUID?
    @State private var teamIDDraft = ""
    @State private var teamNameDraft = ""
    @State private var collegeNameDraft = ""
    @State private var psIDDraft = ""
    @State private var secondPSIDDraft = ""
    @State private var watchlistSaved = false

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            Divider()
            summaryCard
            Picker("", selection: $viewModel.selectedTab) {
                ForEach(PopoverTab.allCases) { tab in
                    Text(tabLabel(for: tab)).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            Divider()

            ScrollView {
                switch viewModel.selectedTab {
                case .overview:
                    overviewContent
                case .changes:
                    changesContent
                case .settings:
                    settingsContent
                }
            }
            .frame(height: 350)

            Divider()
            footerSection
        }
        .frame(width: 400)
        .onAppear {
            viewModel.refreshLaunchAtLoginStatus()
            keywordsDraft = viewModel.preferences.priorityKeywords.joined(separator: ", ")
            let profile = viewModel.preferences.watchlistProfile
            teamIDDraft = profile.teamID
            teamNameDraft = profile.teamName
            collegeNameDraft = profile.collegeName
            psIDDraft = profile.problemStatementID
            secondPSIDDraft = profile.secondProblemStatementID
        }
    }

    // MARK: - Header & Summary

    private var headerSection: some View {
        HStack(spacing: 10) {
            Image(systemName: viewModel.menuBarSymbolName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(statusColor)

            VStack(alignment: .leading, spacing: 1) {
                Text("SIH Update Monitor")
                    .font(.headline)
                Text("sih.gov.in")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            statusPill

            Button {
                viewModel.checkNow()
            } label: {
                if viewModel.phase == .checking {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 16, height: 16)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.phase == .checking)
            .help("Check sih.gov.in now (⌘R)")
            .keyboardShortcut("r", modifiers: .command)

            Button {
                viewModel.openURL("https://www.sih.gov.in/")
            } label: {
                Image(systemName: "safari")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Open sih.gov.in in browser (⌘O)")
            .keyboardShortcut("o", modifiers: .command)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var statusPill: some View {
        let label: String
        switch viewModel.phase {
        case .checking:
            label = "Checking"
        case .retrying(let attempt, let maxAttempts, _, _):
            label = "Retry \(attempt)/\(maxAttempts)"
        case .failed:
            label = "Error"
        case .idle:
            label = viewModel.state.unreadChangeCount > 0 ? "Updated" : "Watching"
        }

        return Text(label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(statusColor.opacity(0.15), in: Capsule())
            .foregroundStyle(statusColor)
    }

    private var statusColor: Color {
        switch viewModel.phase {
        case .checking:
            return .blue
        case .retrying:
            return .yellow
        case .failed:
            return .orange
        case .idle:
            return viewModel.state.unreadChangeCount > 0 ? .green : .secondary
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("LAST WEBSITE UPDATE")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if let detectedAt = viewModel.state.lastDetectedChangeAt {
                        Text(detectedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                        Text("Live change detected \(detectedAt, style: .relative) ago")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else if let asset = viewModel.state.latestServerAsset {
                        Text(asset.lastModified.formatted(date: .abbreviated, time: .shortened))
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                        Text("From server file headers (\(URL(string: asset.assetPath)?.lastPathComponent ?? asset.assetPath))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Checking baseline…")
                            .font(.title3.weight(.semibold))
                    }
                }

                Spacer()

                if viewModel.state.unreadChangeCount > 0 {
                    Button("Mark Read") {
                        viewModel.markChangesAsRead()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            Divider()

            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Server Assets Modified")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let asset = viewModel.state.latestServerAsset {
                        Text(asset.lastModified.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                    } else {
                        Text("—")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("Last Checked")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let lastChecked = viewModel.state.lastSuccessfulCheckAt {
                        Text(lastChecked, style: .relative)
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                    } else {
                        Text("Never")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if case .retrying(_, _, let nextRetryAt, let reason) = viewModel.phase {
                Label("\(reason) — retrying \(nextRetryAt, style: .relative)", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(.yellow)
            } else if case .failed(let errorMessage) = viewModel.phase {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if let bannerNotice = viewModel.bannerNotice {
                Text(bannerNotice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let baselineAt = viewModel.state.baselineCapturedAt, viewModel.state.lastDetectedChangeAt == nil {
                Text("Monitoring live HTML & result routes since \(baselineAt.formatted(date: .abbreviated, time: .shortened)).")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    // MARK: - Overview Tab

    private var overviewContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            announcementsSection
            bannersSection
            targetsSection
        }
        .padding(14)
    }

    private var announcementsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Live Homepage Announcements", systemImage: "megaphone")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            let items = viewModel.state.homepageSnapshot?.marqueeItems ?? []
            if items.isEmpty {
                Text("No active ticker announcements loaded yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items, id: \.self) { item in
                        let isPriority = HTMLAnalyzer.containsPriorityKeyword(
                            in: [item.text, item.href],
                            priorityKeywords: viewModel.preferences.priorityKeywords
                        )
                        HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(isPriority ? Color.green : Color.accentColor.opacity(0.6))
                                .frame(width: 6, height: 6)
                                .padding(.top, 5)
                            Text(item.text)
                                .font(.caption)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if let url = resolvedSIHURL(item.href) {
                                Button {
                                    viewModel.openURL(url)
                                } label: {
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.caption)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .padding(8)
                        .background(
                            (isPriority ? Color.green.opacity(0.12) : Color.secondary.opacity(0.08)),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                    }
                }
            }
        }
    }

    private var bannersSection: some View {
        let banners = viewModel.state.homepageSnapshot?.bannerAssets ?? []
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Active Carousel Banners (\(banners.count))", systemImage: "photo.on.rectangle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }

            if banners.isEmpty {
                Text("Waiting for homepage snapshot…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(banners, id: \.imagePath) { banner in
                        let filename = URL(string: banner.imagePath)?.lastPathComponent ?? banner.imagePath
                        HStack(spacing: 6) {
                            Image(systemName: "doc.richtext")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(filename)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            if let href = banner.linkHref, let resolved = resolvedSIHURL(href) {
                                Button {
                                    viewModel.openURL(resolved)
                                } label: {
                                    Image(systemName: "arrow.up.right")
                                        .font(.caption2)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(8)
                .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var targetsSection: some View {
        let nonRouteTargets = viewModel.sortedTargetSnapshots.filter { $0.kind != .candidateResultRoute }
        let routeTargets = viewModel.sortedTargetSnapshots.filter { $0.kind == .candidateResultRoute }

        return VStack(alignment: .leading, spacing: 6) {
            Label("Monitored Targets", systemImage: "network")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            VStack(spacing: 4) {
                ForEach(nonRouteTargets) { target in
                    targetRow(target)
                }

                if !routeTargets.isEmpty {
                    DisclosureGroup(isExpanded: $showAllCandidateRoutes) {
                        VStack(spacing: 4) {
                            ForEach(routeTargets) { route in
                                targetRow(route)
                            }
                        }
                        .padding(.top, 4)
                    } label: {
                        HStack {
                            Circle()
                                .fill(viewModel.liveCandidateRoutesCount > 0 ? Color.green : Color.secondary.opacity(0.5))
                                .frame(width: 7, height: 7)
                            Text("2026 Result URLs Probe")
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text("\(viewModel.liveCandidateRoutesCount)/\(viewModel.totalCandidateRoutesCount) live")
                                .font(.caption2)
                                .foregroundStyle(viewModel.liveCandidateRoutesCount > 0 ? .green : .secondary)
                        }
                    }
                    .padding(8)
                    .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func targetRow(_ target: TargetSnapshot) -> some View {
        let isOK = (200...399).contains(target.httpStatus) && target.errorDescription == nil
        let dotColor: Color = target.errorDescription != nil ? .orange : (isOK ? .green : .secondary)

        return HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)

            VStack(alignment: .leading, spacing: 1) {
                Text(target.targetName)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                if let changedAt = target.lastChangedAt {
                    Text("Changed \(changedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.green)
                } else if let error = target.errorDescription {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else {
                    Text("HTTP \(target.httpStatus)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                viewModel.openURL(target.urlString)
            } label: {
                Image(systemName: "arrow.up.right.square")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Changes Tab

    private var changesContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if viewModel.state.changeHistory.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("No live changes detected yet")
                        .font(.subheadline.weight(.medium))
                    Text("SIH Monitor checks sih.gov.in automatically and records every marquee update, new banner, page edit, or new result URL here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
                .padding(.horizontal, 16)
            } else {
                HStack {
                    Text("Detected Changes (\(viewModel.state.changeHistory.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear") {
                        viewModel.clearChangeHistory()
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                ForEach(viewModel.state.changeHistory) { event in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            if !event.matchedTerms.isEmpty {
                                Text("TEAM MATCH")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.blue.opacity(0.22), in: Capsule())
                                    .foregroundStyle(.blue)
                            }
                            if event.matchesPriorityKeyword {
                                Text("RESULT / PRIORITY")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.green.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.green)
                            }
                            Text(event.targetName)
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text(event.detectedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }

                        Text(event.summary)
                            .font(.subheadline.weight(.medium))

                        ForEach(event.details, id: \.self) { detail in
                            Text("• \(detail)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 12) {
                            Button {
                                viewModel.copyChangeEventForTeam(event)
                                copiedEventID = event.id
                                Task {
                                    try? await Task.sleep(for: .seconds(2))
                                    if copiedEventID == event.id {
                                        copiedEventID = nil
                                    }
                                }
                            } label: {
                                Label(
                                    copiedEventID == event.id ? "Copied!" : "Copy Update",
                                    systemImage: copiedEventID == event.id ? "checkmark" : "doc.on.doc"
                                )
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)

                            Spacer()

                            Button("Open Page") {
                                viewModel.openURL(event.urlString)
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                        }
                    }
                    .padding(10)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(14)
    }

    // MARK: - Settings Tab

    private var settingsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("Team / PS Result Scanner") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Automatically scans new result pages and PDFs for your team:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    TextField("Team ID (e.g. 12345)", text: $teamIDDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    TextField("Team Name", text: $teamNameDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    TextField("College / Institute Name", text: $collegeNameDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    TextField("Problem Statement ID 1 (e.g. SIH26104)", text: $psIDDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    TextField("Problem Statement ID 2 (optional, e.g. SIH26215)", text: $secondPSIDDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    HStack {
                        Button("Save Watchlist") {
                            viewModel.updatePreferences { prefs in
                                prefs.watchlistProfile = TeamWatchlistProfile(
                                    teamID: teamIDDraft,
                                    teamName: teamNameDraft,
                                    collegeName: collegeNameDraft,
                                    problemStatementID: psIDDraft,
                                    secondProblemStatementID: secondPSIDDraft
                                )
                            }
                            watchlistSaved = true
                            Task {
                                try? await Task.sleep(for: .seconds(2))
                                watchlistSaved = false
                            }
                        }
                        .controlSize(.small)
                        if watchlistSaved {
                            Text("Saved")
                                .font(.caption2)
                                .foregroundStyle(.green)
                        }
                        Spacer()
                    }
                }
                .padding(4)
            }

            GroupBox("Schedule & Menu Bar") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Check Interval", selection: Binding(
                        get: { viewModel.preferences.checkIntervalSeconds },
                        set: { newValue in
                            viewModel.updatePreferences { $0.checkIntervalSeconds = newValue }
                        }
                    )) {
                        Text("Every 5 min").tag(TimeInterval(300))
                        Text("Every 15 min").tag(TimeInterval(900))
                        Text("Every 30 min").tag(TimeInterval(1800))
                        Text("Every 1 hour").tag(TimeInterval(3600))
                        Text("Every 6 hours").tag(TimeInterval(21600))
                        Text("Manual only").tag(TimeInterval(0))
                    }

                    Picker("Menu Bar Label", selection: Binding(
                        get: { viewModel.preferences.menuBarDisplayMode },
                        set: { newValue in
                            viewModel.updatePreferences { $0.menuBarDisplayMode = newValue }
                        }
                    )) {
                        ForEach(MenuBarDisplayMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                }
                .padding(4)
            }

            GroupBox("Notifications") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Notify when SIH website updates", isOn: Binding(
                        get: { viewModel.preferences.notificationsEnabled },
                        set: { newValue in
                            viewModel.updatePreferences { $0.notificationsEnabled = newValue }
                        }
                    ))

                    Toggle("Only notify for priority keywords", isOn: Binding(
                        get: { viewModel.preferences.priorityKeywordsOnly },
                        set: { newValue in
                            viewModel.updatePreferences { $0.priorityKeywordsOnly = newValue }
                        }
                    ))
                    .disabled(!viewModel.preferences.notificationsEnabled)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Priority Keywords (comma-separated)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack {
                            TextField("result, shortlist, screening...", text: $keywordsDraft)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                            Button("Save") {
                                let parsed = keywordsDraft
                                    .split(separator: ",")
                                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                    .filter { !$0.isEmpty }
                                viewModel.updatePreferences { $0.priorityKeywords = parsed }
                            }
                            .controlSize(.small)
                        }
                    }

                    Button("Send Test Notification") {
                        viewModel.sendTestNotification()
                    }
                    .controlSize(.small)
                }
                .padding(4)
            }

            GroupBox("Watched SIH Targets") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("SIH 2026 Problem Statements (/sih2026PS)", isOn: Binding(
                        get: { viewModel.preferences.monitorProblemStatements },
                        set: { newValue in
                            viewModel.updatePreferences { $0.monitorProblemStatements = newValue }
                        }
                    ))

                    Toggle("SIH Login Portal (/signin)", isOn: Binding(
                        get: { viewModel.preferences.monitorLoginPortal },
                        set: { newValue in
                            viewModel.updatePreferences { $0.monitorLoginPortal = newValue }
                        }
                    ))

                    Toggle("Probe Candidate 2026 Result URLs", isOn: Binding(
                        get: { viewModel.preferences.monitorCandidateResultRoutes },
                        set: { newValue in
                            viewModel.updatePreferences { $0.monitorCandidateResultRoutes = newValue }
                        }
                    ))

                    Divider()

                    if !viewModel.preferences.customTargets.isEmpty {
                        ForEach(viewModel.preferences.customTargets) { target in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(target.name)
                                        .font(.caption.weight(.medium))
                                    Text(target.urlString)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button {
                                    viewModel.removeCustomTarget(id: target.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Divider()
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Add Custom URL")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("Label (optional, e.g. Nodal Centers)", text: $newTargetName)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        HStack {
                            TextField("https://www.sih.gov.in/...", text: $newTargetURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                            Button("Add") {
                                customTargetError = viewModel.addCustomTarget(
                                    name: newTargetName,
                                    urlString: newTargetURL
                                )
                                if customTargetError == nil {
                                    newTargetName = ""
                                    newTargetURL = ""
                                }
                            }
                            .controlSize(.small)
                        }
                        if let customTargetError {
                            Text(customTargetError)
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }
                    }
                }
                .padding(4)
            }

            GroupBox("System") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Launch at Login", isOn: Binding(
                        get: { viewModel.launchAtLoginStatus.isEnabled },
                        set: { viewModel.toggleLaunchAtLogin($0) }
                    ))
                    if let helper = viewModel.launchAtLoginStatus.helperText {
                        Text(helper)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(4)
            }
        }
        .padding(14)
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack {
            if viewModel.preferences.checkIntervalSeconds > 0, let nextCheckAt = viewModel.nextCheckAt {
                Text("Next check \(nextCheckAt, style: .relative)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else {
                Text("Manual check mode")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Quit") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: - Helpers

    private func tabLabel(for tab: PopoverTab) -> String {
        switch tab {
        case .overview:
            return "Overview"
        case .changes:
            let count = viewModel.state.changeHistory.count
            return count > 0 ? "Changes (\(count))" : "Changes"
        case .settings:
            return "Settings"
        }
    }

    private func resolvedSIHURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != "#",
              !trimmed.lowercased().hasPrefix("javascript:") else {
            return nil
        }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return trimmed
        }
        let base = URL(string: "https://www.sih.gov.in/")!
        return URL(string: trimmed, relativeTo: base)?.absoluteURL.absoluteString
    }
}
