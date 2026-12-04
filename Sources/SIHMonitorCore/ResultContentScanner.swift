import Foundation
import PDFKit

public enum ResultContentScanner {
    /// Scans HTML content for any matching team/college/problem-statement search terms (case-insensitive).
    public static func scanHTML(_ html: String, terms: [String]) -> [String] {
        let activeTerms = normalizedTerms(terms)
        guard !activeTerms.isEmpty else { return [] }

        let withoutComments = HTMLAnalyzer.stripHTMLComments(from: html)
        let plain = withoutComments
            .replacing(/<script\b[^>]*>[\s\S]*?<\/script>/.ignoresCase(), with: " ")
            .replacing(/<style\b[^>]*>[\s\S]*?<\/style>/.ignoresCase(), with: " ")
            .replacing(/<[^>]+>/, with: " ")
            .replacing(/\s+/, with: " ")

        return matchTerms(activeTerms, in: plain)
    }

    /// Extracts text from PDF data via PDFKit and returns all matching search terms (case-insensitive).
    public static func scanPDF(data: Data, terms: [String]) -> [String] {
        let activeTerms = normalizedTerms(terms)
        guard !activeTerms.isEmpty, let document = PDFDocument(data: data) else {
            return []
        }

        var fullText = ""
        for pageIndex in 0..<document.pageCount {
            if let pageString = document.page(at: pageIndex)?.string {
                fullText.append(pageString)
                fullText.append("\n")
            }
        }
        return matchTerms(activeTerms, in: fullText)
    }

    /// Extracts active `.pdf` URLs referenced in HTML, resolved against `baseURL`.
    public static func extractPDFURLs(from html: String, baseURL: URL) -> [URL] {
        let active = HTMLAnalyzer.stripHTMLComments(from: html)
        let pattern = /href=["']([^"']*\.pdf(?:\?[^"']*)?)["']/.ignoresCase()

        var urls: [URL] = []
        var seen = Set<String>()
        for match in active.matches(of: pattern) {
            let raw = String(match.output.1).trimmingCharacters(in: .whitespacesAndNewlines)
            let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.union(.urlPathAllowed)) ?? raw
            if let resolved = URL(string: encoded, relativeTo: baseURL)?.absoluteURL,
               seen.insert(resolved.absoluteString).inserted {
                urls.append(resolved)
            }
        }
        return urls
    }

    private static func normalizedTerms(_ terms: [String]) -> [String] {
        terms
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func matchTerms(_ terms: [String], in text: String) -> [String] {
        let lowered = text.lowercased()
        return terms.filter { lowered.contains($0.lowercased()) }
    }
}
