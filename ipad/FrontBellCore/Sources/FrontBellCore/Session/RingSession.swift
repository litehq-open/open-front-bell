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
    private var generation = 0
    private var lastTap: Date?
    private var currentCompany: Company?
    private var bellOutcome: BellOutcome?
    private var systemReceivedRing = false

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

    public func cancel() {
        stop()
        state = .idle
        currentCompany = nil
        currentRingID = nil
        lastTap = nil // After Cancel, the right company must ring at the first tap.
    }

    public func reset() { cancel() }

    private func stop() {
        generation += 1
        work?.cancel(); work = nil
        timeoutWork?.cancel(); timeoutWork = nil
        returnWork?.cancel(); returnWork = nil
    }

    private func start(_ company: Company, again: Bool) {
        let now = time.now()
        if let lastTap, now.timeIntervalSince(lastTap) < 2 { return }
        stop()
        lastTap = now
        currentCompany = company
        state = .ringing(company)
        bellOutcome = nil
        systemReceivedRing = false

        let token = generation
        let id = UUID()
        currentRingID = id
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
                outcome = await ringBell(bellID: bellID)
            } else {
                outcome = .none
            }
            guard token == generation else { return }
            bellOutcome = outcome

            if let system {
                let answer: RingAnswer
                do {
                    answer = try await system.send(
                        ring: RingMessage(companyID: company.id, rangAt: rangAt, bell: outcome, again: again),
                        id: id
                    )
                } catch {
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

    private func ringBell(bellID: String) async -> BellOutcome {
        let race = FirstOutcome()
        let bellTask = Task {
            let outcome = await bell.ring(bellID: bellID, timeout: .seconds(3))
            await race.set(outcome)
        }
        let timerTask = Task {
            do {
                try await time.sleep(for: .seconds(3))
            } catch {
                await race.set(.failed)
                return
            }
            await race.set(.failed)
        }
        let outcome = await withTaskCancellationHandler {
            await race.wait()
        } onCancel: {
            bellTask.cancel()
            timerTask.cancel()
        }
        bellTask.cancel()
        timerTask.cancel()
        return outcome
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
        stop()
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
