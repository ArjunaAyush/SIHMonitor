import Foundation
import OSLog

public struct HTTPResponsePayload: Sendable, Equatable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data

    public init(statusCode: Int, headers: [String: String], body: Data) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }

    public func header(_ name: String) -> String? {
        let target = name.lowercased()
        return headers.first { $0.key.lowercased() == target }?.value
    }
}

public protocol HTTPClient: Sendable {
    func fetch(url: URL, method: String) async throws -> HTTPResponsePayload
}

public struct URLSessionHTTPClient: HTTPClient {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            config.urlCache = nil
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 30
            self.session = URLSession(configuration: config)
        }
    }

    public func fetch(url: URL, method: String) async throws -> HTTPResponsePayload {
        do {
            let first = try await performSingleRequest(url: url, method: method)
            if first.statusCode == 429 || (500...599).contains(first.statusCode) {
                try await Task.sleep(for: .milliseconds(1500))
                return try await performSingleRequest(url: url, method: method)
            }
            return first
        } catch let error as URLError where Self.isTransientURLError(error) {
            try await Task.sleep(for: .milliseconds(1500))
            return try await performSingleRequest(url: url, method: method)
        }
    }

    private func performSingleRequest(url: URL, method: String) async throws -> HTTPResponsePayload {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) SIHMonitor/1.1",
            forHTTPHeaderField: "User-Agent"
        )

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        var normalizedHeaders: [String: String] = [:]
        for (key, value) in httpResponse.allHeaderFields {
            if let keyStr = key as? String, let valStr = value as? String {
                normalizedHeaders[keyStr] = valStr
            }
        }
        return HTTPResponsePayload(
            statusCode: httpResponse.statusCode,
            headers: normalizedHeaders,
            body: data
        )
    }

    static func isTransientURLError(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .dnsLookupFailed, .notConnectedToInternet:
            return true
        default:
            return false
        }
    }
}

public enum CheckRunOutcome: Sendable, Equatable {
    case baselineCaptured
    case noChanges
    case changesDetected([ChangeEvent])
    case failed(String, isTransient: Bool)
}

public struct CheckRunResult: Sendable, Equatable {
    public let updatedState: MonitorPersistedState
    public let outcome: CheckRunOutcome
    public let warningMessages: [String]

    public init(updatedState: MonitorPersistedState, outcome: CheckRunOutcome, warningMessages: [String]) {
        self.updatedState = updatedState
        self.outcome = outcome
        self.warningMessages = warningMessages
    }
}

public struct SIHCheckService: Sendable {
    private let client: any HTTPClient
    private static let logger = Logger(subsystem: "com.ayush.SIHMonitor", category: "monitor")
    private static let maxHistoryEntries = 100
    private static let maxConcurrentProbes = 5
    private static let maxPDFScanBytes = 15 * 1024 * 1024

    public init(client: any HTTPClient = URLSessionHTTPClient()) {
        self.client = client
    }

    public func performCheck(
        previousState: MonitorPersistedState,
        preferences: MonitorPreferences,
        now: Date = .now
    ) async -> CheckRunResult {
        var nextState = previousState
        var newEvents: [ChangeEvent] = []
        var warnings: [String] = []
        let isInitialBaseline = previousState.baselineCapturedAt == nil
        let watchlistTerms = preferences.watchlistProfile.activeSearchTerms

        guard let homepageURL = URL(string: SIHCatalog.homepageTarget.urlString) else {
            return CheckRunResult(
                updatedState: previousState,
                outcome: .failed("Invalid SIH homepage URL", isTransient: false),
                warningMessages: []
            )
        }

        // 1. Fetch and analyze the SIH homepage first so we also discover active 2026 static assets.
        let homepagePayload: HTTPResponsePayload
        do {
            homepagePayload = try await client.fetch(url: homepageURL, method: "GET")
        } catch let urlError as URLError {
            let isTransient = URLSessionHTTPClient.isTransientURLError(urlError)
            Self.logger.error("Homepage fetch failed: \(urlError.localizedDescription, privacy: .public)")
            return CheckRunResult(
                updatedState: previousState,
                outcome: .failed("Unable to reach sih.gov.in: \(urlError.localizedDescription)", isTransient: isTransient),
                warningMessages: []
            )
        } catch {
            Self.logger.error("Homepage fetch failed: \(error.localizedDescription, privacy: .public)")
            return CheckRunResult(
                updatedState: previousState,
                outcome: .failed("Unable to reach sih.gov.in: \(error.localizedDescription)", isTransient: true),
                warningMessages: []
            )
        }

        guard (200...299).contains(homepagePayload.statusCode) else {
            let code = homepagePayload.statusCode
            let isTransient = code == 429 || (500...599).contains(code)
            let msg = isTransient
                ? "SIH portal overloaded (HTTP \(code))"
                : "sih.gov.in returned HTTP \(code)"
            Self.logger.error("\(msg, privacy: .public)")
            return CheckRunResult(
                updatedState: previousState,
                outcome: .failed(msg, isTransient: isTransient),
                warningMessages: []
            )
        }

        let homepageHTML = String(decoding: homepagePayload.body, as: UTF8.self)
        let currentHomepageSnapshot = await analyzeHomepage(html: homepageHTML)
        let homepageLastModified = homepagePayload.header("Last-Modified").flatMap(HTMLAnalyzer.parseHTTPDate)
        let previousHomepageSnapshot = previousState.homepageSnapshot
        let previousHomepageTarget = previousState.targetSnapshots[SIHCatalog.homepageTarget.id]

        var homepageChangedAt = previousHomepageTarget?.lastChangedAt

        if let previousHomepageSnapshot,
           let diff = HTMLAnalyzer.diffHomepage(
               previous: previousHomepageSnapshot,
               current: currentHomepageSnapshot,
               priorityKeywords: preferences.priorityKeywords
           ) {
            homepageChangedAt = now
            var matchedTerms = await scanHTMLForTerms(html: homepageHTML, terms: watchlistTerms)
            var details = diff.details

            // If new PDFs were added to the homepage, scan them for Team/PS matches too.
            if !watchlistTerms.isEmpty {
                let prevLinks = Set(previousHomepageSnapshot.relevantLinks.map(\.href))
                let newPDFURLs = ResultContentScanner.extractPDFURLs(from: homepageHTML, baseURL: homepageURL)
                    .filter { url in
                        let path = url.path
                        return !prevLinks.contains(url.absoluteString) && !prevLinks.contains(path)
                    }
                for pdfURL in newPDFURLs.prefix(2) {
                    let pdfMatches = await scanURL(pdfURL, terms: watchlistTerms)
                    for term in pdfMatches where !matchedTerms.contains(term) {
                        matchedTerms.append(term)
                    }
                }
            }

            if !matchedTerms.isEmpty {
                details.insert("Watchlist match found: \(matchedTerms.joined(separator: ", "))", at: 0)
            }

            newEvents.append(
                ChangeEvent(
                    detectedAt: now,
                    targetID: SIHCatalog.homepageTarget.id,
                    targetName: SIHCatalog.homepageTarget.name,
                    urlString: SIHCatalog.homepageTarget.urlString,
                    summary: diff.summary,
                    details: details,
                    matchesPriorityKeyword: diff.matchesPriorityKeyword || !matchedTerms.isEmpty,
                    matchedTerms: matchedTerms,
                    serverTimestamp: homepageLastModified
                )
            )
        }

        nextState.homepageSnapshot = currentHomepageSnapshot
        nextState.targetSnapshots[SIHCatalog.homepageTarget.id] = TargetSnapshot(
            targetID: SIHCatalog.homepageTarget.id,
            targetName: SIHCatalog.homepageTarget.name,
            urlString: SIHCatalog.homepageTarget.urlString,
            kind: .homepage,
            httpStatus: homepagePayload.statusCode,
            etag: homepagePayload.header("ETag"),
            httpLastModified: homepageLastModified,
            contentHash: currentHomepageSnapshot.normalizedHTMLHash,
            byteCount: homepagePayload.body.count,
            lastCheckedAt: now,
            lastChangedAt: homepageChangedAt
        )

        // 2. Probe static asset Last-Modified timestamps (bounded concurrency).
        let probedAsset = await findLatestAssetTimestamp(
            paths: currentHomepageSnapshot.discoveredAssetPaths,
            baseURL: homepageURL
        )

        if let probedAsset {
            let previousAsset = previousState.latestServerAsset
            if previousAsset == nil || probedAsset.lastModified > previousAsset!.lastModified {
                if !isInitialBaseline, let prevDate = previousAsset?.lastModified {
                    let assetName = URL(string: probedAsset.assetPath)?.lastPathComponent ?? probedAsset.assetPath
                    newEvents.append(
                        ChangeEvent(
                            detectedAt: now,
                            targetID: "sih-server-assets",
                            targetName: "SIH Server Asset",
                            urlString: "https://www.sih.gov.in\(probedAsset.assetPath)",
                            summary: "Server file updated: \(assetName)",
                            details: [
                                "Asset \(probedAsset.assetPath) has a newer Last-Modified header than \(prevDate.formatted(date: .abbreviated, time: .shortened))."
                            ],
                            matchesPriorityKeyword: HTMLAnalyzer.containsPriorityKeyword(
                                in: [probedAsset.assetPath],
                                priorityKeywords: preferences.priorityKeywords
                            ),
                            serverTimestamp: probedAsset.lastModified
                        )
                    )
                }
                nextState.latestServerAsset = probedAsset
            }
        }

        // 3. Check secondary targets concurrently (problem statements, login, result routes, custom URLs).
        let secondaryTargets = preferences.activeSecondaryTargets()
        let secondaryResults = await checkSecondaryTargets(
            targets: secondaryTargets,
            previousSnapshots: previousState.targetSnapshots,
            priorityKeywords: preferences.priorityKeywords,
            watchlistTerms: watchlistTerms,
            isInitialBaseline: isInitialBaseline,
            now: now
        )

        for result in secondaryResults {
            nextState.targetSnapshots[result.snapshot.targetID] = result.snapshot
            if let event = result.event {
                newEvents.append(event)
            }
            if let warning = result.warning {
                warnings.append(warning)
            }
        }

        // 4. Prune snapshots for targets that are no longer configured (except homepage).
        let activeIDs = Set([SIHCatalog.homepageTarget.id] + secondaryTargets.map(\.id))
        nextState.targetSnapshots = nextState.targetSnapshots.filter { activeIDs.contains($0.key) }

        nextState.lastSuccessfulCheckAt = now
        if isInitialBaseline {
            nextState.baselineCapturedAt = now
            nextState.lastDetectedChangeAt = nil
            nextState.unreadChangeCount = 0
            return CheckRunResult(
                updatedState: nextState,
                outcome: .baselineCaptured,
                warningMessages: warnings
            )
        }

        if !newEvents.isEmpty {
            let sortedNewEvents = newEvents.sorted { lhs, rhs in
                if lhs.matchedTerms.isEmpty != rhs.matchedTerms.isEmpty {
                    return !lhs.matchedTerms.isEmpty
                }
                if lhs.matchesPriorityKeyword != rhs.matchesPriorityKeyword {
                    return lhs.matchesPriorityKeyword
                }
                return lhs.targetName < rhs.targetName
            }
            nextState.lastDetectedChangeAt = now
            nextState.unreadChangeCount += sortedNewEvents.count
            nextState.changeHistory = Array((sortedNewEvents + nextState.changeHistory).prefix(Self.maxHistoryEntries))
            return CheckRunResult(
                updatedState: nextState,
                outcome: .changesDetected(sortedNewEvents),
                warningMessages: warnings
            )
        }

        return CheckRunResult(
            updatedState: nextState,
            outcome: .noChanges,
            warningMessages: warnings
        )
    }

    /// Scans an arbitrary HTML page or PDF URL for the configured watchlist terms.
    public func scanURL(_ url: URL, terms: [String]) async -> [String] {
        guard !terms.isEmpty else { return [] }
        do {
            let response = try await client.fetch(url: url, method: "GET")
            guard (200...299).contains(response.statusCode) else { return [] }
            let contentType = (response.header("Content-Type") ?? "").lowercased()
            if contentType.contains("pdf") || url.pathExtension.lowercased() == "pdf" {
                guard response.body.count <= Self.maxPDFScanBytes else { return [] }
                return await scanPDFForTerms(data: response.body, terms: terms)
            } else {
                let html = String(decoding: response.body, as: UTF8.self)
                var matches = await scanHTMLForTerms(html: html, terms: terms)
                let pdfLinks = ResultContentScanner.extractPDFURLs(from: html, baseURL: url)
                for pdfURL in pdfLinks.prefix(2) {
                    let pdfMatches = await fetchAndScanPDF(url: pdfURL, terms: terms)
                    for term in pdfMatches where !matches.contains(term) {
                        matches.append(term)
                    }
                }
                return matches
            }
        } catch {
            return []
        }
    }

    private func fetchAndScanPDF(url: URL, terms: [String]) async -> [String] {
        do {
            let response = try await client.fetch(url: url, method: "GET")
            guard (200...299).contains(response.statusCode),
                  response.body.count <= Self.maxPDFScanBytes else {
                return []
            }
            return await scanPDFForTerms(data: response.body, terms: terms)
        } catch {
            return []
        }
    }

    private func analyzeHomepage(html: String) async -> HomepageSnapshot {
        await Task.detached(priority: .userInitiated) {
            HTMLAnalyzer.parseHomepage(html: html)
        }.value
    }

    private func hashNormalizedHTML(_ html: String) async -> String {
        await Task.detached(priority: .userInitiated) {
            let normalized = HTMLAnalyzer.normalizeForHashing(html: html)
            return HTMLAnalyzer.sha256Hex(of: normalized)
        }.value
    }

    private func scanHTMLForTerms(html: String, terms: [String]) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            ResultContentScanner.scanHTML(html, terms: terms)
        }.value
    }

    private func scanPDFForTerms(data: Data, terms: [String]) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            ResultContentScanner.scanPDF(data: data, terms: terms)
        }.value
    }

    private func findLatestAssetTimestamp(
        paths: [String],
        baseURL: URL
    ) async -> AssetTimestampSnapshot? {
        let urls: [(path: String, url: URL)] = paths.compactMap { path in
            let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
            guard let url = URL(string: encoded, relativeTo: baseURL)?.absoluteURL else { return nil }
            return (path, url)
        }

        var latest: AssetTimestampSnapshot?
        await withTaskGroup(of: AssetTimestampSnapshot?.self) { group in
            var index = 0
            while index < min(Self.maxConcurrentProbes, urls.count) {
                let item = urls[index]
                index += 1
                group.addTask {
                    await probeAssetLastModified(path: item.path, url: item.url)
                }
            }

            while let candidate = await group.next() {
                if let candidate {
                    if latest == nil || candidate.lastModified > latest!.lastModified {
                        latest = candidate
                    }
                }
                if index < urls.count {
                    let item = urls[index]
                    index += 1
                    group.addTask {
                        await probeAssetLastModified(path: item.path, url: item.url)
                    }
                }
            }
        }
        return latest
    }

    private func probeAssetLastModified(path: String, url: URL) async -> AssetTimestampSnapshot? {
        do {
            let response = try await client.fetch(url: url, method: "HEAD")
            guard (200...299).contains(response.statusCode),
                  let rawDate = response.header("Last-Modified"),
                  let parsed = HTMLAnalyzer.parseHTTPDate(rawDate) else {
                return nil
            }
            return AssetTimestampSnapshot(assetPath: path, lastModified: parsed)
        } catch {
            return nil
        }
    }

    private struct SecondaryTargetResult: Sendable {
        let snapshot: TargetSnapshot
        let event: ChangeEvent?
        let warning: String?
    }

    private func checkSecondaryTargets(
        targets: [WatchTarget],
        previousSnapshots: [String: TargetSnapshot],
        priorityKeywords: [String],
        watchlistTerms: [String],
        isInitialBaseline: Bool,
        now: Date
    ) async -> [SecondaryTargetResult] {
        var results: [SecondaryTargetResult] = []
        await withTaskGroup(of: SecondaryTargetResult.self) { group in
            var index = 0
            while index < min(Self.maxConcurrentProbes, targets.count) {
                let target = targets[index]
                index += 1
                let previous = previousSnapshots[target.id]
                group.addTask {
                    await checkSingleTarget(
                        target: target,
                        previous: previous,
                        priorityKeywords: priorityKeywords,
                        watchlistTerms: watchlistTerms,
                        isInitialBaseline: isInitialBaseline,
                        now: now
                    )
                }
            }

            while let result = await group.next() {
                results.append(result)
                if index < targets.count {
                    let target = targets[index]
                    index += 1
                    let previous = previousSnapshots[target.id]
                    group.addTask {
                        await checkSingleTarget(
                            target: target,
                            previous: previous,
                            priorityKeywords: priorityKeywords,
                            watchlistTerms: watchlistTerms,
                            isInitialBaseline: isInitialBaseline,
                            now: now
                        )
                    }
                }
            }
        }
        return results
    }

    private func checkSingleTarget(
        target: WatchTarget,
        previous: TargetSnapshot?,
        priorityKeywords: [String],
        watchlistTerms: [String],
        isInitialBaseline: Bool,
        now: Date
    ) async -> SecondaryTargetResult {
        guard let url = URL(string: target.urlString) else {
            let snapshot = TargetSnapshot(
                targetID: target.id,
                targetName: target.name,
                urlString: target.urlString,
                kind: target.kind,
                httpStatus: 0,
                lastCheckedAt: now,
                lastChangedAt: previous?.lastChangedAt,
                errorDescription: "Invalid URL"
            )
            return SecondaryTargetResult(snapshot: snapshot, event: nil, warning: "\(target.name): Invalid URL")
        }

        let method = target.useHeadOnly ? "HEAD" : "GET"
        do {
            let response = try await client.fetch(url: url, method: method)
            let lastModified = response.header("Last-Modified").flatMap(HTMLAnalyzer.parseHTTPDate)
            let etag = response.header("ETag")

            let bodyText = target.useHeadOnly ? nil : String(decoding: response.body, as: UTF8.self)
            let contentHash: String?
            let byteCount: Int?
            if target.useHeadOnly {
                contentHash = nil
                byteCount = response.header("Content-Length").flatMap(Int.init)
            } else {
                contentHash = await hashNormalizedHTML(bodyText ?? "")
                byteCount = response.body.count
            }

            var changedAt = previous?.lastChangedAt
            var changeEvent: ChangeEvent?

            if !isInitialBaseline, let previous, previous.errorDescription == nil {
                if var diffSummary = detectSecondaryChange(
                    target: target,
                    previous: previous,
                    newStatus: response.statusCode,
                    newETag: etag,
                    newLastModified: lastModified,
                    newContentHash: contentHash,
                    priorityKeywords: priorityKeywords
                ) {
                    changedAt = now
                    var matchedTerms: [String] = []
                    if !watchlistTerms.isEmpty {
                        if target.kind == .candidateResultRoute {
                            matchedTerms = await scanURL(url, terms: watchlistTerms)
                        } else if let bodyText {
                            matchedTerms = await scanHTMLForTerms(html: bodyText, terms: watchlistTerms)
                        }
                        if !matchedTerms.isEmpty {
                            diffSummary.details.insert(
                                "Watchlist match found: \(matchedTerms.joined(separator: ", "))",
                                at: 0
                            )
                        }
                    }
                    changeEvent = ChangeEvent(
                        detectedAt: now,
                        targetID: target.id,
                        targetName: target.name,
                        urlString: target.urlString,
                        summary: diffSummary.summary,
                        details: diffSummary.details,
                        matchesPriorityKeyword: diffSummary.matchesKeyword || !matchedTerms.isEmpty,
                        matchedTerms: matchedTerms,
                        serverTimestamp: lastModified
                    )
                }
            }

            let snapshot = TargetSnapshot(
                targetID: target.id,
                targetName: target.name,
                urlString: target.urlString,
                kind: target.kind,
                httpStatus: response.statusCode,
                etag: etag,
                httpLastModified: lastModified,
                contentHash: contentHash,
                byteCount: byteCount,
                lastCheckedAt: now,
                lastChangedAt: changedAt,
                errorDescription: nil
            )
            return SecondaryTargetResult(snapshot: snapshot, event: changeEvent, warning: nil)
        } catch {
            let snapshot = TargetSnapshot(
                targetID: target.id,
                targetName: target.name,
                urlString: target.urlString,
                kind: target.kind,
                httpStatus: previous?.httpStatus ?? 0,
                etag: previous?.etag,
                httpLastModified: previous?.httpLastModified,
                contentHash: previous?.contentHash,
                byteCount: previous?.byteCount,
                lastCheckedAt: now,
                lastChangedAt: previous?.lastChangedAt,
                errorDescription: error.localizedDescription
            )
            return SecondaryTargetResult(
                snapshot: snapshot,
                event: nil,
                warning: "\(target.name): \(error.localizedDescription)"
            )
        }
    }

    private func detectSecondaryChange(
        target: WatchTarget,
        previous: TargetSnapshot,
        newStatus: Int,
        newETag: String?,
        newLastModified: Date?,
        newContentHash: String?,
        priorityKeywords: [String]
    ) -> (summary: String, details: [String], matchesKeyword: Bool)? {
        if target.kind == .candidateResultRoute {
            if previous.httpStatus != newStatus && (200...399).contains(newStatus) {
                return (
                    summary: "\(target.name) went live (HTTP \(newStatus))!",
                    details: ["Previously returned HTTP \(previous.httpStatus); now responds with HTTP \(newStatus)."],
                    matchesKeyword: true
                )
            }
            return nil
        }

        var reasons: [String] = []
        if previous.httpStatus != newStatus {
            reasons.append("HTTP status changed from \(previous.httpStatus) to \(newStatus).")
        }
        if let prevDate = previous.httpLastModified, let newDate = newLastModified, newDate > prevDate {
            reasons.append("Server Last-Modified updated to \(newDate.formatted(date: .abbreviated, time: .shortened)).")
        } else if previous.httpLastModified == nil, let newDate = newLastModified {
            reasons.append("Server added Last-Modified header: \(newDate.formatted(date: .abbreviated, time: .shortened)).")
        }
        if let prevETag = previous.etag, let newETag, prevETag != newETag {
            reasons.append("HTTP ETag changed.")
        }
        if let prevHash = previous.contentHash, let newHash = newContentHash, prevHash != newHash {
            reasons.append("Page content changed.")
        }

        guard !reasons.isEmpty else { return nil }
        let summary = "\(target.name) updated"
        let matches = HTMLAnalyzer.containsPriorityKeyword(
            in: [target.name, target.urlString] + reasons,
            priorityKeywords: priorityKeywords
        )
        return (summary: summary, details: reasons, matchesKeyword: matches)
    }
}
