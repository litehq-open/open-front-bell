import Foundation
import Observation

/// One bell found on the building's Wi-Fi. Only what is safe to show: never an address.
public struct SetupBell: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// What can go wrong while looking for the bells, and the plain words for it.
public enum SetupBellProblem: Equatable, Sendable {
    case wrongEmailOrPassword
    case locked
    case noneFound
    case localNetworkDenied
    case failed

    public var message: String {
        switch self {
        case .wrongEmailOrPassword:
            return "Wrong email or password."
        case .locked:
            return "Turn on Third-Party Compatibility in the Tapo app, then restart the bell."
        case .noneFound:
            return "Check the bells are plugged in and on the same Wi-Fi as this iPad."
        case .localNetworkDenied:
            return "Local network access is off. Turn it on in Settings > Privacy & Security > Local Network."
        case .failed:
            return "The bells did not answer. Check they are plugged in and on the same Wi-Fi as this iPad, then try again."
        }
    }
}

/// One bell in a company's menu, saying when another company already uses it.
public struct SetupBellChoice: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let usedByCompanyName: String?
    public let isAvailable: Bool

    public init(id: String, name: String, usedByCompanyName: String?, isAvailable: Bool) {
        self.id = id
        self.name = name
        self.usedByCompanyName = usedByCompanyName
        self.isAvailable = isAvailable
    }
}

public extension SetupProblem {
    /// Plain words for the owner, using the rules' own names.
    var message: String {
        switch self {
        case .emptyCompanyID:
            return "That company could not be added. Try again."
        case .companyIDTooLong:
            return "That company could not be added. Try again."
        case .duplicateCompanyID:
            return "That company is already in the list."
        case .companyNotFound:
            return "That company is no longer in the list."
        case .emptyCompanyName:
            return "Type a company name."
        case .companyNameTooLong:
            return "Keep the company name shorter."
        case .duplicateCompanyName(_, let existingName):
            return "There is already a company called \(existingName)."
        case .tooManyCompanies:
            return "You can have up to \(SetupEditing.maxCompanies) companies."
        case .whereTooLong:
            return "Keep where to find them shorter."
        case .phoneTooLong:
            return "Keep the company phone shorter."
        case .bellIDTooLong:
            return "That bell cannot be used. Choose another bell."
        case .bellUsedBy(_, let companyName):
            return "That bell is already used by \(companyName)."
        case .invalidTime:
            return "Type the time as HH:MM."
        case .endNotAfterStart:
            return "The closing time must be after the opening time."
        case .hoursOverlap:
            return "Those hours overlap with hours already on that day."
        case .hourNotFound:
            return "Those hours are no longer in the list."
        case .invalidClosedDate:
            return "Type the date as YYYY-MM-DD."
        case .duplicateClosedDate:
            return "That date is already closed."
        case .tooManyClosedDates:
            return "You can have up to \(SetupEditing.maxClosedDates) closed dates."
        case .closedDateNotFound:
            return "That date is no longer in the list."
        case .invalidRingLength:
            return "Choose 3, 5 or 10 seconds."
        }
    }
}

/// Turns the iPad's own date and time pickers into the stored formats:
/// opening hours as "HH:MM" and closed dates as "YYYY-MM-DD".
public enum SetupFieldValues {
    public static func timeText(from date: Date, timeZone: TimeZone = .current) -> String {
        let parts = calendar(for: timeZone).dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    public static func dateText(from date: Date, timeZone: TimeZone = .current) -> String {
        let parts = calendar(for: timeZone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func calendar(for timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// What `SetupFlow` needs from the saved set-up store, so tests can hold or fail a save.
public protocol SetupStoring: Sendable {
    var setup: OwnSetup? { get async }
    func save(_ newSetup: OwnSetup) async throws
    func forget() async
}

extension OwnSetupStore: SetupStoring {}

/// The set-up on its own: a small observable model for the screens. Every rule
/// comes from `OwnSetupStore`, `SetupEditing`, `SetupProgress`, `DoorPIN` and
/// the bell closures; nothing is copied here.
@MainActor @Observable
public final class SetupFlow {
    public enum Screen: Equatable, Sendable {
        case start
        case connectNotice
        case step(SetupStep)
        case ready
    }

    /// Offered weekday hours. They are only saved when the owner taps one.
    public static let offeredWeekdays: [OpenHours] = [
        OpenHours(day: .mon, from: "09:00", to: "17:00"),
        OpenHours(day: .tue, from: "09:00", to: "17:00"),
        OpenHours(day: .wed, from: "09:00", to: "17:00"),
        OpenHours(day: .thu, from: "09:00", to: "17:00"),
        OpenHours(day: .fri, from: "09:00", to: "17:00"),
    ]
    public var offeredHours: [OpenHours] { Self.offeredWeekdays }
    public static let noBellText = "No bell yet"
    public static let savedBellText = "Saved bell"

    public private(set) var screen: Screen = .start
    public private(set) var setup: OwnSetup
    public private(set) var progress: SetupProgress
    public private(set) var savedSetup: OwnSetup?
    public private(set) var hasPIN = false
    public private(set) var stepMessage: String?
    public private(set) var saveProblem: String?
    public private(set) var isAdvancing = false

    public private(set) var foundBells: [SetupBell] = []
    public private(set) var isFindingBells = false
    public private(set) var bellProblem: SetupBellProblem?
    public private(set) var hasTriedFindingBells = false
    public private(set) var bellsSkipped = false
    public private(set) var testingBellID: String?
    public private(set) var lastTestedBellID: String?
    public private(set) var lastTestOutcome: BellOutcome?

    public private(set) var opensVisitor = false

    @ObservationIgnored private let store: any SetupStoring
    @ObservationIgnored private let pin: DoorPIN
    @ObservationIgnored private let keyStorage: any KeyStorage
    @ObservationIgnored private let findBellsClosure: @Sendable (TapoAccount) async throws -> [SetupBell]
    @ObservationIgnored private let testBellClosure: @Sendable (String) async -> BellOutcome
    @ObservationIgnored private let localNetworkDeniedClosure: @Sendable () async -> Bool
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var saveGeneration = 0

    public init(
        store: any SetupStoring,
        pin: DoorPIN,
        keyStorage: any KeyStorage,
        findBells: @escaping @Sendable (TapoAccount) async throws -> [SetupBell],
        testBell: @escaping @Sendable (String) async -> BellOutcome,
        localNetworkDenied: @escaping @Sendable () async -> Bool = { false }
    ) {
        self.store = store
        self.pin = pin
        self.keyStorage = keyStorage
        self.findBellsClosure = findBells
        self.testBellClosure = testBell
        self.localNetworkDeniedClosure = localNetworkDenied
        let fresh = OwnSetup(buildingName: "", timeZone: TimeZone.current.identifier)
        self.setup = fresh
        self.progress = SetupProgress(setup: nil, hasPIN: false)
    }

    // MARK: Opening and moving between screens

    /// Loads what was saved and continues at `SetupProgress.nextStep`.
    public func open() async {
        let stored = await store.setup
        let pinSet = (try? await pin.isSet()) ?? false
        hasPIN = pinSet
        if let stored {
            setup = stored
            savedSetup = stored
        } else {
            setup = OwnSetup(buildingName: "", timeZone: TimeZone.current.identifier)
            savedSetup = nil
        }
        refreshProgress()
        if stored == nil {
            screen = .start
        } else if progress.isFinished {
            screen = .ready
        } else {
            screen = .step(progress.nextStep ?? .nameAndLook)
        }
    }

    public func useOnItsOwn() {
        refreshProgress()
        if progress.isFinished {
            screen = .ready
        } else {
            screen = .step(progress.nextStep ?? .nameAndLook)
        }
    }

    /// Returns to the first screen after disconnecting from a system.
    public func returnToStartScreen() {
        screen = .start
    }

    public func showConnectNotice() {
        screen = .connectNotice
    }

    public func backFromConnectNotice() {
        screen = .start
    }

    public func canContinue(from step: SetupStep) -> Bool {
        switch step {
        case .nameAndLook:
            return progress.hasName && setup.isValid
        case .companiesAndBells:
            return progress.hasCompany
        case .hoursAndPIN:
            return progress.hasHours && hasPIN
        }
    }

    /// Goes on from the current step, using the same progress rules as a restart.
    public func advance() async {
        guard !isAdvancing else { return }
        isAdvancing = true
        defer { isAdvancing = false }
        await waitForPendingSaves()
        guard saveProblem == nil else { return }
        refreshProgress()
        if case .start = screen {
            if progress.isFinished {
                screen = .ready
            } else if progress.hasName {
                screen = .step(progress.nextStep ?? .nameAndLook)
            } else {
                screen = .step(.nameAndLook)
            }
            return
        }
        switch screen {
        case .step(.nameAndLook):
            guard progress.hasName else {
                stepMessage = "Add a building name to go on."
                return
            }
            guard setup.isValid else {
                stepMessage = "Check the name and words, then try again."
                return
            }
            stepMessage = nil
            screen = .step(.companiesAndBells)
        case .step(.companiesAndBells):
            stepMessage = nil
            screen = .step(.hoursAndPIN)
        case .step(.hoursAndPIN):
            guard progress.hasHours else {
                stepMessage = "Add at least one opening time to go on."
                return
            }
            guard hasPIN else {
                stepMessage = "Choose a 6-number PIN to go on."
                return
            }
            stepMessage = nil
            refreshProgress()
            screen = .ready
        case .start, .step, .connectNotice, .ready:
            break
        }
    }

    public func goBack() {
        switch screen {
        case .connectNotice:
            screen = .start
        case .step(.companiesAndBells):
            screen = .step(.nameAndLook)
        case .step(.hoursAndPIN):
            screen = .step(.companiesAndBells)
        case .step(.nameAndLook):
            screen = .start
        case .start, .ready:
            break
        }
    }

    /// Opens the company and bell step after waiting for the current edits to save.
    public func goToCompaniesAndBells() async {
        await waitForPendingSaves()
        refreshProgress()
        guard progress.hasCompany else { return }
        stepMessage = nil
        screen = .step(.companiesAndBells)
    }

    /// Opens the visitor screens when the setup is finished and saved.
    public func openFrontDoor() async {
        persistIfValid()
        await waitForPendingSaves()
        refreshProgress()
        guard progress.isFinished, setup.isValid else {
            screen = .step(progress.nextStep ?? .nameAndLook)
            return
        }
        opensVisitor = true
    }

    /// Clears the saved setup, the PIN and the bell account. Debug resets use this.
    public func reset() async {
        saveTask?.cancel()
        saveTask = nil
        saveGeneration += 1
        await store.forget()
        for key in [SecretKey.doorPIN, .doorPINAttempts, .bellAccount, .bellBook] {
            try? keyStorage.delete(key)
        }
        setup = OwnSetup(buildingName: "", timeZone: TimeZone.current.identifier)
        savedSetup = nil
        hasPIN = false
        foundBells = []
        isFindingBells = false
        bellProblem = nil
        hasTriedFindingBells = false
        bellsSkipped = false
        testingBellID = nil
        lastTestedBellID = nil
        lastTestOutcome = nil
        stepMessage = nil
        saveProblem = nil
        opensVisitor = false
        refreshProgress()
        screen = .start
    }

    /// Waits for every queued save to reach the store. For tests and for opening the door.
    public func waitForPendingSaves() async {
        while true {
            let generation = saveGeneration
            await saveTask?.value
            if generation == saveGeneration { return }
        }
    }

    private func refreshProgress() {
        progress = SetupProgress(setup: setup, hasPIN: hasPIN)
    }

    private func edited() {
        stepMessage = nil
        refreshProgress()
        persistIfValid()
    }

    private func apply(_ result: SetupEditResult) -> SetupProblem? {
        switch result {
        case .done(let updated):
            setup = updated
            edited()
            return nil
        case .refused(let problem):
            return problem
        }
    }

    private func persistIfValid() {
        guard setup.isValid else { return }
        let snapshot = setup
        saveGeneration += 1
        let previous = saveTask
        saveTask = Task { [weak self, store] in
            await previous?.value
            do {
                try await store.save(snapshot)
                guard let self else { return }
                self.savedSetup = snapshot
                self.saveProblem = nil
            } catch {
                guard let self else { return }
                self.saveProblem = "Your changes could not be saved. Try again."
            }
        }
    }

    // MARK: Step 1 - name and look

    public func setBuildingName(_ value: String) {
        setup.buildingName = value
        edited()
    }

    public func setColor(_ value: String) {
        setup.color = value
        edited()
    }

    public func setWelcome(_ value: String) {
        let trimmed = value.isEmpty ? nil : value
        setup.welcome = trimmed
        edited()
    }

    public func setNotice(_ value: String) {
        let trimmed = value.isEmpty ? nil : value
        setup.notice = trimmed
        edited()
    }

    public func setTimeZone(_ identifier: String) {
        guard TimeZone(identifier: identifier) != nil else {
            stepMessage = "Choose a time zone from the list."
            return
        }
        setup.timeZone = identifier
        edited()
    }

    // MARK: Step 2 - bells and companies

    /// Looks for bells with the account hash. The account email and password never
    /// reach this model or anything it saves; only `TapoAccount`'s stored form is kept.
    public func findBells(account: TapoAccount) async {
        bellProblem = nil
        hasTriedFindingBells = true
        bellsSkipped = false
        foundBells = []
        testingBellID = nil
        lastTestedBellID = nil
        lastTestOutcome = nil

        do {
            try account.save(to: keyStorage)
        } catch {
            bellProblem = .failed
            return
        }

        if await localNetworkDeniedClosure() {
            bellProblem = .localNetworkDenied
            return
        }

        isFindingBells = true
        defer { isFindingBells = false }
        do {
            let found = try await findBellsClosure(account)
            foundBells = found.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            if foundBells.isEmpty {
                bellProblem = await localNetworkDeniedClosure() ? .localNetworkDenied : .noneFound
            }
        } catch let error as TapoBellError {
            switch error {
            case .wrongSignIn:
                bellProblem = .wrongEmailOrPassword
            case .locked:
                bellProblem = .locked
            default:
                if await localNetworkDeniedClosure() {
                    bellProblem = .localNetworkDenied
                } else {
                    bellProblem = .failed
                }
            }
        } catch {
            bellProblem = await localNetworkDeniedClosure() ? .localNetworkDenied : .failed
        }
    }

    public func skipBellsForNow() {
        bellsSkipped = true
        bellProblem = nil
    }

    public func showBells() {
        bellsSkipped = false
    }

    /// Rings one found bell for the Test button and remembers what happened.
    @discardableResult
    public func testBell(_ bellID: String) async -> BellOutcome {
        testingBellID = bellID
        lastTestedBellID = bellID
        lastTestOutcome = nil
        let outcome = await testBellClosure(bellID)
        if testingBellID == bellID {
            testingBellID = nil
            lastTestOutcome = outcome
        }
        return outcome
    }

    public func bellChoices(for companyID: String) -> [SetupBellChoice] {
        foundBells.map { bell in
            let owner = setup.companies.first { company in
                company.id != companyID && trimmedBell(company.bellID) == bell.id
            }
            return SetupBellChoice(
                id: bell.id,
                name: bell.name,
                usedByCompanyName: owner?.name,
                isAvailable: owner == nil
            )
        }
    }

    /// The name of a company's bell, or "No bell yet" when it has none.
    public func companyBellLabel(_ company: Company) -> String {
        let bellID = trimmedBell(company.bellID)
        guard !bellID.isEmpty else { return Self.noBellText }
        if let found = foundBells.first(where: { $0.id == bellID }) {
            return found.name
        }
        return Self.savedBellText
    }

    @discardableResult
    public func addCompany(
        name: String, whereToFind: String = "", phone: String = "", bellID: String? = nil
    ) -> SetupProblem? {
        let result = SetupEditing.addCompany(
            id: UUID().uuidString.lowercased(),
            name: name,
            whereToFind: whereToFind.isEmpty ? nil : whereToFind,
            phone: phone,
            bellID: bellID,
            to: setup
        )
        return apply(result)
    }

    @discardableResult
    public func renameCompany(id: String, to name: String) -> SetupProblem? {
        apply(SetupEditing.renameCompany(id: id, to: name, in: setup))
    }

    @discardableResult
    public func removeCompany(id: String) -> SetupProblem? {
        apply(SetupEditing.removeCompany(id: id, from: setup))
    }

    @discardableResult
    public func assignBell(_ bellID: String?, to id: String) -> SetupProblem? {
        apply(SetupEditing.assignBell(bellID, to: id, in: setup))
    }

    // MARK: Step 3 - hours, closed dates and PIN

    public func offeredHours(for day: Weekday) -> OpenHours? {
        Self.offeredWeekdays.first { $0.day == day }
    }

    /// Taps an offered weekday time, which is the moment it is saved.
    @discardableResult
    public func addOfferedHours(for day: Weekday) -> SetupProblem? {
        guard let offer = offeredHours(for: day) else { return nil }
        return addHours(day: day, from: offer.from, to: offer.to)
    }

    @discardableResult
    public func addHours(day: Weekday, from: String, to: String) -> SetupProblem? {
        apply(SetupEditing.addHours(day: day, from: from, to: to, to: setup))
    }

    @discardableResult
    public func removeHours(at index: Int) -> SetupProblem? {
        apply(SetupEditing.removeHours(at: index, from: setup))
    }

    @discardableResult
    public func addClosedDate(_ date: String) -> SetupProblem? {
        apply(SetupEditing.addClosedDate(date, to: setup))
    }

    @discardableResult
    public func removeClosedDate(_ date: String) -> SetupProblem? {
        apply(SetupEditing.removeClosedDate(date, from: setup))
    }

    /// Checks the two PINs match and lets `DoorPIN` decide whether the PIN is
    /// six numbers and strong enough. The PIN itself is never kept here.
    @discardableResult
    public func setPIN(_ pinText: String, confirmation: String) async -> String? {
        guard !hasPIN else { return "A PIN is already set." }
        guard pinText == confirmation else {
            return "The two PINs do not match. Type the same 6 numbers twice."
        }
        do {
            try await pin.set(pinText)
            hasPIN = true
            stepMessage = nil
            refreshProgress()
            return nil
        } catch let error as DoorPINError {
            switch error {
            case .notSixDigits:
                return "Use 6 numbers for the PIN."
            case .tooEasy:
                return "Choose 6 numbers that are harder to guess."
            case .alreadySet:
                hasPIN = true
                refreshProgress()
                return "A PIN is already set."
            case .hashingFailed, .unreadable, .notSet:
                return "The PIN could not be saved. Try again."
            }
        } catch {
            return "The PIN could not be saved. Try again."
        }
    }

    private func trimmedBell(_ bellID: String?) -> String {
        bellID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
