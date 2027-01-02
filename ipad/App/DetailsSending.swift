import Foundation
import FrontBellCore

/// Sends visitor details and says truthfully what happened.
protocol DetailsSending: Sendable {
    func save(_ details: VisitorDetails) async -> DetailsSaveResult
}

/// Lets the outbox wait between retry tries only when a caller asks it to.
/// A save from the app arms it, so a failed send comes back to the form at once
/// and the details stay waiting in the outbox. The ring never waits on a retry.
final class StopRetryTime: TimeSource, @unchecked Sendable {
    private let base: any TimeSource
    private let lock = NSLock()
    private var armed = 0

    init(base: any TimeSource) {
        self.base = base
    }

    func arm() {
        lock.withLock { armed += 1 }
    }

    func disarm() {
        lock.withLock { armed = max(0, armed - 1) }
    }

    func now() -> Date {
        base.now()
    }

    func sleep(for duration: Duration) async throws {
        let stop = lock.withLock { armed > 0 }
        if stop { throw CancellationError() }
        try await base.sleep(for: duration)
    }
}

/// Keeps details in the encrypted outbox, tries to send them oldest first, and
/// reports sent only when the system has them. Never logs any typed details.
actor DetailsSendingService: DetailsSending {
    private let outbox: DetailsOutbox
    private let client: SystemClient
    private let retryTime: StopRetryTime
    private let ready: Task<Void, Never>?
    private let isCurrentConnection: @Sendable () -> Bool

    init(
        client: SystemClient,
        keyStorage: any KeyStorage,
        directory: URL,
        time: any TimeSource,
        outbox sharedOutbox: DetailsOutbox? = nil,
        retryTime sharedRetryTime: StopRetryTime? = nil,
        prefill: [VisitorDetails] = [],
        isCurrentConnection: @escaping @Sendable () -> Bool = { true }
    ) {
        let retryTime = sharedRetryTime ?? StopRetryTime(base: time)
        let outbox = sharedOutbox ?? DetailsOutbox(keyStorage: keyStorage, directory: directory, time: retryTime)
        self.outbox = outbox
        self.client = client
        self.retryTime = retryTime
        self.isCurrentConnection = isCurrentConnection
        if prefill.isEmpty {
            ready = nil
        } else {
            ready = Task {
                for details in prefill {
                    _ = try? await outbox.add(details)
                }
            }
        }
    }

    var waitingCount: Int {
        get async { await outbox.waitingCount }
    }

    func save(_ details: VisitorDetails) async -> DetailsSaveResult {
        guard isCurrentConnection() else { return .failed }
        await ready?.value
        // An old connection's save must not refill the outbox after cleanup cleared it.
        guard isCurrentConnection() else { return .failed }
        do {
            try await outbox.add(details)
        } catch {
            return .failed
        }
        retryTime.arm()
        defer { retryTime.disarm() }
        do {
            let result = try await outbox.flush(using: client)
            switch result {
            case .sent:
                return .sent
            case .companyGone, .invalid, .stopped, .busy, .empty:
                return await waitingCount > 0 ? .waiting : .failed
            }
        } catch SystemError.switchedOff {
            // The current connection's cleanup clears the outbox. An old connection's
            // late 401 must not clear a newer connection's waiting details.
            if isCurrentConnection() { await outbox.clear() }
            return .failed
        } catch {
            return await waitingCount > 0 ? .waiting : .failed
        }
    }
}
