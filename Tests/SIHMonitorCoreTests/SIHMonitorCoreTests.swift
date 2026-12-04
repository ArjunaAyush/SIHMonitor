import AppKit
import Foundation
import PDFKit
@testable import SIHMonitorCore
import Testing

@Suite("HTML Analyzer")
struct HTMLAnalyzerTests {
    @Test("Normalizing strips CSRF tokens and HTML comments without false diffs")
    func normalizationIgnoresCSRFTokensAndComments() {
        let htmlA = """
        <!doctype html>
        <html>
        <head>
            <meta name="csrf-token" content="TOKEN_ONE_AAA">
        </head>
        <body>
            <!-- <a href="/old-2022">Old Commented Notice</a> -->
            <marquee id="scroll_news"><a href="javascript:void(0)">Deadline extended to 09 Oct 2026</a></marquee>
            <input type="hidden" name="_token" value="FORM_TOKEN_111" autocomplete="off">
        </body>
        </html>
        """

        let htmlB = """
        <!doctype html>
        <html>
        <head>
            <meta name="csrf-token" content="TOKEN_TWO_BBB">
        </head>
        <body>
            <!-- changed comment only -->
            <marquee id="scroll_news"><a href="javascript:void(0)">Deadline extended to   09 Oct 2026</a></marquee>
            <input type="hidden" name="_token" value="FORM_TOKEN_222" autocomplete="off">
        </body>
        </html>
        """

        let snapA = HTMLAnalyzer.parseHomepage(html: htmlA)
        let snapB = HTMLAnalyzer.parseHomepage(html: htmlB)

        #expect(snapA.normalizedHTMLHash == snapB.normalizedHTMLHash)
        #expect(snapA.marqueeItems == [MarqueeAnnouncement(text: "Deadline extended to 09 Oct 2026", href: "javascript:void(0)")])
    }

    @Test("Homepage diff flags added result announcements and banners")
    func homepageDiffFlagsAddedResultAnnouncementsAndBanners() throws {
        let baselineHTML = """
        <html>
        <head><meta name="csrf-token" content="abc"></head>
        <body>
            <marquee id="scroll_news">
                <a href="javascript:void(0)">Team Nomination deadline extended to 09 Oct 2026.</a>
            </marquee>
            <div class="carousel-item active">
                <img src="/img1/slider2026/sih-important-announcement-2026.png" alt="Slide One">
            </div>
            <a href="/sih2026PS">Problem Statements</a>
        </body>
        </html>
        """

        let updatedHTML = """
        <html>
        <head><meta name="csrf-token" content="xyz"></head>
        <body>
            <marquee id="scroll_news">
                <a href="/sih2026-screening-result">SIH 2026 Screening Result Batch 1 Declared!</a>
                <a href="javascript:void(0)">Team Nomination deadline extended to 09 Oct 2026.</a>
            </marquee>
            <div class="carousel-item active">
                <img src="/img1/slider2026/sih-important-announcement-2026.png" alt="Slide One">
            </div>
            <div class="carousel-item">
                <a href="/sih2026-screening-result"><img src="/img1/slider2026/sih2026-screening-banner.png" alt="Results"></a>
            </div>
            <a href="/sih2026PS">Problem Statements</a>
            <a href="/sih2026-screening-result">View Screening Result</a>
        </body>
        </html>
        """

        let prev = HTMLAnalyzer.parseHomepage(html: baselineHTML)
        let curr = HTMLAnalyzer.parseHomepage(html: updatedHTML)

        let diff = try #require(
            HTMLAnalyzer.diffHomepage(
                previous: prev,
                current: curr,
                priorityKeywords: SIHCatalog.defaultPriorityKeywords
            )
        )

        #expect(diff.matchesPriorityKeyword)
        #expect(diff.summary.contains("Announcement ticker updated"))
        #expect(diff.details.contains { $0.contains("SIH 2026 Screening Result Batch 1 Declared!") })
        #expect(diff.details.contains { $0.contains("sih2026-screening-banner.png") })
    }

    @Test("Parses standard HTTP Last-Modified headers", arguments: [
        "Wed, 18 Nov 2026 05:03:01 GMT",
        "Thu, 26 Nov 2026 12:00:00 GMT"
    ])
    func parsesHTTPDates(headerValue: String) throws {
        let date = try #require(HTMLAnalyzer.parseHTTPDate(headerValue))
        #expect(date.timeIntervalSince1970 > 1_700_000_000)
    }
}

private actor MockHTTPClient: HTTPClient {
    private var responses: [String: Result<HTTPResponsePayload, Error>]

    init(responses: [String: Result<HTTPResponsePayload, Error>]) {
        self.responses = responses
    }

    func setResponse(for key: String, result: Result<HTTPResponsePayload, Error>) {
        responses[key] = result
    }

    func fetch(url: URL, method: String) async throws -> HTTPResponsePayload {
        let entry = responses["\(method) \(url.absoluteString)"] ?? responses[url.absoluteString]
        guard let entry else {
            return HTTPResponsePayload(statusCode: 404, headers: [:], body: Data())
        }
        return try entry.get()
    }
}

@Suite("SIH Check Service")
struct SIHCheckServiceTests {
    @Test("End-to-end change lifecycle")
    func endToEndChangeLifecycle() async throws {
        let baseHTML = """
        <html>
        <head><meta name="csrf-token" content="CSRF_1"></head>
        <body>
            <marquee id="scroll_news"><a href="javascript:void(0)">Submission deadline 09 Oct 2026</a></marquee>
            <div class="carousel-item active"><img src="/img1/slider2026/banner1.png" alt="One"></div>
        </body>
        </html>
        """

        let rotatedTokenHTML = baseHTML.replacingOccurrences(of: "CSRF_1", with: "CSRF_2")

        let client = MockHTTPClient(responses: [
            "GET https://www.sih.gov.in/": .success(
                HTTPResponsePayload(statusCode: 200, headers: ["Cache-Control": "no-cache"], body: Data(baseHTML.utf8))
            ),
            "HEAD https://www.sih.gov.in/robots.txt": .success(
                HTTPResponsePayload(statusCode: 200, headers: ["Last-Modified": "Wed, 18 Nov 2026 05:03:01 GMT"], body: Data())
            ),
            "HEAD https://www.sih.gov.in/img1/slider2026/banner1.png": .success(
                HTTPResponsePayload(statusCode: 200, headers: ["Last-Modified": "Wed, 18 Nov 2026 05:02:52 GMT"], body: Data())
            ),
            "GET https://www.sih.gov.in/sih2026PS": .success(
                HTTPResponsePayload(statusCode: 200, headers: [:], body: Data("<html>PS</html>".utf8))
            ),
            "GET https://www.sih.gov.in/signin": .success(
                HTTPResponsePayload(statusCode: 200, headers: [:], body: Data("<html>Login</html>".utf8))
            )
        ])

        let service = SIHCheckService(client: client)
        let prefs = MonitorPreferences()
        let t0 = Date(timeIntervalSince1970: 1_795_600_000)

        let run1 = await service.performCheck(previousState: MonitorPersistedState(), preferences: prefs, now: t0)
        #expect(run1.outcome == .baselineCaptured)
        #expect(run1.updatedState.lastDetectedChangeAt == nil)
        #expect(run1.updatedState.unreadChangeCount == 0)
        #expect(run1.updatedState.latestServerAsset?.assetPath == "/robots.txt")

        await client.setResponse(
            for: "GET https://www.sih.gov.in/",
            result: .success(HTTPResponsePayload(statusCode: 200, headers: [:], body: Data(rotatedTokenHTML.utf8)))
        )
        let t1 = t0.addingTimeInterval(900)
        let run2 = await service.performCheck(previousState: run1.updatedState, preferences: prefs, now: t1)
        #expect(run2.outcome == .noChanges)
        #expect(run2.updatedState.unreadChangeCount == 0)

        await client.setResponse(
            for: "HEAD https://www.sih.gov.in/sih2026-screening-result",
            result: .success(HTTPResponsePayload(statusCode: 200, headers: [:], body: Data()))
        )
        await client.setResponse(
            for: "HEAD https://www.sih.gov.in/robots.txt",
            result: .success(HTTPResponsePayload(statusCode: 200, headers: ["Last-Modified": "Thu, 26 Nov 2026 09:00:00 GMT"], body: Data()))
        )
        let t2 = t1.addingTimeInterval(900)
        let run3 = await service.performCheck(previousState: run2.updatedState, preferences: prefs, now: t2)

        guard case .changesDetected(let events) = run3.outcome else {
            Issue.record("Expected changesDetected outcome, got \(String(describing: run3.outcome))")
            return
        }

        #expect(events.count == 2)
        #expect(run3.updatedState.lastDetectedChangeAt == t2)
        #expect(run3.updatedState.unreadChangeCount == 2)
        #expect(events.contains { $0.targetID == "route-sih2026-screening" && $0.matchesPriorityKeyword })
        #expect(events.contains { $0.targetID == "sih-server-assets" })
    }

    @Test("Offline error preserves previous state")
    func offlineErrorPreservesPreviousState() async {
        let client = MockHTTPClient(responses: [
            "GET https://www.sih.gov.in/": .failure(URLError(.notConnectedToInternet))
        ])
        let service = SIHCheckService(client: client)
        let baselineDate = Date(timeIntervalSince1970: 1_795_600_000)
        let previous = MonitorPersistedState(baselineCapturedAt: baselineDate, lastSuccessfulCheckAt: baselineDate)

        let result = await service.performCheck(
            previousState: previous,
            preferences: MonitorPreferences(),
            now: baselineDate.addingTimeInterval(600)
        )
        guard case .failed(let message, let isTransient) = result.outcome else {
            Issue.record("Expected failed outcome")
            return
        }
        #expect(message.contains("sih.gov.in"))
        #expect(isTransient)
        #expect(result.updatedState.baselineCapturedAt == baselineDate)
    }

    @Test("Server 503 marks failure as transient for backoff")
    func server503MarksFailureAsTransientForBackoff() async {
        let client = MockHTTPClient(responses: [
            "GET https://www.sih.gov.in/": .success(
                HTTPResponsePayload(statusCode: 503, headers: [:], body: Data())
            )
        ])
        let service = SIHCheckService(client: client)
        let result = await service.performCheck(
            previousState: MonitorPersistedState(),
            preferences: MonitorPreferences(),
            now: .now
        )
        guard case .failed(let message, let isTransient) = result.outcome else {
            Issue.record("Expected transient failed outcome")
            return
        }
        #expect(isTransient)
        #expect(message.contains("503"))
    }
}

@Suite("Result Content Scanner")
struct ResultContentScannerTests {
    @Test("Scans HTML and PDF for team and problem statement matches")
    func scansHTMLAndPDFForTeamAndPSMatches() throws {
        let profile = TeamWatchlistProfile(
            teamID: "99887",
            teamName: "Team Quantum",
            collegeName: "NIT Trichy",
            problemStatementID: "SIH26104",
            secondProblemStatementID: "SIH26215"
        )
        #expect(profile.activeSearchTerms == ["99887", "Team Quantum", "NIT Trichy", "SIH26104", "SIH26215"])

        let html = """
        <html><body>
            <table><tr><td>SIH26215</td><td>Team Quantum</td><td>NIT Trichy</td></tr></table>
            <a href="/letters/2026/batch1.pdf">Batch 1 PDF</a>
        </body></html>
        """
        let htmlMatches = ResultContentScanner.scanHTML(
            html,
            terms: profile.activeSearchTerms
        )
        #expect(htmlMatches == ["Team Quantum", "NIT Trichy", "SIH26215"])

        let pdfURLs = ResultContentScanner.extractPDFURLs(
            from: html,
            baseURL: URL(string: "https://www.sih.gov.in/")!
        )
        #expect(pdfURLs.map(\.absoluteString) == ["https://www.sih.gov.in/letters/2026/batch1.pdf"])

        // Create a real in-memory PDF via CoreGraphics and verify PDFKit extraction
        let pdfData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 400, height: 200)
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            Issue.record("Failed creating CGContext for PDF test")
            return
        }
        context.beginPDFPage(nil)
        let nsContext = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsContext
        NSAttributedString(string: "Shortlisted Team 99887 - SIH26104").draw(at: NSPoint(x: 20, y: 100))
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()

        let pdfMatches = ResultContentScanner.scanPDF(
            data: pdfData as Data,
            terms: ["99887", "SIH26104", "OtherTeam"]
        )
        #expect(pdfMatches == ["99887", "SIH26104"])
    }

    @Test("Formats shareable WhatsApp team alert message")
    func formatsShareableWhatsAppTeamAlertMessage() {
        let event = ChangeEvent(
            detectedAt: Date(timeIntervalSince1970: 1_795_600_000),
            targetID: "route-sih2026-screening",
            targetName: "SIH 2026 Screening Result",
            urlString: "https://www.sih.gov.in/sih2026-screening-result",
            summary: "SIH 2026 Screening Result went live (HTTP 200)!",
            details: ["Watchlist match found: 99887"],
            matchesPriorityKeyword: true,
            matchedTerms: ["99887"]
        )
        let text = event.formatShareableMessage()
        #expect(text.contains("SIH Result / Priority Update"))
        #expect(text.contains("99887"))
        #expect(text.contains("https://www.sih.gov.in/sih2026-screening-result"))
    }
}

@Suite("Persistence Store")
struct PersistenceStoreTests {
    @Test("Persists and reloads state and preferences")
    func persistsAndReloadsStateAndPreferences() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SIHMonitorTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = PersistenceStore(directoryURL: tempDir)
        let now = Date(timeIntervalSince1970: 1_795_650_000)

        var state = MonitorPersistedState()
        state.baselineCapturedAt = now
        state.lastDetectedChangeAt = now
        state.unreadChangeCount = 3

        var prefs = MonitorPreferences()
        prefs.checkIntervalSeconds = 300
        prefs.menuBarDisplayMode = .iconAndRelative

        try store.saveState(state)
        try store.savePreferences(prefs)

        let loadedState = store.loadState()
        let loadedPrefs = store.loadPreferences()

        #expect(loadedState.baselineCapturedAt == now)
        #expect(loadedState.unreadChangeCount == 3)
        #expect(loadedPrefs.checkIntervalSeconds == 300)
        #expect(loadedPrefs.menuBarDisplayMode == .iconAndRelative)
    }
}
