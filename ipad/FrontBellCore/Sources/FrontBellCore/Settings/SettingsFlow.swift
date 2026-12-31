import Foundation
import Observation

/// PIN gate and editor for the saved on-its-own setup.
@MainActor @Observable
public final class SettingsFlow {
    public enum Gate: Equatable, Sendable { case locked, wrong(triesLeft: Int), waiting(seconds: Int), open }
    public private(set) var setup: OwnSetup
    public private(set) var gate: Gate = .locked
    public private(set) var message: String?
    private var savedPIN = ""
    public private(set) var foundBells: [SetupBell] = []
    public private(set) var bellProblem: SetupBellProblem?
    public private(set) var bellAccountKeptMessage: String?
    public private(set) var isEnteringAnotherBellAccount = false
    public private(set) var savedBellAccount: Bool
    public private(set) var testingBellID: String?
    public private(set) var lastTestOutcome: BellOutcome?
    public let mode: SetupMode
    private let store: any SetupStoring
    private let ringLengthStore: RingLengthStore
    private let pin: DoorPIN
    private let findBellsClosure: @Sendable (TapoAccount) async throws -> [SetupBell]
    private let testBellClosure: @Sendable (String) async -> BellOutcome
    private let keyStorage: any KeyStorage
    private let time: any TimeSource
    private var lastTouch: Date
    @ObservationIgnored private var isEditing = false
    @ObservationIgnored private var waitingEdits: [CheckedContinuation<Void, Never>] = []
    public private(set) var isClosed = false
    /// Called once the bells are found and their account is saved.
    @ObservationIgnored public var onBellsFound: (@MainActor () -> Void)?

    public var hasBellAccount: Bool { savedBellAccount }

    public var showsBellAccountFields: Bool {
        if !savedBellAccount { return true }
        if isEnteringAnotherBellAccount { return true }
        return bellProblem == .wrongEmailOrPassword || bellProblem == .locked
    }

    public init(setup: OwnSetup, store: any SetupStoring, pin: DoorPIN, keyStorage: any KeyStorage = InMemoryKeyStorage(), mode: SetupMode = .onItsOwn,
                findBells: @escaping @Sendable (TapoAccount) async throws -> [SetupBell] = { _ in [] },
                testBell: @escaping @Sendable (String) async -> BellOutcome = { _ in .failed },
                time: any TimeSource = SystemTime(), ringLengthStore: RingLengthStore? = nil) {
        self.setup = setup; self.store = store; self.pin = pin; self.mode = mode
        self.ringLengthStore = ringLengthStore ?? RingLengthStore(directory: (store as? OwnSetupStore)?.fileURL.deletingLastPathComponent())
        self.keyStorage = keyStorage; self.findBellsClosure = findBells; self.testBellClosure = testBell
        self.savedBellAccount = (try? TapoAccount.load(from: keyStorage)) != nil
        self.time = time; self.lastTouch = time.now()
    }

    public func touch() { guard !isClosed else { return }; lastTouch = time.now() }

    /// Returns true once the idle limit has closed this settings session.
    @discardableResult public func checkIdle() -> Bool {
        guard !isClosed else { return true }
        let limit: TimeInterval = gate == .open ? 120 : 30
        guard time.now().timeIntervalSince(lastTouch) >= limit else { return false }
        close()
        return true
    }

    public func close() {
        isClosed = true
        gate = .locked
        savedPIN = ""
    }

    public func findBells() async {
        bellProblem = nil
        guard let account = try? TapoAccount.load(from: keyStorage) else { bellProblem = .failed; return }
        await findBells(account: account)
    }

    public func useAnotherBellAccount() {
        isEnteringAnotherBellAccount = true
    }

    public func findBells(account: TapoAccount) async {
        bellProblem = nil
        bellAccountKeptMessage = nil
        foundBells = []
        testingBellID = nil
        lastTestOutcome = nil
        do { foundBells = try await findBellsClosure(account).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }; if foundBells.isEmpty { bellProblem = .noneFound } }
        catch let error as TapoBellError {
            bellProblem = error == .wrongSignIn ? .wrongEmailOrPassword : (error == .locked ? .locked : .failed)
            if savedBellAccount { bellAccountKeptMessage = "The bells keep using the saved bell account." }
            return
        }
        catch {
            bellProblem = .failed
            if savedBellAccount { bellAccountKeptMessage = "The bells keep using the saved bell account." }
            return
        }
        guard !foundBells.isEmpty else {
            if savedBellAccount { bellAccountKeptMessage = "The bells keep using the saved bell account." }
            return
        }
        do { try account.save(to: keyStorage) }
        catch { bellProblem = .failed; return }
        savedBellAccount = true
        isEnteringAnotherBellAccount = false
        onBellsFound?()
    }

    public func testBell(_ id: String) async {
        testingBellID = id; lastTestOutcome = nil
        let outcome = await testBellClosure(id)
        if testingBellID == id { testingBellID = nil; lastTestOutcome = outcome }
    }

    public func bellChoices(for companyID: String) -> [SetupBellChoice] {
        foundBells.map { bell in
            let used = setup.companies.first { $0.id != companyID && $0.bellID == bell.id }
            return SetupBellChoice(id: bell.id, name: bell.name, usedByCompanyName: used?.name, isAvailable: used == nil)
        }
    }

    public func refreshWait() async {
        let seconds = (try? await pin.remainingWaitSeconds()) ?? 0
        if seconds > 0 { gate = .waiting(seconds: seconds) }
        else if case .waiting = gate { gate = .locked }
    }

    @discardableResult public func unlock(_ entered: String) async -> Gate {
        touch()
        do {
            switch try await pin.verify(entered) {
            case .correct: savedPIN = entered; gate = .open; message = nil; touch()
            case .wrong(let tries): gate = .wrong(triesLeft: tries); message = "Wrong PIN. \(tries) tries left."
            case .lockedOut(let seconds): gate = .waiting(seconds: seconds); message = "Try again in \(seconds) seconds."
            }
        } catch { message = "The PIN could not be checked. Try again." }
        return gate
    }

    public func changePIN(_ first: String, confirmation: String) async -> String? {
        guard first == confirmation else { return "The two PINs do not match. Type the same 6 numbers twice." }
        do {
            switch try await pin.change(from: savedPIN, to: first) {
            case .changed: savedPIN = first; return nil
            case .wrongCurrentPIN(let tries): return "Wrong PIN. \(tries) tries left."
            case .lockedOut(let seconds): gate = .waiting(seconds: seconds); return "Try again in \(seconds) seconds."
            }
        } catch let error as DoorPINError {
            switch error {
            case .notSixDigits: return "Use 6 numbers for the PIN."
            case .tooEasy: return "Choose 6 numbers that are harder to guess."
            default: return "The PIN could not be saved. Try again."
            }
        } catch { return "The PIN could not be saved. Try again." }
    }

    @discardableResult public func edit(_ change: (inout OwnSetup) -> Void) async -> Bool {
        guard mode.canEdit(.look), gate == .open else { return false }
        await beginEdit()
        defer { endEdit() }
        return await save(change)
    }

    /// Returns once every edit that was already made is saved or refused.
    public func waitForEdits() async {
        await beginEdit()
        endEdit()
    }

    // One edit at a time, in the order they were made. Each starts from what the edit
    // before it saved, so a quick second edit never puts back the older set-up.
    private func beginEdit() async {
        guard isEditing else { isEditing = true; return }
        await withCheckedContinuation { waitingEdits.append($0) }
    }

    private func endEdit() {
        if waitingEdits.isEmpty { isEditing = false } else { waitingEdits.removeFirst().resume() }
    }

    private func save(_ change: (inout OwnSetup) -> Void) async -> Bool {
        var candidate = setup; change(&candidate)
        guard candidate.isValid else { message = "Your changes could not be saved. Try again."; return false }
        do { try await store.save(candidate); setup = candidate; message = nil; return true }
        catch { message = "Your changes could not be saved. Try again."; return false }
    }

    /// Shows newer settings of the connected system. They are read only here.
    public func showFromSystem(_ settings: DoorSettings) {
        guard mode == .connected, !isClosed else { return }
        setup = OwnSetup.connected(from: settings, ringSeconds: setup.ringSeconds)
    }

    /// Ring length is local to this iPad, including while connected.
    @discardableResult public func setRingSeconds(_ seconds: Int) async -> Bool {
        guard gate == .open else { return false }
        guard [3, 5, 10].contains(seconds) else {
            message = "Your changes could not be saved. Try again."
            return false
        }
        await beginEdit()
        defer { endEdit() }
        var candidate = setup
        candidate.ringSeconds = seconds
        guard candidate.isValid else { message = "Your changes could not be saved. Try again."; return false }
        do { try await ringLengthStore.save(seconds); setup = candidate; message = nil; return true }
        catch { message = "Your changes could not be saved. Try again."; return false }
    }

    /// Works out `result` only when it is this edit's turn, so `flow.setup` inside it
    /// already holds the edits made before it.
    public func edit(_ result: @autoclosure () -> SetupEditResult) async -> String? {
        let mayEdit = mode.canEdit(.look) && gate == .open
        await beginEdit()
        defer { endEdit() }
        switch result() {
        case .refused(let problem): return problem.message
        case .done(let candidate):
            guard mayEdit, await save({ $0 = candidate }) else { return "Your changes could not be saved. Try again." }
            return nil
        }
    }
}
