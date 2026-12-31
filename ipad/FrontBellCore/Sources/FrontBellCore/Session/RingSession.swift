import Foundation
import Observation

@MainActor @Observable public final class RingSession {
    public enum State: Equatable {
        case idle
        case ringing(Company)
        case coming(Company)
        case noAnswer(Company)
        case bellProblem(Company)
    }

    public private(set) var state: State = .idle
    /// The id of the ring in progress. Details left while it rings carry it.
    public private(set) var currentRingID: UUID?
    /// The details screens ask the session to wait before returning to First while
    /// someone is typing or within 90 seconds of their last touch.
    public var shouldHoldReturn: (() -> Bool)?
    private let bell: any BellRinging
    private let system: (any ConnectedSystem)?
    private let time: any TimeSource
    private let waitSeconds: Int
    private var work: Task<Void, Never>?
    private var timeoutWork: Task<Void, Never>?
    private var returnWork: Task<Void, Never>?
    private var bellQueues: [String: Task<BellOutcome, Never>] = [:]
    private var ringStarted: Set<UUID> = []
    private var ringResults: [UUID: BellOutcome] = [:]
    private var requestedStops: Set<UUID> = []
    private var stopQueuedOrSent: Set<UUID> = []
    private var generation = 0
    private var lastTap: Date?
    private var currentCompany: Company?
    private var bellOutcome: BellOutcome?
    private var systemReceivedRing = false
    /// What the system may know about a ring. A ring that is not here is unknown to it.
    private enum SystemRing { case sending, known, coming }
    private var systemRings: [UUID: SystemRing] = [:]
    private var cancelWhenSent: Set<UUID> = []

    public init(
        bell: any BellRinging,
        system: (any ConnectedSystem)? = nil,
        time: any TimeSource = SystemTime(),
        waitSeconds: Int = 45
    ) {
        self.bell = bell
        self.system = system
        self.time = time
        self.waitSeconds = min(120, max(10, waitSeconds))
    }

    public func ring(_ company: Company) { start(company, again: false) }

    public func ringAgain() {
        guard let company = currentCompany else { return }
        start(company, again: true)
    }

    /// The visitor tapped Cancel: the bell stops and the system hears about it.
    public func cancel() {
        if let currentRingID { cancelInSystem(currentRingID) }
        reset()
    }

    /// The visitor tapped Choose another company.
    public func chooseAnother() { cancel() }

    /// Goes back to the first screen without telling the system. The system ends
    /// a ring by itself.
    public func reset() {
        stop(stopBell: true)
        state = .idle
        currentCompany = nil
        currentRingID = nil
        lastTap = nil // After Cancel, the right company must ring at the first tap.
    }

    private func stop(stopBell: Bool) {
        if stopBell, let id = currentRingID, let bellID = currentCompany?.bellID, !bellID.isEmpty {
            requestBellStop(ringID: id, bellID: bellID)
        }
        generation += 1
        work?.cancel(); work = nil
        timeoutWork?.cancel(); timeoutWork = nil
        returnWork?.cancel(); returnWork = nil
    }

    private func start(_ company: Company, again: Bool) {
        let now = time.now()
        // A double tap is one ring. Once the bell has failed or nobody answered, "Ring again"
        // is a new wish, however soon it comes.
        if case .ringing = state, let lastTap, now.timeIntervalSince(lastTap) < 2 { return }
        stop(stopBell: false)
        lastTap = now
        currentCompany = company
        state = .ringing(company)
        bellOutcome = nil
        systemReceivedRing = false

        let token = generation
        let id = UUID()
        currentRingID = id
        systemRings = systemRings.filter { $0.value == .sending }
        let deadline = now.addingTimeInterval(TimeInterval(waitSeconds))
        let rangAt = now

        timeoutWork = Task {
            do { try await time.sleep(for: .seconds(waitSeconds)) } catch { return }
            guard token == generation else { return }
            if bellOutcome != .rang && !systemReceivedRing {
                finish(.bellProblem(company), after: 60, token: token)
            } else {
                finish(.noAnswer(company), after: 60, token: token)
            }
        }

        work = Task {
            let outcome: BellOutcome
            if let bellID = company.bellID, !bellID.isEmpty {
                outcome = await ringBell(bellID: bellID, ringID: id)
            } else {
                outcome = .none
            }
            guard token == generation else { return }
            bellOutcome = outcome

            if let system {
                let answer: RingAnswer
                do {
                    let message = RingMessage(companyID: company.id, rangAt: rangAt, bell: outcome, again: again)
                    systemRings[id] = .sending
                    // Its own task, so Cancel never cuts the message off half way.
                    answer = try await Task { try await system.send(ring: message, id: id) }.value
                    sendEnded(id, answer == .coming ? .coming : .known)
                } catch {
                    sendEnded(id, Self.systemMayHaveRing(after: error) ? .known : nil)
                    guard token == generation else { return }
                    if outcome != .rang {
                        finish(.bellProblem(company), after: 60, token: token)
                    } else {
                        await poll(company: company, system: system, ringID: id, deadline: deadline, token: token)
                    }
                    return
                }
                guard token == generation else { return }
                systemReceivedRing = true
                if time.now() >= deadline { return }
                switch answer {
                case .coming:
                    finish(.coming(company), after: 20, token: token)
                case .cannotCome:
                    finish(.noAnswer(company), after: 60, token: token)
                case .waiting:
                    await poll(company: company, system: system, ringID: id, deadline: deadline, token: token)
                }
            } else if outcome != .rang {
                finish(.bellProblem(company), after: 60, token: token)
            } else {
                await poll(company: company, system: nil, ringID: id, deadline: deadline, token: token)
            }
        }
    }

    private func ringBell(bellID: String, ringID: UUID) async -> BellOutcome {
        let previous = bellQueues[bellID]
        let race = FirstOutcome()
        let operation = Task<BellOutcome, Never> { @MainActor [bell] in
            if let previous { _ = await previous.value }
            // A ring canceled before its queued request starts must never be sent.
            guard currentRingID == ringID else { return .failed }
            ringStarted.insert(ringID)
            let callRace = FirstOutcome()
            let call = Task { [bell] in
                await callRace.set(await bell.ring(bellID: bellID, timeout: .seconds(3)))
            }
            let callTimer = Task { [time] in
                do { try await time.sleep(for: .seconds(3)) } catch { return }
                await callRace.set(.failed)
            }
            let outcome = await callRace.wait()
            callTimer.cancel()
            // The call task may remain suspended if a ringer never answers. It
            // owns no session state; a late result loses FirstOutcome's race.
            _ = call
            ringResults[ringID] = outcome
            if requestedStops.remove(ringID) != nil {
                await sendStop(bellID: bellID)
            }
            await race.set(outcome)
            return outcome
        }
        bellQueues[bellID] = operation
        let timer = Task { [time] in
            do { try await time.sleep(for: .seconds(3)) } catch { return }
            await race.set(.failed)
        }
        let outcome = await withTaskCancellationHandler {
            await race.wait()
        } onCancel: {
            Task { await race.set(.failed) }
            timer.cancel()
        }
        timer.cancel()
        return outcome
    }

    private func requestBellStop(ringID: UUID, bellID: String) {
        // A newer ring on this bell replaces the old alarm. Its queued play
        // request must never be followed by a stop belonging to this ring.
        if currentRingID != nil, currentRingID != ringID, currentCompany?.bellID == bellID { return }
        guard ringStarted.contains(ringID) else { return }
        guard stopQueuedOrSent.insert(ringID).inserted else { return }
        if ringResults[ringID] != nil {
            let previous = bellQueues[bellID]
            let operation = Task<BellOutcome, Never> { @MainActor [self] in
                if let previous { _ = await previous.value }
                await sendStop(bellID: bellID)
                return .failed
            }
            bellQueues[bellID] = operation
        } else {
            requestedStops.insert(ringID)
        }
    }

    private func sendStop(bellID: String) async {
        if await bell.stop(bellID: bellID) { return }
        _ = await bell.stop(bellID: bellID)
    }

    /// False only when the system clearly did not take the ring.
    private static func systemMayHaveRing(after error: any Error) -> Bool {
        switch error as? SystemError {
        case .gone, .tooMany, .switchedOff: false
        // `invalid` can also be a reply that came but could not be read.
        case .invalid, .unavailable, nil: true
        }
    }

    private func sendEnded(_ id: UUID, _ outcome: SystemRing?) {
        systemRings[id] = outcome
        if cancelWhenSent.remove(id) != nil { cancelInSystem(id) }
    }

    /// Tells the system once that the visitor left this ring. Never waits, and a
    /// failure is never shown. Someone already on the way is not called off.
    private func cancelInSystem(_ id: UUID) {
        switch systemRings[id] {
        case .sending:
            cancelWhenSent.insert(id)
        case .known:
            systemRings[id] = nil
            Task { [system] in try? await system?.cancel(ringID: id) }
        case .coming, nil:
            systemRings[id] = nil
        }
    }

    private func poll(
        company: Company,
        system: (any ConnectedSystem)?,
        ringID: UUID,
        deadline: Date,
        token: Int
    ) async {
        while token == generation {
            let now = time.now()
            if now >= deadline { break }
            let step = min(2.0, deadline.timeIntervalSince(now))
            do { try await time.sleep(for: .seconds(step)) } catch { return }
            guard token == generation else { return }
            if time.now() >= deadline { break }
            guard let system else { continue }
            do {
                let answer = try await system.answer(ringID: ringID)
                guard token == generation else { return }
                switch answer {
                case .coming:
                    systemRings[ringID] = .coming
                    finish(.coming(company), after: 20, token: token)
                    return
                case .cannotCome:
                    finish(.noAnswer(company), after: 60, token: token)
                    return
                case .waiting:
                    break
                }
            } catch { }
        }
        guard token == generation else { return }
        finish(.noAnswer(company), after: 60, token: token)
    }

    private func finish(_ newState: State, after seconds: Int, token: Int) {
        guard token == generation else { return }
        stop(stopBell: true)
        state = newState
        let newToken = generation
        returnWork = Task {
            do { try await time.sleep(for: .seconds(seconds)) } catch { return }
            while true {
                guard newToken == generation else { return }
                if shouldHoldReturn?() == true {
                    do { try await time.sleep(for: .seconds(1)) } catch { return }
                    continue
                }
                break
            }
            guard newToken == generation else { return }
            if let id = currentRingID, let bellID = currentCompany?.bellID, !bellID.isEmpty {
                requestBellStop(ringID: id, bellID: bellID)
            }
            state = .idle
            currentCompany = nil
            currentRingID = nil
        }
    }
}

private actor FirstOutcome {
    private var outcome: BellOutcome?
    private var waiters: [CheckedContinuation<BellOutcome, Never>] = []

    func set(_ outcome: BellOutcome) {
        guard self.outcome == nil else { return }
        self.outcome = outcome
        for waiter in waiters { waiter.resume(returning: outcome) }
        waiters.removeAll()
    }

    func wait() async -> BellOutcome {
        if let outcome { return outcome }
        return await withCheckedContinuation { waiters.append($0) }
    }
}
