import Foundation
@testable import FrontBellCore

final class FakeClock: TimeSource, @unchecked Sendable {
    private struct Sleeper {
        let id: UUID
        let deadline: Date
        let continuation: CheckedContinuation<Void, Error>
    }

    private struct SleeperWaiter {
        let id: UUID
        let continuation: CheckedContinuation<Bool, Never>
    }

    private let lock = NSLock()
    private var current: Date
    private var sleepers: [Sleeper] = []
    private var sleeperWaiters: [SleeperWaiter] = []

    init(_ start: Date) { current = start }

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    /// Waits until a task is sleeping on this clock. Returns false if none is
    /// sleeping within `timeout`, so a test fails instead of hanging.
    func waitForSleeper(timeout: Duration = .seconds(5)) async -> Bool {
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                lock.lock()
                if !sleepers.isEmpty {
                    lock.unlock()
                    continuation.resume(returning: true)
                    return
                }
                if Task.isCancelled {
                    lock.unlock()
                    continuation.resume(returning: false)
                    return
                }
                sleeperWaiters.append(SleeperWaiter(id: id, continuation: continuation))
                lock.unlock()
                Task {
                    try? await Task.sleep(for: timeout)
                    self.finishWaiter(id, result: false)
                }
            }
        } onCancel: {
            self.finishWaiter(id, result: false)
        }
    }

    private func finishWaiter(_ id: UUID, result: Bool) {
        lock.lock()
        guard let index = sleeperWaiters.firstIndex(where: { $0.id == id }) else {
            lock.unlock()
            return
        }
        let waiter = sleeperWaiters.remove(at: index)
        lock.unlock()
        waiter.continuation.resume(returning: result)
    }

    func sleep(for duration: Duration) async throws {
        let interval = TimeInterval(duration.components.seconds)
            + TimeInterval(duration.components.attoseconds) / 1e18
        guard interval > 0 else { return }
        let id = UUID()
        let deadline = now().addingTimeInterval(interval)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if Task.isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                let waiters = sleeperWaiters
                sleeperWaiters.removeAll()
                lock.unlock()
                for waiter in waiters { waiter.continuation.resume(returning: true) }
            }
        } onCancel: {
            self.cancel(id)
        }
    }

    private func cancel(_ id: UUID) {
        lock.lock()
        guard let index = sleepers.firstIndex(where: { $0.id == id }) else {
            lock.unlock()
            return
        }
        let sleeper = sleepers.remove(at: index)
        lock.unlock()
        sleeper.continuation.resume(throwing: CancellationError())
    }

    func advance(by interval: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(interval)
        let now = current
        let due = sleepers.filter { $0.deadline <= now }
        sleepers.removeAll { $0.deadline <= now }
        lock.unlock()
        for sleeper in due { sleeper.continuation.resume() }
    }
}

@MainActor
func settle() async {
    for _ in 0..<30 { await Task.yield() }
}

actor FakeBell: BellRinging {
    struct Call: Equatable {
        let bellID: String
        let timeout: Duration
    }

    private(set) var calls: [Call] = []
    private var outcome: BellOutcome
    private var delay: Duration?
    private var neverAnswers: Bool
    private let clock: FakeClock?
    private var stopOutcomes: [Bool]
    private(set) var stopCalls: [String] = []
    private(set) var events: [String] = []

    init(outcome: BellOutcome = .rang, delay: Duration? = nil, clock: FakeClock? = nil, neverAnswers: Bool = false, stopOutcomes: [Bool] = [true]) {
        self.outcome = outcome
        self.delay = delay
        self.neverAnswers = neverAnswers
        self.clock = clock
        self.stopOutcomes = stopOutcomes
    }

    func setOutcome(_ outcome: BellOutcome) { self.outcome = outcome }
    func setNeverAnswers(_ neverAnswers: Bool) { self.neverAnswers = neverAnswers }

    func ring(bellID: String, timeout: Duration) async -> BellOutcome {
        calls.append(Call(bellID: bellID, timeout: timeout))
        events.append("ring:\(bellID)")
        if neverAnswers { try? await Task.sleep(for: .seconds(3600)) }
        if let delay, let clock {
            try? await clock.sleep(for: delay)
        }
        return outcome
    }

    func stop(bellID: String) async -> Bool {
        stopCalls.append(bellID)
        events.append("stop:\(bellID)")
        return stopOutcomes.isEmpty ? true : stopOutcomes.removeFirst()
    }
}

enum FakeFailure: Error, Sendable { case down }

actor FakeSystem: ConnectedSystem {
    struct SendCall: Equatable {
        let ring: RingMessage
        let id: UUID
    }

    private(set) var sends: [SendCall] = []
    private(set) var asked: [UUID] = []
    private(set) var cancelled: [UUID] = []
    private var cancelFails = false
    func setCancelFails(_ fails: Bool) { cancelFails = fails }
    func cancel(ringID: UUID) async throws {
        cancelled.append(ringID)
        if cancelFails { throw FakeFailure.down }
    }
    private var sendResult: Result<RingAnswer, FakeFailure> = .success(.waiting)
    private var answers: [Result<RingAnswer, FakeFailure>] = []
    private var defaultAnswer: RingAnswer = .waiting
    private var gateSend = false
    private var gateAnswer = false
    private var sendContinuation: CheckedContinuation<RingAnswer, Error>?
    private var answerContinuation: CheckedContinuation<RingAnswer, Error>?

    func setSendResult(_ result: Result<RingAnswer, FakeFailure>) { sendResult = result }
    func setAnswers(_ answers: [Result<RingAnswer, FakeFailure>]) { self.answers = answers }
    func setDefaultAnswer(_ answer: RingAnswer) { defaultAnswer = answer }
    func setGateSend(_ gate: Bool) { gateSend = gate }
    func setGateAnswer(_ gate: Bool) { gateAnswer = gate }

    func send(ring: RingMessage, id: UUID) async throws -> RingAnswer {
        sends.append(SendCall(ring: ring, id: id))
        if gateSend {
            return try await withCheckedThrowingContinuation { sendContinuation = $0 }
        }
        return try sendResult.get()
    }

    func answer(ringID: UUID) async throws -> RingAnswer {
        asked.append(ringID)
        if gateAnswer {
            return try await withCheckedThrowingContinuation { answerContinuation = $0 }
        }
        if !answers.isEmpty { return try answers.removeFirst().get() }
        return defaultAnswer
    }

    func releaseSend(_ result: Result<RingAnswer, FakeFailure>) {
        gateSend = false
        let continuation = sendContinuation
        sendContinuation = nil
        switch result {
        case .success(let answer): continuation?.resume(returning: answer)
        case .failure(let error): continuation?.resume(throwing: error)
        }
    }

    func releaseAnswer(_ result: Result<RingAnswer, FakeFailure>) {
        gateAnswer = false
        let continuation = answerContinuation
        answerContinuation = nil
        switch result {
        case .success(let answer): continuation?.resume(returning: answer)
        case .failure(let error): continuation?.resume(throwing: error)
        }
    }
}
