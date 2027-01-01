import Foundation

/// Keeps the last good settings on disk so the first screen and bells still
/// work when the connection is down.
public actor SettingsStore {
    private let fileURL: URL
    private var loaded = false
    private var cached: DoorSettings?
    private var generation = 0
    private var refreshSequence = 0

    public init(directory: URL? = nil) {
        self.fileURL = AppSupport.file(named: AppSupport.settingsFileName, directory: directory)
    }

    /// The last good settings, from memory or disk.
    public var settings: DoorSettings? {
        loadIfNeeded()
        return cached
    }

    /// Asks the system for settings. When the connection is down the last good
    /// copy is returned. Settings that break the guide's limits are refused and
    /// the old copy is kept.
    public func refresh(using client: SystemClient) async throws -> DoorSettings? {
        loadIfNeeded()
        let startGeneration = generation
        refreshSequence += 1
        let startSequence = refreshSequence
        do {
            let response = try await client.settings()
            guard generation == startGeneration, refreshSequence == startSequence else {
                return cached
            }
            guard let newSettings = response else {
                return cached
            }
            guard SettingsRules.isValid(newSettings) else {
                throw SystemError.invalid
            }
            try save(newSettings)
            return newSettings
        } catch SystemError.unavailable {
            return cached
        } catch SystemError.tooMany {
            return cached
        }
    }

    public func forget() {
        generation += 1
        loaded = true
        cached = nil
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let stored = try JSONDecoder().decode(DoorSettings.self, from: data)
            guard SettingsRules.isValid(stored) else { throw SystemError.invalid }
            cached = stored
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            cached = nil
        }
    }

    private func save(_ newSettings: DoorSettings) throws {
        // In memory first: the client already knows these settings by their ETag and
        // will not get them again, so a full disk must not keep them from the door.
        cached = newSettings
        loaded = true
        let data = try JSONEncoder().encode(newSettings)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }
}
