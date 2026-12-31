import Foundation

/// The names the bells had when they were last found, by bell id. The connected
/// system gets them with `health`, so people there can tell two bells apart.
public actor BellNames {
    public static let fileName = "bell-names.json"
    /// The longest name the guide allows.
    static let maxLength = 80

    public nonisolated let fileURL: URL
    private var cached: [String: String]?

    public init(directory: URL? = nil) {
        fileURL = AppSupport.file(named: Self.fileName, directory: directory)
    }

    public func name(for bellID: String) -> String? {
        load()[bellID]
    }

    /// Keeps the names of these bells and leaves the others as they were.
    public func remember(_ bells: [SetupBell]) {
        let before = load()
        var names = before
        for bell in bells {
            let name = bell.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !bell.id.isEmpty, !name.isEmpty else { continue }
            names[bell.id] = String(name.prefix(Self.maxLength))
        }
        guard names != before else { return }
        cached = names
        // Without the file the names are asked from the bells again after a restart.
        try? write(names)
    }

    private func load() -> [String: String] {
        if let cached { return cached }
        let stored = (try? Data(contentsOf: fileURL))
            .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        cached = stored
        return stored
    }

    private func write(_ names: [String: String]) throws {
        let data = try JSONEncoder().encode(names)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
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

public extension HealthScheduler {
    /// Looks at every bell at the same time and reports each with its name, in the order given.
    /// A bell without a saved name, from before names were kept, is asked for it once.
    nonisolated static func report(
        bellIDs: [String],
        names: BellNames,
        askName: @escaping @Sendable (String) async -> String?,
        prepare: @escaping @Sendable (String) async throws -> Void
    ) async -> [BellHealth] {
        await withTaskGroup(of: BellHealth.self) { group in
            for id in bellIDs {
                group.addTask {
                    if await names.name(for: id) == nil, let name = await askName(id) {
                        await names.remember([SetupBell(id: id, name: name)])
                    }
                    let name = await names.name(for: id)
                    return await bellHealth(bellID: id, name: name) { try await prepare(id) }
                }
            }
            var byID: [String: BellHealth] = [:]
            for await health in group { byID[health.bellID] = health }
            return bellIDs.compactMap { byID[$0] }
        }
    }
}
