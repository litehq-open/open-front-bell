import Foundation
import Observation

@MainActor @Observable public final class RingSession {
    public enum State: Equatable { case idle, ringing(Company), coming(Company), noAnswer(Company), bellProblem(Company) }
    public private(set) var state: State = .idle
    private let bell: any BellRinging
    private let system: (any ConnectedSystem)?
    private let time: any TimeSource
    private let waitSeconds: Int
    private var work: Task<Void, Never>?
    private var returnWork: Task<Void, Never>?
    private var generation = 0
    private var lastTap: Date?
    private var currentCompany: Company?

    public init(bell: any BellRinging, system: (any ConnectedSystem)? = nil, time: any TimeSource = SystemTime(), waitSeconds: Int = 45) {
        self.bell = bell; self.system = system; self.time = time; self.waitSeconds = min(120, max(10, waitSeconds))
    }

    public func ring(_ company: Company) { start(company, again: false) }
    public func ringAgain() { guard let company = currentCompany else { return }; start(company, again: true) }
    public func cancel() { stop(); state = .idle; currentCompany = nil }
    public func reset() { cancel() }

    private func stop() { generation += 1; work?.cancel(); returnWork?.cancel(); work = nil; returnWork = nil }
    private func start(_ company: Company, again: Bool) {
        let now = time.now()
        if let lastTap, now.timeIntervalSince(lastTap) < 2 { return }
        stop(); lastTap = now; currentCompany = company; state = .ringing(company)
        let id = UUID(), token = generation
        let clock = time
        work = Task {
            let bellTask = Task { () -> BellOutcome in
                guard let bellID = company.bellID else { return .none }
                return await bell.ring(bellID: bellID, timeout: .seconds(3))
            }
            let outcome = await withTaskGroup(of: BellOutcome.self) { group in
                group.addTask { await bellTask.value }
                group.addTask { do { try await clock.sleep(for: .seconds(3)) } catch {}; return .failed }
                let first = await group.next() ?? .failed
                group.cancelAll()
                if first == .failed { bellTask.cancel() }
                return first
            }
            guard token == generation else { return }
            guard let system else {
                if outcome != .rang { finish(.bellProblem(company), after: 60, token: token) }
                else { await polling(company, id: id, token: token) }
                return
            }
            let answer: RingAnswer
            do { answer = try await system.send(ring: RingMessage(companyID: company.id, rangAt: time.now(), bell: outcome, again: again), id: id) }
            catch { if token == generation && outcome == .failed { finish(.bellProblem(company), after: 60, token: token) }; return }
            await handle(answer, company: company, id: id, token: token)
        }
    }

    private func handle(_ answer: RingAnswer, company: Company, id: UUID, token: Int) async {
        guard token == generation else { return }
        if answer == .coming { finish(.coming(company), after: 20, token: token) }
        else if answer == .cannotCome { finish(.noAnswer(company), after: 60, token: token) }
        else { await polling(company, id: id, token: token) }
    }
    private func polling(_ company: Company, id: UUID, token: Int) async {
        guard let system else { finish(.noAnswer(company), after: 60, token: token); return }
        let end = time.now().addingTimeInterval(TimeInterval(waitSeconds))
        while token == generation && time.now() < end {
            do { try await time.sleep(for: .seconds(2)) } catch { return }
            guard token == generation, time.now() < end else { break }
            do {
                let answer = try await system.answer(ringID: id)
                if answer == .coming { finish(.coming(company), after: 20, token: token); return }
                if answer == .cannotCome { finish(.noAnswer(company), after: 60, token: token); return }
            } catch { }
        }
        if token == generation { finish(.noAnswer(company), after: 60, token: token) }
    }
    private func finish(_ newState: State, after seconds: Int, token: Int) {
        guard token == generation else { return }
        state = newState
        returnWork = Task { do { try await time.sleep(for: .seconds(seconds)) } catch { return }; if token == generation { state = .idle; currentCompany = nil } }
    }
}
