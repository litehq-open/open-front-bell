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
    var finderMode: SetupFinderMode?
    var setupCompanyCount: Int?
    var fixedTime: Date?
    /// A clock the interface tests move themselves. Nil means the real time.
    var heldTime: (any TimeSource)?
    var connectTransport: (any HTTPTransport)?
    var seedConnected = false
    var connectedTransport: (any HTTPTransport)?

    static let standard = AppLaunch()
}

/// Owns what the app is doing: loading the saved setup, running the set-up
/// screens, or showing the visitor screens. The visitor screens start when a
/// finished setup is saved, and set-up resumes at the next unfinished step.
@MainActor @Observable
final class AppRuntime {
    enum Stage {
        case loading
        case setup
        case connecting
        case visitor
    }

    private(set) var stage: Stage = .loading
    private(set) var setupFlow: SetupFlow?
    private(set) var visitorModel: AppModel?
    private(set) var settingsFlow: SettingsFlow?

    @ObservationIgnored let store: OwnSetupStore
    @ObservationIgnored private let ringLengthStore: RingLengthStore
    @ObservationIgnored let keyStorage: any KeyStorage
    @ObservationIgnored let pin: DoorPIN
    @ObservationIgnored private let launch: AppLaunch
    var noAnimations: Bool { launch.noAnimations }
    private var clock: any TimeSource { launch.heldTime ?? SystemTime() }
    @ObservationIgnored private var started = false
    @ObservationIgnored private(set) var ringer: TapoRinger?
    @ObservationIgnored private var prepareTask: Task<Void, Never>?
    @ObservationIgnored private var deviceLink: DeviceLink!
    @ObservationIgnored private var connectedClient: SystemClient?
    @ObservationIgnored private var connectedSettings: SettingsStore?
    @ObservationIgnored private var connectedOutbox: DetailsOutbox?
    @ObservationIgnored private var connectedDetails: DetailsSendingService?
    @ObservationIgnored private var healthScheduler: HealthScheduler?
    @ObservationIgnored private var healthTask: Task<Void, Never>?
    @ObservationIgnored private var connectTask: Task<Void, Never>?
    @ObservationIgnored private var connectReturnsToSettings = false
    @ObservationIgnored private var connectionObserver: NSObjectProtocol?
    @ObservationIgnored private let connectionLifecycle = ConnectionLifecycle()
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
            await SettingsStore().forget()
            let record = DeviceLinkRecord(address: "system.example", doorName: "Harbour House", key: String(repeating: "k", count: 32))
            if let data = try? JSONEncoder().encode(record) { try? keyStorage.save(data, for: .deviceLink) }
            try? keyStorage.delete(.doorPIN)
            try? keyStorage.delete(.doorPINAttempts)
            try? await pin.set("395827")
        }
        if launch.resetSetup { try? await deviceLink.forget() }
#endif
        if (try? await deviceLink.modeAtStart()) == .connected,
           let record = try? await deviceLink.stored() {
            await enterConnected(record)
            return
        }
        let flow = makeSetupFlow()
        #if DEBUG
        if launch.resetSetup {
            await flow.reset()
        }
        if let count = launch.setupCompanyCount {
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
        guard stage == .visitor else { return }
        visitorModel?.refresh()
        prepareBells()
        Task { await refreshConnectedState() }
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
                    settingsFlow?.close()
                    settingsFlow = nil
                    connectReturnsToSettings = false
                    await enterConnected(record, ringSeconds: ringSeconds)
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
        let findBells: @Sendable (TapoAccount) async throws -> [SetupBell]
        let testBell: @Sendable (String) async -> BellOutcome
        #if DEBUG
        if let finderMode = launch.finderMode {
            findBells = { _ in try Self.pretendFind(finderMode) }
            testBell = { _ in .rang }
        } else {
            findBells = { account in try await Self.realFind(account: account, keyStorage: storage) }
            testBell = { id in await Self.realTest(bellID: id, keyStorage: storage) }
        }
        #else
        findBells = { account in try await Self.realFind(account: account, keyStorage: storage) }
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
        settingsFlow = flow
    }

    func closeSettings() async {
        guard let flow = settingsFlow else { return }
        let generation = connectionLifecycle.connectionGeneration
        let refreshSequence = connectionLifecycle.settingsRefreshSequence
        flow.close()
        settingsFlow = nil
        await flow.waitForEdits()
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
        settingsFlow?.close()
        settingsFlow = nil
        healthTask?.cancel(); healthTask = nil
        connectedClient = nil; connectedSettings = nil; connectedOutbox = nil; connectedDetails = nil; healthScheduler = nil
        visitorModel?.session?.reset(); visitorModel = nil
        let flow = makeSetupFlow()
        await flow.open()
        guard connectionLifecycle.isCurrentConnection(generation) else { return }
        await restoreOwnSetupOrStart(flow: flow)
    }

    private func makeSetupFlow() -> SetupFlow {
        let keyStorage = keyStorage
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
            findBells = { account in try await Self.realFind(account: account, keyStorage: keyStorage) }
            testBell = { bellID in await Self.realTest(bellID: bellID, keyStorage: keyStorage) }
            localNetworkDenied = { await LocalNetworkCheck.isDenied() }
        }
        #else
        findBells = { account in try await Self.realFind(account: account, keyStorage: keyStorage) }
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
        let bell: any BellRinging
        #if DEBUG
        let usesPretendFinder = launch.finderMode != nil
        #else
        let usesPretendFinder = false
        #endif
        if !usesPretendFinder, let account = try? TapoAccount.load(from: keyStorage) {
            let finder = BellFinder(account: account, keyStorage: keyStorage)
            let ringer = TapoRinger(account: account, finder: finder, settings: TapoRinger.RingSettings(ownSetup: setup))
            self.ringer = ringer
            bell = ringer
        } else {
            ringer = nil
            bell = UnavailableBellRinger()
        }
        let time: any TimeSource
        #if DEBUG
        if launch.heldTime == nil, let fixedTime = launch.fixedTime {
            time = ScaledTime(start: fixedTime, scale: 1)
        } else {
            time = clock
        }
        #else
        time = clock
        #endif
        let configuration = AppConfiguration(
            settings: settings,
            bell: bell,
            system: connectedClient,
            details: connectedDetails,
            time: time,
            waitSeconds: setup.waitSeconds
        )
        showVisitor(model: AppModel(configuration: configuration), prepareBells: ringer != nil)
    }

    private func enterConnected(_ record: DeviceLinkRecord, ringSeconds preferredRingSeconds: Int? = nil) async {
        let generation = connectionLifecycle.beginConnection()
        let settingsStore = SettingsStore()
        let retryTime = StopRetryTime(base: SystemTime())
        let outbox = DetailsOutbox(keyStorage: keyStorage, time: retryTime)
        let cleanup = ConnectionCleanup(keyStorage: keyStorage, settings: settingsStore, outbox: outbox)
        let client: SystemClient
        let contact = SystemContact()
        do {
            client = try SystemClient(address: record.address, key: record.key, transport: ContactNotingTransport(base: launch.connectedTransport ?? URLSessionTransport(), contact: contact), onSwitchedOff: {
                await cleanup.switchedOff()
            })
        } catch {
            guard connectionLifecycle.isCurrentConnection(generation) else { return }
            await showSetupStart(ifConnectionIs: generation)
            return
        }
        systemContact = contact
        connectedClient = client
        connectedSettings = settingsStore
        connectedOutbox = outbox
        healthScheduler = HealthScheduler(
            client: client,
            outbox: outbox,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1",
            bells: { [weak self] in
                guard let self else { return [] }
                return await self.connectedBellHealth()
            }
        )
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let details = DetailsSendingService(client: client, keyStorage: keyStorage, directory: directory.appendingPathComponent("FrontBell", isDirectory: true), time: SystemTime(), outbox: outbox, retryTime: retryTime)
        connectedDetails = details
        if connectionObserver == nil {
            connectionObserver = NotificationCenter.default.addObserver(forName: .frontBellNeedsSetup, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.returnToSetupAfterSwitchOff() }
            }
        }
        let cached = await settingsStore.settings
        guard connectionLifecycle.isCurrentConnection(generation) else { return }
        let remote: DoorSettings?
        if let cached {
            remote = cached
        } else {
            _ = try? await settingsStore.refresh(using: client)
            guard connectionLifecycle.isCurrentConnection(generation) else { return }
            remote = await settingsStore.settings
        }
        guard let remote else { await showSetupStart(ifConnectionIs: generation); return }
        let storedRingSeconds = await ringLengthStore.seconds(migrating: (await store.setup)?.ringSeconds)
        let ringSeconds = preferredRingSeconds ?? storedRingSeconds
        let localSetup = OwnSetup.connected(from: remote, ringSeconds: ringSeconds)
        let time = clock
        let bell: any BellRinging
        if let account = try? TapoAccount.load(from: keyStorage) {
            let finder = BellFinder(account: account, keyStorage: keyStorage)
            let ringer = TapoRinger(account: account, finder: finder, settings: TapoRinger.RingSettings(ownSetup: localSetup))
            self.ringer = ringer
            bell = ringer
        } else { bell = UnavailableBellRinger() }
        let config = AppConfiguration(settings: remote, bell: bell, system: client, details: details, time: time, waitSeconds: remote.waitSeconds ?? 45)
        showVisitor(model: AppModel(configuration: config), prepareBells: ringer != nil)
        startHealthLoop()
        if cached != nil {
            Task { [weak self] in await self?.refreshConnectedState() }
        }
    }

    private func refreshConnectedState() async {
        guard let client = connectedClient, let settingsStore = connectedSettings else { return }
        let refresh = connectionLifecycle.beginSettingsRefresh()
        let generation = refresh.generation
        let sequence = refresh.sequence
        let scheduler = healthScheduler
        _ = try? await settingsStore.refresh(using: client)
        guard connectionLifecycle.isCurrent(generation: generation, refreshSequence: sequence),
              settingsStore === connectedSettings else { return }
        if let settings = await settingsStore.settings,
           connectionLifecycle.isCurrent(generation: generation, refreshSequence: sequence),
           visitorModel?.session?.state == .idle {
            // The visitor model receives a new snapshot when settings refresh; current session is left intact while ringing.
            if visitorModel?.settings != settings {
                let bell = (visitorModel == nil ? nil : ringer) as (any BellRinging)? ?? UnavailableBellRinger()
                showVisitor(model: AppModel(configuration: AppConfiguration(settings: settings, bell: bell, system: client, details: connectedDetails, time: clock, waitSeconds: settings.waitSeconds ?? 45)), prepareBells: false)
            }
        }
        guard connectionLifecycle.isCurrent(generation: generation, refreshSequence: sequence),
              scheduler === healthScheduler else { return }
        await scheduler?.tick()
    }

    private func connectedBellHealth() async -> [BellHealth] {
        var bells: [BellHealth] = []
        if let account = try? TapoAccount.load(from: keyStorage) {
            let finder = BellFinder(account: account, keyStorage: keyStorage)
            for saved in (try? await finder.savedBells()) ?? [] {
                let id = saved.id
                let health = await HealthScheduler.bellHealth(bellID: id) { [ringer] in
                    guard let ringer else { throw TapoBellError.notReachable }
                    try await ringer.prepare(bellID: id)
                }
                bells.append(health)
            }
        }
        return bells
    }

    private func startHealthLoop() {
        healthTask?.cancel()
        healthTask = Task { [weak self] in
            guard let self, let scheduler = self.healthScheduler else { return }
            await scheduler.run()
        }
    }

    private func returnToSetupAfterSwitchOff() async {
        let generation = connectionLifecycle.beginConnection()
        healthTask?.cancel(); healthTask = nil
        settingsFlow?.close()
        settingsFlow = nil
        connectedClient = nil; connectedSettings = nil; connectedOutbox = nil; connectedDetails = nil; healthScheduler = nil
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

    private static func realFind(account: TapoAccount, keyStorage: any KeyStorage) async throws -> [SetupBell] {
        let finder = BellFinder(account: account, keyStorage: keyStorage)
        let bells = try await finder.discover()
        var found: [SetupBell] = []
        found.reserveCapacity(bells.count)
        for bell in bells {
            found.append(SetupBell(id: await bell.id, name: await bell.name))
        }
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
