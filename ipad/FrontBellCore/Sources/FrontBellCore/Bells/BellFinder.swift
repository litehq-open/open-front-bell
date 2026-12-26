import Foundation

/// Finds Tapo H100 bells on the building's own Wi-Fi without asking for the
/// multicast permission.
///
/// It asks every address of each local subnet (a subnet larger than a /22 is
/// cut to a /22; 32 addresses are asked at a time, 400 ms each) with the Tapo
/// `discover` request. Only addresses that answer like a Tapo device are ever
/// sent the account hash during sign-in. Nothing is ever sent off the local
/// network.
///
/// Found bell ids and their addresses are saved in KeyStorage, so a later call
/// can go straight to the saved address and only search again when that
/// address no longer answers.
public final class BellFinder: Sendable {
    public static let probeTimeout: TimeInterval = 0.4
    public static let maximumConcurrentProbes = 32
    static let discoverBody = Data(
        "{\"method\":\"login\",\"params\":{\"sub_method\":\"discover\"}}".utf8)

    private let account: TapoAccount
    private let transport: any TapoTransport
    private let time: any TimeSource
    private let localNetwork: any LocalNetworkProviding
    private let port: UInt16
    private let book: TapoBellBook

    public init(
        account: TapoAccount,
        keyStorage: any KeyStorage,
        transport: any TapoTransport = URLSessionTapoTransport(),
        time: any TimeSource = SystemTime(),
        localNetwork: any LocalNetworkProviding = SystemLocalNetwork(),
        port: UInt16 = 80
    ) {
        self.account = account
        self.transport = transport
        self.time = time
        self.localNetwork = localNetwork
        self.port = port
        self.book = TapoBellBook(storage: keyStorage)
    }

    public func savedBells() async throws -> [SavedBell] {
        try await book.savedBells()
    }

    public func savedAddress(for bellID: String) async throws -> TapoAddress? {
        try await book.address(for: bellID)
    }

    public func remember(bellID: String, address: TapoAddress) async throws {
        try await book.remember(id: bellID, address: address)
    }

    public func forget(bellID: String) async throws {
        try await book.forget(id: bellID)
    }

    /// Asks every local address, signs in to those that answer like a Tapo
    /// device, keeps the H100 bells, and saves each bell's id and address.
    public func discover(deadline: Date? = nil) async throws -> [TapoBell] {
        let candidates = BellScanner.addresses(for: localNetwork.subnets(), port: port)
        let probes = await probeAll(candidates, deadline: deadline)
        let klapAddresses = probes.filter { $0.kind == .klap }.map(\.address)
        let lockedSeen = probes.contains { $0.kind == .tpap }

        if klapAddresses.isEmpty {
            if lockedSeen { throw TapoBellError.locked }
            return []
        }

        var bells: [TapoBell] = []
        var errors: [TapoBellError] = []
        var signedInOtherModel = false

        for candidate in klapAddresses {
            if let deadline, time.now() >= deadline { break }
            let timeout = remaining(deadline: deadline, fallback: 5)
            guard timeout > 0 else { break }

            let connection = TapoConnection(
                address: candidate, account: account, transport: transport, time: time)
            do {
                try await connection.signIn(timeout: timeout)
                let infoTimeout = remaining(deadline: deadline, fallback: timeout)
                guard infoTimeout > 0 else { break }
                let info = try await TapoBell.fetchInfo(
                    connection: connection, timeout: infoTimeout)
                if info.model.uppercased().hasPrefix("H100") {
                    let soundsTimeout = remaining(deadline: deadline, fallback: timeout)
                    let sounds: [String]
                    if soundsTimeout > 0,
                       let fetched = try? await TapoBell.fetchSounds(
                           connection: connection, timeout: soundsTimeout) {
                        sounds = fetched
                    } else {
                        sounds = TapoBell.standardSounds
                    }
                    let bell = TapoBell(
                        address: candidate, connection: connection, info: info, sounds: sounds)
                    try await book.remember(id: info.id, address: candidate)
                    bells.append(bell)
                } else {
                    signedInOtherModel = true
                }
            } catch let error as TapoBellError {
                errors.append(error)
            } catch {
                errors.append(.noAnswer)
            }
        }

        if !bells.isEmpty { return bells }
        if errors.contains(.wrongSignIn) { throw TapoBellError.wrongSignIn }
        if lockedSeen || errors.contains(.locked) { throw TapoBellError.locked }
        if let error = errors.first {
            // A Tapo device answered but could not be used. Say why rather
            // than pretending the network was empty.
            if !signedInOtherModel { throw error }
        }
        return []
    }

    /// Searches the local network once for the bell with this id, saves its
    /// new address and returns it. Used when a saved address no longer answers.
    public func relocate(bellID: String, deadline: Date? = nil) async throws -> TapoAddress? {
        let candidates = BellScanner.addresses(for: localNetwork.subnets(), port: port)
        let probes = await probeAll(candidates, deadline: deadline)
        let klapAddresses = probes.filter { $0.kind == .klap }.map(\.address)
        let lockedSeen = probes.contains { $0.kind == .tpap }

        var wrongSignInSeen = false
        var lastError: TapoBellError?

        for candidate in klapAddresses {
            if let deadline, time.now() >= deadline { break }
            let timeout = remaining(deadline: deadline, fallback: 5)
            guard timeout > 0 else { break }

            let connection = TapoConnection(
                address: candidate, account: account, transport: transport, time: time)
            do {
                try await connection.signIn(timeout: timeout)
                let infoTimeout = remaining(deadline: deadline, fallback: timeout)
                guard infoTimeout > 0 else { break }
                let info = try await TapoBell.fetchInfo(
                    connection: connection, timeout: infoTimeout)
                if info.id == bellID {
                    try await book.remember(id: bellID, address: candidate)
                    return candidate
                }
            } catch let error as TapoBellError {
                if error == .wrongSignIn {
                    wrongSignInSeen = true
                } else if error == .locked || lastError == nil {
                    lastError = error
                }
            } catch {
                lastError = .noAnswer
            }
        }

        if wrongSignInSeen { throw TapoBellError.wrongSignIn }
        if lockedSeen || lastError == .locked { throw TapoBellError.locked }
        return nil
    }

    // MARK: - Probing

    enum ProbeKind: Equatable {
        case klap
        case tpap
        case notTapo
    }

    private struct ProbeResult: Sendable {
        let address: TapoAddress
        let kind: ProbeKind
    }

    private func probeAll(_ candidates: [TapoAddress], deadline: Date?) async -> [ProbeResult] {
        guard !candidates.isEmpty else { return [] }
        var results: [ProbeResult] = []
        var index = 0
        while index < candidates.count {
            if let deadline, time.now() >= deadline { break }
            let end = min(index + Self.maximumConcurrentProbes, candidates.count)
            let batch = Array(candidates[index..<end])
            index = end
            await withTaskGroup(of: ProbeResult?.self) { group in
                for address in batch {
                    if let deadline, time.now() >= deadline { break }
                    group.addTask { await self.probe(address, deadline: deadline) }
                }
                for await result in group {
                    if let result { results.append(result) }
                }
            }
        }
        return results.sorted { $0.address.description < $1.address.description }
    }

    private func probe(_ address: TapoAddress, deadline: Date?) async -> ProbeResult? {
        if Task.isCancelled { return nil }
        var timeout = Self.probeTimeout
        if let deadline { timeout = min(timeout, deadline.timeIntervalSince(time.now())) }
        guard timeout > 0, let url = address.url(path: "/") else { return nil }
        let request = HTTPRequest(
            url: url, method: "POST",
            headers: ["Content-Type": "application/json"],
            body: Self.discoverBody)
        do {
            let reply = try await transport.execute(request, timeout: timeout)
            return ProbeResult(address: address, kind: Self.classifyDiscover(reply))
        } catch {
            return nil
        }
    }

    static func classifyDiscover(_ reply: HTTPReply) -> ProbeKind {
        guard reply.status == 200,
              let object = (try? JSONSerialization.jsonObject(with: reply.body)) as? [String: Any],
              let errorCode = (object["error_code"] as? NSNumber)?.intValue,
              errorCode == 0,
              let result = object["result"] as? [String: Any] else {
            return .notTapo
        }
        let preferred = result["tpap_preferred"] as? Bool ?? false
        let hasTPAP = result["tpap"] != nil && !(result["tpap"] is NSNull)
        let subMethod = result["sub_method"] as? String
        var encryptType: String?
        if let management = result["mgt_encrypt_schm"] as? [String: Any] {
            encryptType = management["encrypt_type"] as? String
        }
        let recognised = hasTPAP || result["tpap_preferred"] != nil
            || subMethod == "discover" || encryptType != nil
        guard recognised else { return .notTapo }
        if hasTPAP || preferred || encryptType?.uppercased() == "TPAP" {
            return .tpap
        }
        return .klap
    }

    private func remaining(deadline: Date?, fallback: TimeInterval) -> TimeInterval {
        guard let deadline else { return fallback }
        return deadline.timeIntervalSince(time.now())
    }
}
