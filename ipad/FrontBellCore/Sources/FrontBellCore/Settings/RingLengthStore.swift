import Foundation

/// Keeps the iPad's bell duration separate from either mode's setup data.
public actor RingLengthStore {
    public static let fileName = "ring-length.json"
    public static let defaultSeconds = 5
    public static let allowedSeconds = [3, 5, 10]

    public nonisolated let fileURL: URL
    private var cached: Int?

    public init(directory: URL? = nil) {
        self.fileURL = AppSupport.file(named: Self.fileName, directory: directory)
    }

    /// Reads the saved value, or imports the value from an older own-setup file once.
    public func seconds(migrating legacySeconds: Int? = nil) -> Int {
        if let cached { return cached }
        if let data = try? Data(contentsOf: fileURL),
           let value = try? JSONDecoder().decode(Int.self, from: data),
           Self.allowedSeconds.contains(value) {
            cached = value
            return value
        }
        let value = legacySeconds.flatMap { Self.allowedSeconds.contains($0) ? $0 : nil } ?? Self.defaultSeconds
        try? write(value)
        cached = value
        return value
    }

    public func save(_ seconds: Int) throws {
        guard Self.allowedSeconds.contains(seconds) else { throw RingLengthError.invalid }
        try write(seconds)
        cached = seconds
    }

    private func write(_ seconds: Int) throws {
        let data = try JSONEncoder().encode(seconds)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: fileURL, options: .atomic)
        #endif
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}

public enum RingLengthError: Error, Equatable, Sendable {
    case invalid
}
