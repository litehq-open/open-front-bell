import Foundation

/// What the app knows about itself when a check starts.
public struct SelfCheckInput: Sendable {
    public var companies: [Company]
    /// True when the companies come from a connected system.
    public var isConnected: Bool
    public var pinSet: Bool
    public var bellAccountSaved: Bool
    public var waitingDetails: Bool
    public var lastContact: Date?

    public init(
        companies: [Company], isConnected: Bool, pinSet: Bool, bellAccountSaved: Bool,
        waitingDetails: Bool, lastContact: Date?
    ) {
        self.companies = companies
        self.isConnected = isConnected
        self.pinSet = pinSet
        self.bellAccountSaved = bellAccountSaved
        self.waitingDetails = waitingDetails
        self.lastContact = lastContact
    }
}

/// One finished check. The company names are for the owner's screen only and
/// never go into the file.
public struct SelfCheckResult: Equatable, Sendable {
    public let report: SelfCheckReport
    public let namesWithoutBell: [String]
    /// Company names by bell id.
    public let namesByBell: [String: [String]]
}

/// Checks the app by itself at every start and every five minutes, and writes
/// the facts to one file that is replaced whole each time. It asks each bell
/// whether it is there and never rings one.
public actor SelfCheck {
    public static let fileName = "self-check.json"
    public static let interval: Duration = .seconds(300)

    public nonisolated let fileURL: URL
    private let version: AppVersion
    private let time: any TimeSource
    private let read: @Sendable () async -> SelfCheckInput?
    private let askBell: @Sendable (String) async throws -> Void

    /// - Parameters:
    ///   - directory: the folder that holds `own-setup.json`.
    ///   - read: the app's facts now, or nil once the app model is gone.
    ///   - askBell: returns when the bell answered and throws when it did not. Must never ring.
    public init(
        version: AppVersion,
        directory: URL? = nil,
        time: any TimeSource = SystemTime(),
        read: @escaping @Sendable () async -> SelfCheckInput?,
        askBell: @escaping @Sendable (String) async throws -> Void
    ) {
        self.version = version
        self.fileURL = AppSupport.file(named: Self.fileName, directory: directory)
        self.time = time
        self.read = read
        self.askBell = askBell
    }

    /// Checks at once, then every five minutes until cancelled.
    public func run() async {
        while !Task.isCancelled {
            guard await check() != nil else { return }
            do { try await time.sleep(for: Self.interval) } catch { return }
        }
    }

    /// Runs one check and replaces the file. A file that cannot be written never
    /// stops the app or hides the result.
    @discardableResult
    public func check() async -> SelfCheckResult? {
        guard let input = await read() else { return nil }
        var ids: [String] = []
        var namesByBell: [String: [String]] = [:]
        var namesWithoutBell: [String] = []
        for company in input.companies {
            guard let id = company.bellID, !id.isEmpty else {
                namesWithoutBell.append(company.name)
                continue
            }
            if namesByBell[id] == nil { ids.append(id) }
            namesByBell[id, default: []].append(company.name)
        }
        let bells = await ask(ids, source: input.isConnected ? .connected : .own)
        // After a restart without a connection, the last known contact still counts.
        let lastContact = input.isConnected ? input.lastContact ?? savedReport()?.lastContact : nil
        let report = SelfCheckReport(
            time: time.now(),
            version: version,
            companies: input.companies.count,
            companiesWithoutBell: namesWithoutBell.count,
            pinSet: input.pinSet,
            bellAccountSaved: input.bellAccountSaved,
            waitingDetails: input.waitingDetails,
            lastContact: lastContact,
            bells: bells
        )
        try? write(report)
        return SelfCheckResult(report: report, namesWithoutBell: namesWithoutBell, namesByBell: namesByBell)
    }

    /// The report in the file, if there is a readable one.
    public func savedReport() -> SelfCheckReport? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SelfCheckReport.self, from: data)
    }

    /// Asks every bell at once, so one silent bell does not hold up the others.
    private func ask(_ ids: [String], source: SelfCheckReport.BellSource) async -> [SelfCheckReport.Bell] {
        let askBell = askBell
        return await withTaskGroup(of: (Int, SelfCheckReport.Bell).self) { group in
            for (index, id) in ids.enumerated() {
                group.addTask {
                    let clock = ContinuousClock()
                    let start = clock.now
                    var answered = true
                    do { try await askBell(id) } catch { answered = false }
                    let taken = start.duration(to: clock.now).components
                    let milliseconds = Int(taken.seconds) * 1000 + Int(taken.attoseconds / 1_000_000_000_000_000)
                    return (index, SelfCheckReport.Bell(
                        id: id, source: source, answered: answered, milliseconds: milliseconds
                    ))
                }
            }
            var found: [(Int, SelfCheckReport.Bell)] = []
            for await bell in group { found.append(bell) }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private func write(_ report: SelfCheckReport) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(report)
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
