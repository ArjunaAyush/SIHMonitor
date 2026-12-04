import Foundation

public enum TargetKind: String, Codable, Sendable, Hashable {
    case homepage
    case problemStatements
    case login
    case candidateResultRoute
    case custom
}

public struct WatchTarget: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public var name: String
    public var urlString: String
    public var kind: TargetKind
    public var isEnabled: Bool
    public var useHeadOnly: Bool

    public init(
        id: String,
        name: String,
        urlString: String,
        kind: TargetKind,
        isEnabled: Bool = true,
        useHeadOnly: Bool = false
    ) {
        self.id = id
        self.name = name
        self.urlString = urlString
        self.kind = kind
        self.isEnabled = isEnabled
        self.useHeadOnly = useHeadOnly
    }
}

public enum SIHCatalog {
    public static let homepageTarget = WatchTarget(
        id: "sih-homepage",
        name: "SIH Homepage",
        urlString: "https://www.sih.gov.in/",
        kind: .homepage
    )

    public static let problemStatementsTarget = WatchTarget(
        id: "sih-2026-ps",
        name: "SIH 2026 Problem Statements",
        urlString: "https://www.sih.gov.in/sih2026PS",
        kind: .problemStatements
    )

    public static let loginTarget = WatchTarget(
        id: "sih-signin",
        name: "SIH Login Portal",
        urlString: "https://www.sih.gov.in/signin",
        kind: .login
    )

    public static let candidateResultTargets: [WatchTarget] = [
        WatchTarget(
            id: "route-sih2026-screening",
            name: "SIH 2026 Screening Result",
            urlString: "https://www.sih.gov.in/sih2026-screening-result",
            kind: .candidateResultRoute,
            useHeadOnly: true
        ),
        WatchTarget(
            id: "route-screeningresult",
            name: "Screening Result Page",
            urlString: "https://www.sih.gov.in/screeningresult",
            kind: .candidateResultRoute,
            useHeadOnly: true
        ),
        WatchTarget(
            id: "route-sih2026",
            name: "SIH 2026 Edition Hub",
            urlString: "https://www.sih.gov.in/sih2026",
            kind: .candidateResultRoute,
            useHeadOnly: true
        ),
        WatchTarget(
            id: "route-sih2026-prescreening",
            name: "SIH 2026 Pre-Screening Result",
            urlString: "https://www.sih.gov.in/sih2026-prescreening-result",
            kind: .candidateResultRoute,
            useHeadOnly: true
        ),
        WatchTarget(
            id: "route-sih2026-finale",
            name: "SIH 2026 Grand Finale Result",
            urlString: "https://www.sih.gov.in/sih2026/sih2026-grand-finale-result",
            kind: .candidateResultRoute,
            useHeadOnly: true
        )
    ]

    public static let defaultPriorityKeywords: [String] = [
        "result",
        "shortlist",
        "screening",
        "batch",
        "nodal",
        "finale",
        "winner",
        "merit"
    ]
}

public struct TeamWatchlistProfile: Codable, Sendable, Equatable {
    public var teamID: String
    public var teamName: String
    public var collegeName: String
    public var problemStatementID: String
    public var secondProblemStatementID: String

    public init(
        teamID: String = "",
        teamName: String = "",
        collegeName: String = "",
        problemStatementID: String = "",
        secondProblemStatementID: String = ""
    ) {
        self.teamID = teamID
        self.teamName = teamName
        self.collegeName = collegeName
        self.problemStatementID = problemStatementID
        self.secondProblemStatementID = secondProblemStatementID
    }

    enum CodingKeys: String, CodingKey {
        case teamID, teamName, collegeName, problemStatementID, secondProblemStatementID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        teamID = try container.decodeIfPresent(String.self, forKey: .teamID) ?? ""
        teamName = try container.decodeIfPresent(String.self, forKey: .teamName) ?? ""
        collegeName = try container.decodeIfPresent(String.self, forKey: .collegeName) ?? ""
        problemStatementID = try container.decodeIfPresent(String.self, forKey: .problemStatementID) ?? ""
        secondProblemStatementID = try container.decodeIfPresent(String.self, forKey: .secondProblemStatementID) ?? ""
    }

    public var activeSearchTerms: [String] {
        var result: [String] = []
        var seen = Set<String>()
        for raw in [teamID, teamName, collegeName, problemStatementID, secondProblemStatementID] {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed.lowercased()).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }
}

public struct MarqueeAnnouncement: Codable, Sendable, Equatable, Hashable {
    public let text: String
    public let href: String

    public init(text: String, href: String) {
        self.text = text
        self.href = href
    }
}

public struct BannerItem: Codable, Sendable, Equatable, Hashable {
    public let imagePath: String
    public let linkHref: String?
    public let altText: String

    public init(imagePath: String, linkHref: String?, altText: String) {
        self.imagePath = imagePath
        self.linkHref = linkHref
        self.altText = altText
    }
}

public struct LinkItem: Codable, Sendable, Equatable, Hashable {
    public let title: String
    public let href: String

    public init(title: String, href: String) {
        self.title = title
        self.href = href
    }
}

public struct HomepageSnapshot: Codable, Sendable, Equatable {
    public let normalizedHTMLHash: String
    public let marqueeItems: [MarqueeAnnouncement]
    public let bannerAssets: [BannerItem]
    public let relevantLinks: [LinkItem]
    public let discoveredAssetPaths: [String]

    public init(
        normalizedHTMLHash: String,
        marqueeItems: [MarqueeAnnouncement],
        bannerAssets: [BannerItem],
        relevantLinks: [LinkItem],
        discoveredAssetPaths: [String]
    ) {
        self.normalizedHTMLHash = normalizedHTMLHash
        self.marqueeItems = marqueeItems
        self.bannerAssets = bannerAssets
        self.relevantLinks = relevantLinks
        self.discoveredAssetPaths = discoveredAssetPaths
    }
}

public struct TargetSnapshot: Codable, Sendable, Equatable, Identifiable {
    public var id: String { targetID }
    public let targetID: String
    public let targetName: String
    public let urlString: String
    public let kind: TargetKind
    public let httpStatus: Int
    public let etag: String?
    public let httpLastModified: Date?
    public let contentHash: String?
    public let byteCount: Int?
    public let lastCheckedAt: Date
    public let lastChangedAt: Date?
    public let errorDescription: String?

    public init(
        targetID: String,
        targetName: String,
        urlString: String,
        kind: TargetKind,
        httpStatus: Int,
        etag: String? = nil,
        httpLastModified: Date? = nil,
        contentHash: String? = nil,
        byteCount: Int? = nil,
        lastCheckedAt: Date,
        lastChangedAt: Date? = nil,
        errorDescription: String? = nil
    ) {
        self.targetID = targetID
        self.targetName = targetName
        self.urlString = urlString
        self.kind = kind
        self.httpStatus = httpStatus
        self.etag = etag
        self.httpLastModified = httpLastModified
        self.contentHash = contentHash
        self.byteCount = byteCount
        self.lastCheckedAt = lastCheckedAt
        self.lastChangedAt = lastChangedAt
        self.errorDescription = errorDescription
    }
}

public struct AssetTimestampSnapshot: Codable, Sendable, Equatable {
    public let assetPath: String
    public let lastModified: Date

    public init(assetPath: String, lastModified: Date) {
        self.assetPath = assetPath
        self.lastModified = lastModified
    }
}

public struct ChangeEvent: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let detectedAt: Date
    public let targetID: String
    public let targetName: String
    public let urlString: String
    public let summary: String
    public let details: [String]
    public let matchesPriorityKeyword: Bool
    public let matchedTerms: [String]
    public let serverTimestamp: Date?

    public init(
        id: UUID = UUID(),
        detectedAt: Date,
        targetID: String,
        targetName: String,
        urlString: String,
        summary: String,
        details: [String],
        matchesPriorityKeyword: Bool,
        matchedTerms: [String] = [],
        serverTimestamp: Date? = nil
    ) {
        self.id = id
        self.detectedAt = detectedAt
        self.targetID = targetID
        self.targetName = targetName
        self.urlString = urlString
        self.summary = summary
        self.details = details
        self.matchesPriorityKeyword = matchesPriorityKeyword
        self.matchedTerms = matchedTerms
        self.serverTimestamp = serverTimestamp
    }

    enum CodingKeys: String, CodingKey {
        case id, detectedAt, targetID, targetName, urlString, summary, details
        case matchesPriorityKeyword, matchedTerms, serverTimestamp
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        detectedAt = try container.decode(Date.self, forKey: .detectedAt)
        targetID = try container.decode(String.self, forKey: .targetID)
        targetName = try container.decode(String.self, forKey: .targetName)
        urlString = try container.decode(String.self, forKey: .urlString)
        summary = try container.decode(String.self, forKey: .summary)
        details = try container.decode([String].self, forKey: .details)
        matchesPriorityKeyword = try container.decode(Bool.self, forKey: .matchesPriorityKeyword)
        matchedTerms = try container.decodeIfPresent([String].self, forKey: .matchedTerms) ?? []
        serverTimestamp = try container.decodeIfPresent(Date.self, forKey: .serverTimestamp)
    }

    public func formatShareableMessage() -> String {
        var lines: [String] = []
        let header = matchesPriorityKeyword
            ? "🚨 *SIH Result / Priority Update!*"
            : "📢 *SIH Website Update Detected*"
        lines.append(header)
        lines.append("• *Page:* \(targetName)")
        lines.append("• *Detected:* \(detectedAt.formatted(date: .abbreviated, time: .shortened))")
        lines.append("• *Summary:* \(summary)")
        if !matchedTerms.isEmpty {
            lines.append("• *Team / PS Match:* \(matchedTerms.joined(separator: ", "))")
        }
        for detail in details.prefix(4) {
            lines.append("  - \(detail)")
        }
        lines.append("🔗 \(urlString)")
        return lines.joined(separator: "\n")
    }
}

public struct MonitorPersistedState: Codable, Sendable, Equatable {
    public var baselineCapturedAt: Date?
    public var lastSuccessfulCheckAt: Date?
    public var lastDetectedChangeAt: Date?
    public var unreadChangeCount: Int
    public var latestServerAsset: AssetTimestampSnapshot?
    public var homepageSnapshot: HomepageSnapshot?
    public var targetSnapshots: [String: TargetSnapshot]
    public var changeHistory: [ChangeEvent]

    public init(
        baselineCapturedAt: Date? = nil,
        lastSuccessfulCheckAt: Date? = nil,
        lastDetectedChangeAt: Date? = nil,
        unreadChangeCount: Int = 0,
        latestServerAsset: AssetTimestampSnapshot? = nil,
        homepageSnapshot: HomepageSnapshot? = nil,
        targetSnapshots: [String: TargetSnapshot] = [:],
        changeHistory: [ChangeEvent] = []
    ) {
        self.baselineCapturedAt = baselineCapturedAt
        self.lastSuccessfulCheckAt = lastSuccessfulCheckAt
        self.lastDetectedChangeAt = lastDetectedChangeAt
        self.unreadChangeCount = unreadChangeCount
        self.latestServerAsset = latestServerAsset
        self.homepageSnapshot = homepageSnapshot
        self.targetSnapshots = targetSnapshots
        self.changeHistory = changeHistory
    }
}

public enum MenuBarDisplayMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case iconAndDate
    case iconAndRelative
    case iconOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .iconAndDate: "Icon + Date"
        case .iconAndRelative: "Icon + Relative Age"
        case .iconOnly: "Icon Only"
        }
    }
}

public struct MonitorPreferences: Codable, Sendable, Equatable {
    public var checkIntervalSeconds: TimeInterval
    public var notificationsEnabled: Bool
    public var priorityKeywordsOnly: Bool
    public var priorityKeywords: [String]
    public var monitorProblemStatements: Bool
    public var monitorLoginPortal: Bool
    public var monitorCandidateResultRoutes: Bool
    public var customTargets: [WatchTarget]
    public var menuBarDisplayMode: MenuBarDisplayMode
    public var watchlistProfile: TeamWatchlistProfile

    public init(
        checkIntervalSeconds: TimeInterval = 900,
        notificationsEnabled: Bool = true,
        priorityKeywordsOnly: Bool = false,
        priorityKeywords: [String] = SIHCatalog.defaultPriorityKeywords,
        monitorProblemStatements: Bool = true,
        monitorLoginPortal: Bool = true,
        monitorCandidateResultRoutes: Bool = true,
        customTargets: [WatchTarget] = [],
        menuBarDisplayMode: MenuBarDisplayMode = .iconAndDate,
        watchlistProfile: TeamWatchlistProfile = TeamWatchlistProfile()
    ) {
        self.checkIntervalSeconds = checkIntervalSeconds
        self.notificationsEnabled = notificationsEnabled
        self.priorityKeywordsOnly = priorityKeywordsOnly
        self.priorityKeywords = priorityKeywords
        self.monitorProblemStatements = monitorProblemStatements
        self.monitorLoginPortal = monitorLoginPortal
        self.monitorCandidateResultRoutes = monitorCandidateResultRoutes
        self.customTargets = customTargets
        self.menuBarDisplayMode = menuBarDisplayMode
        self.watchlistProfile = watchlistProfile
    }

    enum CodingKeys: String, CodingKey {
        case checkIntervalSeconds, notificationsEnabled, priorityKeywordsOnly
        case priorityKeywords, monitorProblemStatements, monitorLoginPortal
        case monitorCandidateResultRoutes, customTargets, menuBarDisplayMode
        case watchlistProfile
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        checkIntervalSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .checkIntervalSeconds) ?? 900
        notificationsEnabled = try container.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true
        priorityKeywordsOnly = try container.decodeIfPresent(Bool.self, forKey: .priorityKeywordsOnly) ?? false
        priorityKeywords = try container.decodeIfPresent([String].self, forKey: .priorityKeywords) ?? SIHCatalog.defaultPriorityKeywords
        monitorProblemStatements = try container.decodeIfPresent(Bool.self, forKey: .monitorProblemStatements) ?? true
        monitorLoginPortal = try container.decodeIfPresent(Bool.self, forKey: .monitorLoginPortal) ?? true
        monitorCandidateResultRoutes = try container.decodeIfPresent(Bool.self, forKey: .monitorCandidateResultRoutes) ?? true
        customTargets = try container.decodeIfPresent([WatchTarget].self, forKey: .customTargets) ?? []
        menuBarDisplayMode = try container.decodeIfPresent(MenuBarDisplayMode.self, forKey: .menuBarDisplayMode) ?? .iconAndDate
        watchlistProfile = try container.decodeIfPresent(TeamWatchlistProfile.self, forKey: .watchlistProfile) ?? TeamWatchlistProfile()
    }

    public func activeSecondaryTargets() -> [WatchTarget] {
        var targets: [WatchTarget] = []
        if monitorProblemStatements {
            targets.append(SIHCatalog.problemStatementsTarget)
        }
        if monitorLoginPortal {
            targets.append(SIHCatalog.loginTarget)
        }
        if monitorCandidateResultRoutes {
            targets.append(contentsOf: SIHCatalog.candidateResultTargets)
        }
        targets.append(contentsOf: customTargets.filter(\.isEnabled))
        return targets
    }
}
