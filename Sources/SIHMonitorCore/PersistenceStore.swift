import Foundation
import OSLog

public struct PersistenceStore: Sendable {
    private let stateURL: URL
    private let preferencesURL: URL
    private static let logger = Logger(subsystem: "com.ayush.SIHMonitor", category: "persistence")

    public init(directoryURL: URL = PersistenceStore.defaultDirectoryURL()) {
        self.stateURL = directoryURL.appendingPathComponent("state.json", isDirectory: false)
        self.preferencesURL = directoryURL.appendingPathComponent("preferences.json", isDirectory: false)
    }

    public static func defaultDirectoryURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("SIHMonitor", isDirectory: true)
    }

    public func loadState() -> MonitorPersistedState {
        load(from: stateURL) ?? MonitorPersistedState()
    }

    public func saveState(_ state: MonitorPersistedState) throws {
        try save(state, to: stateURL)
    }

    public func loadPreferences() -> MonitorPreferences {
        load(from: preferencesURL) ?? MonitorPreferences()
    }

    public func savePreferences(_ preferences: MonitorPreferences) throws {
        try save(preferences, to: preferencesURL)
    }

    private func load<T: Decodable>(from url: URL) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(T.self, from: data)
        } catch {
            Self.logger.error("Failed loading \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func save<T: Encodable>(_ value: T, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }
}
