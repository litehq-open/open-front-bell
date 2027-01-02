import Foundation
import FrontBellCore
import Observation

/// What the pretend bell finder answers while setting up. Debug builds use it only.
enum SetupFinderMode: String, Sendable, CaseIterable {
    case three
    case none
    case locked
    case wrongPassword = "wrong-password"
    case denied
}

/// How the app was asked to start. A release build always starts with `.standard`.
struct AppLaunch: Sendable {
    var noAnimations = false
    var samples: AppConfiguration?
    var resetSetup = false
    var seedOwnSettings = false
    var finderMode: SetupFinderMode?
    var setupCompanyCount: Int?
    var buildingName: String?
    var fixedTime: Date?
    /// A clock the interface tests move themselves. Nil means the real time.
    var heldTime: (any TimeSource)?
    var connectTransport: (any HTTPTransport)?
    var seedConnected = false
    var connectedTransport: (any HTTPTransport)?

    static let standard = AppLaunch()
}

/// Saves what the open Settings page holds, through the page's own save hook, while the
/// PIN gate is still open.
typealias SettingsSaveBeforeClose = @MainActor () async -> Void

/// Owns what the app is doing: loading the saved setup, running the set-up
/// screens, or showing the visitor screens. The visitor screens start when a
/// finished setup is saved, and set-up resumes at the next unfinished step.
@MainActor @Observable
final class AppRuntime {
    enum Stage {
        case loading
        case setup
        case connecting
        case choosingPIN
        case waitingForSettings
        case visitor
    }

    private(set) var stage: Stage = .loading
    private(set) var setupFlow: SetupFlow?
    private(set) var visitorModel: AppModel?
    private(set) var settingsFlow: SettingsFlow?
    /// The running connection, for the Connection block in Settings.
    private(set) var connection: DoorConnection?
    private(set) var firstSettingsWait: FirstSettingsWait?

    @ObservationIgnored let store: OwnSetupStore
    @ObservationIgnored private let ringLengthStore: RingLengthStore
    @ObservationIgnored let keyStorage: any KeyStorage
    @ObservationIgnored let pin: DoorPIN
    @ObservationIgnored private let launch: AppLaunch
    var noAnimations: Bool { launch.noAnimations }
    private var clock: any TimeSource { launch.heldTime ?? SystemTime() }
    /// The time source for the visitor screens and the first-settings wait: a
    /// clock an interface test holds, the DEBUG fixed start time, or the real time.
    private var visitorTime: any TimeSource {
        #if DEBUG
        if launch.heldTime == nil, let fixedTime = launch.fixedTime {
            return ScaledTime(start: fixedTime, scale: 1)
        }
        #endif
        return clock
    }
    @ObservationIgnored private var started = false
    @ObservationIgnored private(set) var ringer: TapoRinger?
    @ObservationIgnored private var prepareTask: Task<Void, Never>?
    @ObservationIgnored private var deviceLink: DeviceLink!
    @ObservationIgnored private var connectedClient: SystemClient?
    @ObservationIgnored private var connectedSettings: SettingsStore?
    @ObservationIgnored private var connectedOutbox: DetailsOutbox?
    @ObservationIgnored private var connectedDetails: DetailsSendingService?
    @ObservationIgnored private var settingsGate: SettingsGate?
    @ObservationIgnored private var firstSettingsTask: Task<Void, Never>?
    /// Set while the Settings pages are open, so typed text is saved before the gate locks.
    @ObservationIgnored private var saveSettingsBeforeClose: SettingsSaveBeforeClose?
    @ObservationIgnored private var approvedWithoutPIN: (record: DeviceLinkRecord, ringSeconds: Int, flow: SetupFlow)?
    @ObservationIgnored private let bellNames: BellNames
    /// Where this door keeps its files.
    private var directory: URL { store.fileURL.deletingLastPathComponent() }
    @ObservationIgnored private var healthTask: Task<Void, Never>?
    @ObservationIgnored private var connectTask: Task<Void, Never>?
    @ObservationIgnored private var connectReturnsToSettings = false
    @ObservationIgnored private var connectionObserver: NSObjectProtocol?
    @ObservationIgnored private let connectionLifecycle = ConnectionLifecycle()
    @ObservationIgnored private let connectionOwner = ConnectionOwner()
    @ObservationIgnored private var systemContact = SystemContact()
    @ObservationIgnored private var selfCheckTask: Task<Void, Never>?
    @ObservationIgnored private(set) lazy var selfCheck: SelfCheck = makeSelfCheck()
    private(set) var connectCode: String?
    private(set) var connectApproveURL: URL?
    private(set) var connectMessage: String?
    private(set) var isConnecting = false

    init(
        launch: AppLaunch = .standard,
        store: OwnSetupStore = OwnSetupStore(),
        ringLengthStore: RingLengthStore? = nil,
        keyStorage: (any KeyStorage)? = nil,
        pin: DoorPIN? = nil
    ) {
        let storage: any KeyStorage
#if targetEnvironment(simulator)
        storage = keyStorage ?? SimulatorKeyStorage()
#else
        storage = keyStorage ?? KeychainKeyStorage()
#endif
        self.launch = launch
        self.store = store
        self.bellNames = BellNames(directory: store.fileURL.deletingLastPathComponent())
        self.ringLengthStore = ringLengthStore ?? RingLengthStore(directory: store.fileURL.deletingLastPathComponent())
        self.keyStorage = storage
        self.pin = pin ?? DoorPIN(keyStorage: storage, time: launch.heldTime ?? SystemTime())
        self.deviceLink = DeviceLink(keyStorage: storage, transport: launch.connectTransport ?? URLSessionTransport())
    }

    func start() async {
        guard !started else { return }
        started = true
        defer { startSelfCheck() }
        if let samples = launch.samples {
            showVisitor(model: AppModel(configuration: samples), prepareBells: false)
            return
        }
#if DEBUG
        if launch.seedConnected {
            await SettingsStore(directory: directory).forget()
            if launch.finderMode != nil { try? keyStorage.delete(.bellAccount) }
            let record = DeviceLinkRecord(address: "system.example", doorName: "Harbour House", key: String(repeating: "k", count: 32))
            if let data = try? JSONEncoder().encode(record) { try? keyStorage.save(data, for: .deviceLink) }
            try? keyStorage.delete(.doorPIN)
            try? keyStorage.delete(.doorPINAttempts)
            try? await pin.set("395827")
        }
        if launch.resetSetup {
            UserDefaults.standard.removeObject(forKey: SettingsMenuPreference.key)
        }
        if launch.seedOwnSettings {
            try? await deviceLink.forget()
            try? keyStorage.delete(.bellAccount)
            try? keyStorage.delete(.doorPIN)
            try? keyStorage.delete(.doorPINAttempts)
            try? await pin.set("395827")
            try? await store.save(
                Self.seededOwnSetup(companyCount: launch.setupCompanyCount, buildingName: launch.buildingName)
            )
        }
        if launch.resetSetup { try? await deviceLink.forget() }
#endif
        if (try? await deviceLink.modeAtStart()) == .connected,
           let record = try? await deviceLink.stored() {
            if (try? await pin.isSet()) == true {
                await enterConnected(record)
            } else {
                // The record stays until a PIN is chosen: without one Settings can
                // never open and Disconnect cannot be reached.
                let ringSeconds = await ringLengthStore.seconds(migrating: (await store.setup)?.ringSeconds)
                await enterConnectedOrShowPIN(record, ringSeconds: ringSeconds)
            }
            return
        }
        let flow = makeSetupFlow()
        #if DEBUG
        if launch.resetSetup && !launch.seedOwnSettings {
            await flow.reset()
        }
        if !launch.seedOwnSettings, let count = launch.setupCompanyCount {
            try? await store.save(Self.seededSetup(companyCount: count))
        }
        #endif
        await flow.open()
        if flow.progress.isFinished, flow.setup.isValid, flow.hasPIN {
            var setup = flow.setup
            setup.ringSeconds = await ringLengthStore.seconds(migrating: setup.ringSeconds)
            enterVisitor(with: setup)
        } else {
            setupFlow = flow
            stage = .setup
        }
    }

    /// Called from the ready screen. Shows the visitor screens once the setup is saved.
    func openFrontDoor(from flow: SetupFlow) async {
        await flow.openFrontDoor()
        if flow.opensVisitor {
            var setup = flow.setup
            setup.ringSeconds = await ringLengthStore.seconds(migrating: setup.ringSeconds)
            enterVisitor(with: setup)
        }
    }

    func sceneBecameActive() {
        if stage == .waitingForSettings {
            Task { [firstSettingsWait] in await firstSettingsWait?.tryAgain() }
        }
        guard stage == .visitor else { return }
        visitorModel?.refresh()
        prepareBells()
        Task { [connection] in await connection?.updateNow() }
    }

    /// Said before someone connects an iPad that already has its bells.
    var connectNote: String? {
        let hasAccount = (try? TapoAccount.load(from: keyStorage)) != nil
        return connectReturnsToSettings || hasAccount ? ConnectionWords.keepsBells : nil
    }

    func openConnect(fromSettings: Bool = false) {
        connectReturnsToSettings = fromSettings
        connectCode = nil
        connectApproveURL = nil
        connectMessage = nil
        isConnecting = false
        stage = .connecting
    }

    func cancelConnect() {
        connectTask?.cancel()
        connectTask = nil
        Task { await deviceLink.cancel() }
        isConnecting = false
        connectCode = nil
        connectApproveURL = nil
        connectMessage = nil
        stage = connectReturnsToSettings && settingsFlow != nil ? .visitor : .setup
        connectReturnsToSettings = false
    }

    func connect(address: String) {
        guard !isConnecting else { return }
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if Self.hasNonHTTPScheme(trimmed) {
            connectMessage = "Enter an address that starts with https://."
            return
        }
        isConnecting = true
        connectMessage = nil
        connectTask = Task {
            do {
                let outcome = try await deviceLink.connect(address: trimmed) { [weak self] start in
                    await MainActor.run {
                        self?.connectCode = start.code
                        self?.connectApproveURL = start.approveURL
                    }
                }
                guard !Task.isCancelled else { return }
                switch outcome {
                case .approved:
                    guard let record = try await deviceLink.stored() else { throw SystemError.invalid }
                    let ringSeconds = await ringLengthStore.seconds(migrating: (await store.setup)?.ringSeconds)
                    if let flow = settingsFlow {
                        await closeSettingsFlow(flow)
                    }
                    settingsFlow = nil
                    connectReturnsToSettings = false
                    // Without a PIN nobody could open Settings to give the bell account.
                    await enterConnectedOrShowPIN(record, ringSeconds: ringSeconds)
                case .expired:
                    connectMessage = "That code ran out. Try again."
                    isConnecting = false
                    if connectReturnsToSettings {
                        try? await Task.sleep(for: .seconds(1.5))
                        guard !Task.isCancelled, connectReturnsToSettings else { return }
                        clearConnectState()
                        stage = settingsFlow == nil ? .setup : .visitor
                        connectReturnsToSettings = false
                    }
                case .cancelled:
                    break
                }
            } catch {
                guard !Task.isCancelled else { return }
                connectMessage = "The system could not be reached. Check the address and try again."
                isConnecting = false
            }
        }
    }

    /// Opens the door when the iPad already has a PIN, and otherwise asks for one
    /// while keeping the approved record.
    private func enterConnectedOrShowPIN(_ record: DeviceLinkRecord, ringSeconds: Int) async {
        let pinFlow = makeSetupFlow()
        await pinFlow.open()
        if pinFlow.hasPIN {
            await enterConnected(record, ringSeconds: ringSeconds)
        } else {
            approvedWithoutPIN = (record, ringSeconds, pinFlow)
            stage = .choosingPIN
        }
    }

    /// Sets the first PIN of an iPad that was connected before it had one, then
    /// opens the door. Returns what is wrong with the PIN, if anything.
    func choosePIN(_ first: String, confirmation: String) async -> String? {
        guard let approved = approvedWithoutPIN else { return nil }
        let problem = await approved.flow.setPIN(first, confirmation: confirmation)
        guard approved.flow.hasPIN else { return problem }
        guard approvedWithoutPIN != nil else { return nil }
        approvedWithoutPIN = nil
        await enterConnected(approved.record, ringSeconds: approved.ringSeconds)
        return nil
    }

    func openSettings() async {
        let generation = connectionLifecycle.connectionGeneration
        let refreshSequence = connectionLifecycle.settingsRefreshSequence
        let remote = await connectedSettings?.settings
        let standalone = await store.setup
        guard connectionLifecycle.isCurrent(generation: generation, refreshSequence: refreshSequence) else { return }
        let ringSeconds = await ringLengthStore.seconds(migrating: standalone?.ringSeconds)
        let setup: OwnSetup?
        if let remote {
            setup = OwnSetup.connected(from: remote, ringSeconds: ringSeconds)
        } else if let standalone {
            var copy = standalone
            copy.ringSeconds = ringSeconds
            setup = copy
        } else {
            setup = nil
        }
        guard let setup else { return }
        let storage = keyStorage
        let names = bellNames
        let findBells: @Sendable (TapoAccount) async throws -> [SetupBell]
        let testBell: @Sendable (String) async -> BellOutcome
        #if DEBUG
        if let finderMode = launch.finderMode {
            findBells = { _ in try Self.pretendFind(finderMode) }
            testBell = { _ in .rang }
        } else {
            findBells = { account in try await Self.realFind(account: account, keyStorage: storage, names: names) }
            testBell = { id in await Self.realTest(bellID: id, keyStorage: storage) }
        }
        #else
        findBells = { account in try await Self.realFind(account: account, keyStorage: storage, names: names) }
        testBell = { id in await Self.realTest(bellID: id, keyStorage: storage) }
        #endif
        let flow = SettingsFlow(
            setup: setup, store: store, pin: pin, keyStorage: storage,
            mode: connectedClient == nil ? .onItsOwn : .connected,
            findBells: findBells,
            testBell: testBell,
            time: clock,
            ringLengthStore: ringLengthStore
        )
        await flow.refreshWait()
        guard connectionLifecycle.isCurrent(generation: generation, refreshSequence: refreshSequence) else {
            flow.close()
            return
        }
        flow.onBellsFound = { [weak self] in self?.bellsWereFound() }
        settingsFlow = flow
    }

    /// The local network answer for the Overview page: the same pretend answer as the set-up
    /// screens in debug builds, otherwise the real short check.
    func settingsLocalNetworkDenied() async -> Bool {
        #if DEBUG
        if let mode = launch.finderMode { return mode == .denied }
        #endif
        return await LocalNetworkCheck.isDenied()
    }

    /// The bells of a connected door work and are reported at once, without a restart.
    private func bellsWereFound() {
        guard let connection, let flow = settingsFlow else { return }
        ringer = makeRinger(for: flow.setup)
        Task { await connection.updateNow() }
    }

    /// Saves what the open Settings page holds, lets edits already made finish, and only
    /// then locks the gate. The page's own save hook runs while the gate is still open,
    /// with the same rules as leaving the page.
    private func closeSettingsFlow(_ flow: SettingsFlow) async {
        await saveSettingsBeforeClose?()
        await flow.waitForEdits()
        flow.close()
        saveSettingsBeforeClose = nil
    }

    /// The clock the Settings flow uses, for timing its idle close.
    func settingsNow() -> Date {
        clock.now()
    }

    /// The Settings pages hand over their save hook while they are open.
    func setSettingsSaveBeforeClose(_ hook: SettingsSaveBeforeClose?) {
        saveSettingsBeforeClose = hook
    }

    func closeSettings() async {
        guard let flow = settingsFlow else { return }
        let generation = connectionLifecycle.connectionGeneration
        let refreshSequence = connectionLifecycle.settingsRefreshSequence
        await closeSettingsFlow(flow)
        settingsFlow = nil
        let settings = await connectedSettings?.settings
        guard connectionLifecycle.isCurrent(generation: generation, refreshSequence: refreshSequence) else { return }
        if connectedClient != nil, let settings {
            enterVisitor(with: OwnSetup.connected(from: settings, ringSeconds: await ringLengthStore.seconds(migrating: (await store.setup)?.ringSeconds)), remoteSettings: settings)
        } else if var setup = await store.setup,
                  connectionLifecycle.isCurrent(generation: generation, refreshSequence: refreshSequence) {
            setup.ringSeconds = await ringLengthStore.seconds(migrating: setup.ringSeconds)
            enterVisitor(with: setup)
        }
    }

    func disconnect() async {
        guard let settings = connectedSettings, let outbox = connectedOutbox else { return }
        let leavingGeneration = connectionLifecycle.beginConnection()
        let switcher = SetupModeSwitcher(keyStorage: keyStorage, ownSetup: store, settings: settings, outbox: outbox)
        do { try await switcher.didLeaveSystem() } catch { return }
        guard case let .setup(generation)? = connectionLifecycle.finishLeavingSystem(startedAt: leavingGeneration) else { return }
        if let flow = settingsFlow {
            await closeSettingsFlow(flow)
        }
        settingsFlow = nil
        forgetConnection()
        visitorModel?.session?.reset(); visitorModel = nil
        let flow = makeSetupFlow()
        await flow.open()
        guard connectionLifecycle.isCurrentConnection(generation) else { return }
        await restoreOwnSetupOrStart(flow: flow)
    }

    private func makeSetupFlow() -> SetupFlow {
        let keyStorage = keyStorage
        let names = bellNames
        let finderMode = launch.finderMode
        let findBells: @Sendable (TapoAccount) async throws -> [SetupBell]
        let testBell: @Sendable (String) async -> BellOutcome
        let localNetworkDenied: @Sendable () async -> Bool
        #if DEBUG
        if let finderMode {
            findBells = { _ in try Self.pretendFind(finderMode) }
            testBell = { _ in .rang }
            localNetworkDenied = { finderMode == .denied }
        } else {
            findBells = { account in try await Self.realFind(account: account, keyStorage: keyStorage, names: names) }
            testBell = { bellID in await Self.realTest(bellID: bellID, keyStorage: keyStorage) }
            localNetworkDenied = { await LocalNetworkCheck.isDenied() }
        }
        #else
        findBells = { account in try await Self.realFind(account: account, keyStorage: keyStorage, names: names) }
        testBell = { bellID in await Self.realTest(bellID: bellID, keyStorage: keyStorage) }
        localNetworkDenied = { await LocalNetworkCheck.isDenied() }
        #endif
        return SetupFlow(
            store: store,
            pin: pin,
            keyStorage: keyStorage,
            findBells: findBells,
            testBell: testBell,
            localNetworkDenied: localNetworkDenied
        )
    }

    private func enterVisitor(with setup: OwnSetup, remoteSettings: DoorSettings? = nil) {
        let settings = remoteSettings ?? setup.doorSettings()
        ringer = makeRinger(for: setup)
        let time = visitorTime
        let configuration = AppConfiguration(
            settings: settings,
            bell: ringer ?? UnavailableBellRinger(),
            system: connectedClient,
            details: connectedDetails,
            time: time,
            waitSeconds: setup.waitSeconds
        )
        showVisitor(model: AppModel(configuration: configuration), prepareBells: ringer != nil)
    }

    /// Nil when no bell account is saved.
    private func makeRinger(for setup: OwnSetup) -> TapoRinger? {
        #if DEBUG
        if launch.finderMode != nil { return nil }
        #endif
        guard let account = try? TapoAccount.load(from: keyStorage) else { return nil }
        let finder = BellFinder(account: account, keyStorage: keyStorage)
        return TapoRinger(account: account, finder: finder, settings: TapoRinger.RingSettings(ownSetup: setup))
    }

    private func enterConnected(_ record: DeviceLinkRecord, ringSeconds preferredRingSeconds: Int? = nil) async {
        let generation = connectionLifecycle.beginConnection()
        let settingsStore = SettingsStore(directory: directory)
        let retryTime = StopRetryTime(base: SystemTime())
        let outbox = DetailsOutbox(keyStorage: keyStorage, directory: directory, time: retryTime)
        let cleanup = ConnectionCleanup(keyStorage: keyStorage, settings: settingsStore, outbox: outbox, owner: connectionOwner)
        let client: SystemClient
        let contact = SystemContact()
        do {
            client = try SystemClient(address: record.address, key: record.key, transport: ContactNotingTransport(base: launch.connectedTransport ?? URLSessionTransport(), contact: contact), onSwitchedOff: {
                await cleanup.switchedOff()
            })
        } catch {
            connectionOwner.release(settingsStore)
            guard connectionLifecycle.isCurrentConnection(generation) else { return }
            await showSetupStart(ifConnectionIs: generation)
            return
        }
        systemContact = contact
        connectedClient = client
        connectedSettings = settingsStore
        connectedOutbox = outbox
        startConnection(record, client: client, settings: settingsStore, outbox: outbox)
        let owner = connectionOwner
        let store = settingsStore
        let details = DetailsSendingService(
            client: client, keyStorage: keyStorage, directory: directory, time: SystemTime(), outbox: outbox, retryTime: retryTime,
            isCurrentConnection: { owner.isCurrent(store) }
        )
        connectedDetails = details
        if connectionObserver == nil {
            connectionObserver = NotificationCenter.default.addObserver(forName: .frontBellNeedsSetup, object: nil, queue: .main) { [weak self] note in
                let ended = (note.object as? SettingsStore).map(ObjectIdentifier.init)
                Task { @MainActor in await self?.returnToSetupAfterSwitchOff(ended) }
            }
        }
        if await openConnectedDoor(ifConnectionIs: generation, ringSeconds: preferredRingSeconds) { return }
        if await askForFirstSettings(ifConnectionIs: generation, ringSeconds: preferredRingSeconds) { return }
        guard connectionLifecycle.isCurrentConnection(generation) else { return }
        waitForFirstSettings(generation: generation, ringSeconds: preferredRingSeconds)
    }

    private func startConnection(
        _ record: DeviceLinkRecord, client: SystemClient, settings: SettingsStore, outbox: DetailsOutbox
    ) {
        let connection = DoorConnection(
            address: record.address,
            doorName: record.doorName,
            client: client,
            settings: settings,
            outbox: outbox,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1",
            lookAtBells: { [weak self] in
                guard let self else { return [] }
                return await self.connectedBellHealth()
            }
        )
        settingsGate = SettingsGate(
            isInUse: { [weak self] in
                guard let self else { return false }
                return self.settingsFlow != nil || self.visitorModel?.isInUse == true
            },
            apply: { [weak self] settings in self?.applyConnected(settings) }
        )
        connection.onSettings = { [weak self, weak connection] settings in
            guard let self, let connection, connection === self.connection else { return }
            self.settingsFlow?.showFromSystem(settings)
            self.settingsGate?.arrived(settings)
        }
        self.connection = connection
    }

    /// Opens the door with the saved settings. False when there are none.
    private func openConnectedDoor(ifConnectionIs generation: Int, ringSeconds preferred: Int?) async -> Bool {
        guard let remote = await connectedSettings?.settings else { return false }
        let stored = await ringLengthStore.seconds(migrating: (await store.setup)?.ringSeconds)
        guard connectionLifecycle.isCurrentConnection(generation) else { return false }
        endFirstSettingsWait()
        enterVisitor(with: OwnSetup.connected(from: remote, ringSeconds: preferred ?? stored), remoteSettings: remote)
        startConnectionLoop()
        return true
    }

    private func askForFirstSettings(ifConnectionIs generation: Int, ringSeconds: Int?) async -> Bool {
        guard connectionLifecycle.isCurrentConnection(generation),
              let client = connectedClient, let settingsStore = connectedSettings else { return false }
        _ = try? await settingsStore.refresh(using: client)
        guard connectionLifecycle.isCurrentConnection(generation) else { return false }
        return await openConnectedDoor(ifConnectionIs: generation, ringSeconds: ringSeconds)
    }

    private func waitForFirstSettings(generation: Int, ringSeconds: Int?) {
        let wait = FirstSettingsWait(time: visitorTime, ask: { [weak self] in
            guard let self else { return false }
            return await self.askForFirstSettings(ifConnectionIs: generation, ringSeconds: ringSeconds)
        })
        endFirstSettingsWait()
        visitorModel?.session?.reset()
        visitorModel = nil
        firstSettingsWait = wait
        stage = .waitingForSettings
        firstSettingsTask = Task { await wait.run() }
    }

    private func endFirstSettingsWait() {
        firstSettingsTask?.cancel()
        firstSettingsTask = nil
        firstSettingsWait = nil
    }

    /// Shows newer settings. The gate calls this only while the first screen is free.
    private func applyConnected(_ settings: DoorSettings) {
        guard stage == .visitor, let client = connectedClient, visitorModel?.settings != settings else { return }
        let configuration = AppConfiguration(
            settings: settings, bell: ringer ?? UnavailableBellRinger(), system: client,
            details: connectedDetails, time: visitorTime,
            waitSeconds: settings.waitSeconds ?? OwnSetup.defaultWaitSeconds
        )
        showVisitor(model: AppModel(configuration: configuration), prepareBells: false)
    }

    private func connectedBellHealth() async -> [BellHealth] {
        guard let account = try? TapoAccount.load(from: keyStorage) else { return [] }
        #if DEBUG
        if let mode = launch.finderMode {
            let bells = (try? Self.pretendFind(mode)) ?? []
            return bells.map { BellHealth(bellID: $0.id, name: $0.name, reachable: true) }
        }
        #endif
        let finder = BellFinder(account: account, keyStorage: keyStorage)
        let bellIDs = ((try? await finder.savedBells()) ?? []).map(\.id)
        let ringer = ringer
        // Asking a name signs in to the bell, so never while a visitor is ringing.
        let mayAskNames = visitorModel?.isInUse != true
        return await HealthScheduler.report(
            bellIDs: bellIDs,
            names: bellNames,
            askName: { id in
                guard mayAskNames,
                      let address = try? await finder.savedAddress(for: id),
                      let bell = try? await TapoBell.load(address: address, account: account) else { return nil }
                let info = await bell.info
                return info.id == id ? info.name : nil
            },
            prepare: { id in
                guard let ringer else { throw TapoBellError.notReachable }
                try await ringer.prepare(bellID: id)
            }
        )
    }

    /// Settings, health and waiting details, now and every five minutes.
    private func startConnectionLoop() {
        healthTask?.cancel()
        healthTask = Task { [connection] in await connection?.run() }
    }

    private func forgetConnection() {
        healthTask?.cancel()
        healthTask = nil
        endFirstSettingsWait()
        connection = nil
        settingsGate = nil
        connectedClient = nil
        if let current = connectedSettings { connectionOwner.release(current) }
        connectedSettings = nil
        connectedOutbox = nil
        connectedDetails = nil
    }

    private func returnToSetupAfterSwitchOff(_ ended: ObjectIdentifier?) async {
        // Two messages can both hear that the key is off. Leaving once is enough, and
        // an old connection never ends a newer one.
        guard let current = connectedSettings, ObjectIdentifier(current) == ended else { return }
        let generation = connectionLifecycle.beginConnection()
        forgetConnection()
        if let flow = settingsFlow {
            await closeSettingsFlow(flow)
        }
        settingsFlow = nil
        visitorModel?.session?.reset(); visitorModel = nil
        let flow = makeSetupFlow()
        await flow.open()
        guard connectionLifecycle.isCurrentConnection(generation) else { return }
        await restoreOwnSetupOrStart(flow: flow)
    }

    private func restoreOwnSetupOrStart(flow: SetupFlow) async {
        if flow.progress.isFinished, flow.setup.isValid, flow.hasPIN {
            var setup = flow.setup
            setup.ringSeconds = await ringLengthStore.seconds(migrating: setup.ringSeconds)
            setupFlow = nil
            enterVisitor(with: setup)
        } else {
            flow.returnToStartScreen()
            setupFlow = flow
            stage = .setup
        }
    }

    private func clearConnectState() {
        connectTask?.cancel()
        connectTask = nil
        connectCode = nil
        connectApproveURL = nil
        connectMessage = nil
        isConnecting = false
    }

    private static func hasNonHTTPScheme(_ address: String) -> Bool {
        guard let separator = address.range(of: "://") else { return false }
        return address[..<separator.lowerBound].lowercased() != "https"
    }

    private func showSetupStart(ifConnectionIs generation: Int) async {
        let flow = makeSetupFlow()
        await flow.open()
        guard connectionLifecycle.isCurrentConnection(generation) else { return }
        flow.returnToStartScreen()
        setupFlow = flow
        stage = .setup
    }

    private func showVisitor(model: AppModel, prepareBells shouldPrepare: Bool) {
        prepareTask?.cancel()
        prepareTask = nil
        visitorModel = model
        setupFlow = nil
        stage = .visitor
        model.startClock()
        if shouldPrepare { prepareBells() }
    }

    private func prepareBells() {
        guard let ringer else { return }
        prepareTask?.cancel()
        prepareTask = Task {
            await ringer.prepareAll()
        }
    }

    // MARK: Self-check

    static var appVersion: AppVersion { AppVersion(info: Bundle.main.infoDictionary) }

    private func startSelfCheck() {
        let selfCheck = selfCheck
        selfCheckTask = Task { await selfCheck.run() }
    }

    private func makeSelfCheck() -> SelfCheck {
        let probe = BellProbe(keyStorage: keyStorage)
        let usesPretendBells = usesPretendBells
        return SelfCheck(
            version: Self.appVersion,
            directory: store.fileURL.deletingLastPathComponent(),
            read: { [weak self] in await self?.selfCheckInput() },
            askBell: { id in
                if usesPretendBells { return }
                try await probe.ask(bellID: id)
            }
        )
    }

    private func selfCheckInput() async -> SelfCheckInput {
        let connected = connectedClient != nil
        let companies: [Company]
        if connected {
            companies = await connectedSettings?.settings?.companies ?? []
        } else {
            companies = await store.setup?.companies ?? []
        }
        let waiting = await connectedOutbox?.waitingCount ?? 0
        let pinSet = (try? await pin.isSet()) ?? false
        return SelfCheckInput(
            companies: companies,
            isConnected: connected,
            pinSet: pinSet,
            bellAccountSaved: (try? TapoAccount.load(from: keyStorage)) != nil,
            waitingDetails: waiting > 0,
            lastContact: systemContact.last
        )
    }

    /// The "Check everything" screen. Its test ring uses the same ringer, sound and
    /// ring length as a visitor's ring, with the bell account saved now.
    func makeSelfCheckModel() -> SelfCheckModel? {
        guard let flow = settingsFlow, flow.gate == .open else { return nil }
        let bell: any BellRinging
        if usesPretendBells {
            bell = pretendBell
        } else if let account = try? TapoAccount.load(from: keyStorage) {
            let finder = BellFinder(account: account, keyStorage: keyStorage)
            bell = TapoRinger(account: account, finder: finder, settings: TapoRinger.RingSettings(ownSetup: flow.setup))
        } else {
            bell = UnavailableBellRinger()
        }
        let selfCheck = selfCheck
        return SelfCheckModel(bell: bell, check: { await selfCheck.check() })
    }

    #if DEBUG
    private var usesPretendBells: Bool { launch.finderMode != nil }
    private var pretendBell: any BellRinging { PretendBell() }
    #else
    private var usesPretendBells: Bool { false }
    private var pretendBell: any BellRinging { UnavailableBellRinger() }
    #endif

    // MARK: Bell services

    private static func realFind(account: TapoAccount, keyStorage: any KeyStorage, names: BellNames) async throws -> [SetupBell] {
        let finder = BellFinder(account: account, keyStorage: keyStorage)
        let bells = try await finder.discover()
        var found: [SetupBell] = []
        found.reserveCapacity(bells.count)
        for bell in bells {
            found.append(SetupBell(id: await bell.id, name: await bell.name))
        }
        await names.remember(found)
        return found
    }

    private static func realTest(bellID: String, keyStorage: any KeyStorage) async -> BellOutcome {
        guard let account = try? TapoAccount.load(from: keyStorage) else {
            return .failed
        }
        let finder = BellFinder(account: account, keyStorage: keyStorage)
        let ringer = settingsTestRinger(account: account, finder: finder)
        return await ringer.ring(bellID: bellID, timeout: .seconds(10))
    }

    static func settingsTestRinger(account: TapoAccount, finder: BellFinder) -> TapoRinger {
        TapoRinger(account: account, finder: finder, settings: .settingsTest)
    }

    #if DEBUG
    nonisolated private static func pretendFind(_ mode: SetupFinderMode) throws -> [SetupBell] {
        switch mode {
        case .three:
            return [
                SetupBell(id: "bell-a", name: "Bell A"),
                SetupBell(id: "bell-b", name: "Bell B"),
                SetupBell(id: "bell-c", name: "Bell C")
            ]
        case .none:
            return []
        case .locked:
            throw TapoBellError.locked
        case .wrongPassword:
            throw TapoBellError.wrongSignIn
        case .denied:
            return []
        }
    }

    /// The door `--seed-own-settings` saves. Without a count it is Harbour House with four
    /// companies from `Samples.companies` and the last without a bell. With a count it is the
    /// first N made-up companies from `Samples.allCompanies`, and the last has no bell when
    /// N is 2 or more (one company keeps its bell, so a one-company door is normal).
    nonisolated static func seededOwnSetup(companyCount: Int? = nil, buildingName: String? = nil) -> OwnSetup {
        var companies: [Company]
        if let companyCount {
            companies = Array(Samples.allCompanies.prefix(companyCount))
            if companies.count >= 2 { companies[companies.count - 1].bellID = nil }
        } else {
            companies = Array(Samples.companies.prefix(4))
            if !companies.isEmpty { companies[companies.count - 1].bellID = nil }
        }
        return OwnSetup(
            buildingName: buildingName ?? Samples.buildingName,
            color: Samples.defaultColor,
            timeZone: TimeZone.current.identifier,
            companies: companies,
            hours: Samples.hours,
            ringSeconds: 5
        )
    }

    nonisolated private static func seededSetup(companyCount: Int) -> OwnSetup {
        var setup = OwnSetup(buildingName: Samples.buildingName, timeZone: TimeZone.current.identifier)
        setup.companies = (1...companyCount).map { index in
            Company(
                id: "setup-company-\(index)",
                name: index == 1 ? "Northwind Studio" : "Northwind Studio \(index)",
                whereToFind: "Suite \(index)"
            )
        }
        return setup
    }
    #endif
}

/// The bell when no bell account is saved. Ringing fails plainly; the rest of the door works.
private struct UnavailableBellRinger: BellRinging {
    func ring(bellID: String, timeout: Duration) async -> BellOutcome {
        .failed
    }

    func stop(bellID: String) async -> Bool { false }
}
