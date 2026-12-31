import Foundation

/// The app's version and build, read from the bundle and never typed into the code.
public struct AppVersion: Equatable, Sendable {
    public static let unknown = "unknown"

    public let version: String
    public let build: String

    public init(version: String, build: String) {
        self.version = version
        self.build = build
    }

    public init(info: [String: Any]?) {
        version = info?["CFBundleShortVersionString"] as? String ?? Self.unknown
        build = info?["CFBundleVersion"] as? String ?? Self.unknown
    }

    /// For example "Version 1.0 (build 57)".
    public var words: String { "Version \(version) (build \(build))" }
}
