import Foundation

public enum OwnSetupError: Error, Equatable, Sendable {
    case invalid
    case unsupportedVersion(Int)
}

/// Keeps the on-its-own settings in one versioned file. A broken or half-written
/// file is moved aside so set-up starts again without crashing.
public actor OwnSetupStore {
    public static let fileName = "own-setup.json"
    public static let asideFileName = "own-setup.json.aside"

    public nonisolated let fileURL: URL
    public nonisolated let asideURL: URL

    private var loaded = false
    private var cached: OwnSetup?

    public init(directory: URL? = nil) {
        self.fileURL = AppSupport.file(named: Self.fileName, directory: directory)
        self.asideURL = AppSupport.file(named: Self.asideFileName, directory: directory)
    }

    public var setup: OwnSetup? {
        loadIfNeeded()
        return cached
    }

    public func save(_ newSetup: OwnSetup) throws {
        guard newSetup.version == OwnSetup.currentVersion else {
            throw OwnSetupError.unsupportedVersion(newSetup.version)
        }
        guard newSetup.isValid else { throw OwnSetupError.invalid }
        try writeToDisk(newSetup)
        cached = newSetup
        loaded = true
    }

    public func forget() {
        loadIfNeeded()
        let directory = fileURL.deletingLastPathComponent()
        if let logoURL = cached?.logoFileURL(directory: directory) {
            try? FileManager.default.removeItem(at: logoURL)
        }
        cached = nil
        loaded = true
        try? FileManager.default.removeItem(at: fileURL)
        try? FileManager.default.removeItem(at: asideURL)
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let stored = try JSONDecoder().decode(OwnSetup.self, from: data)
            guard stored.version == OwnSetup.currentVersion, stored.isValid else {
                throw OwnSetupError.invalid
            }
            cached = stored
        } catch {
            setAside()
            cached = nil
        }
    }

    private func setAside() {
        let fileManager = FileManager.default
        do {
            if fileManager.fileExists(atPath: asideURL.path) {
                try fileManager.removeItem(at: asideURL)
            }
            try fileManager.moveItem(at: fileURL, to: asideURL)
            excludeFromBackup(asideURL)
        } catch {
            try? fileManager.removeItem(at: fileURL)
        }
    }

    private func writeToDisk(_ setup: OwnSetup) throws {
        let data = try JSONEncoder().encode(setup)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        #if os(iOS)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: fileURL, options: .atomic)
        #endif
        excludeFromBackup(fileURL)
    }

    private func excludeFromBackup(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
