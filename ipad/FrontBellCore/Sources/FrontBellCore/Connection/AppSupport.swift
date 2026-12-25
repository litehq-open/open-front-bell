import Foundation

/// Where the app keeps its own small files. Tests pass their own directory.
enum AppSupport {
    static let settingsFileName = "settings.json"
    static let outboxFileName = "details.outbox"

    static func directory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("FrontBell", isDirectory: true)
    }

    static func file(named name: String, directory: URL? = nil) -> URL {
        (directory ?? self.directory()).appendingPathComponent(name)
    }
}
