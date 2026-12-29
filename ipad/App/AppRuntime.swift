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
        case visitor
    }

    private(set) var stage: Stage = .loading
    private(set) var setupFlow: SetupFlow?
    private(set) var visitorModel: AppModel?
    private(set) var settingsFlow: SettingsFlow?

    @ObservationIgnored let store: OwnSetupStore
    @ObservationIgnored let keyStorage: any KeyStorage
    @ObservationIgnored let pin: DoorPIN
    @ObservationIgnored private let launch: AppLaunch
    var noAnimations: Bool { launch.noAnimations }
    @ObservationIgnored private var started = false
    @ObservationIgnored private var ringer: TapoRinger?
    @ObservationIgnored private var prepareTask: Task<Void, Never>?

    init(
        launch: AppLaunch = .standard,
        store: OwnSetupStore = OwnSetupStore(),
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
        self.keyStorage = storage
        self.pin = pin ?? DoorPIN(keyStorage: storage)
    }

    func start() async {
        guard !started else { return }
        started = true
        if let samples = launch.samples {
            showVisitor(model: AppModel(configuration: samples), prepareBells: false)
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
            enterVisitor(with: flow.setup)
        } else {
            setupFlow = flow
            stage = .setup
        }
    }

    /// Called from the ready screen. Shows the visitor screens once the setup is saved.
    func openFrontDoor(from flow: SetupFlow) async {
        await flow.openFrontDoor()
        if flow.opensVisitor {
            enterVisitor(with: flow.setup)
        }
    }

    func sceneBecameActive() {
        guard stage == .visitor else { return }
        visitorModel?.refresh()
        prepareBells()
    }

    func openSettings() async {
        guard let setup = await store.setup else { return }
        let storage = keyStorage
        let flow = SettingsFlow(
            setup: setup, store: store, pin: pin, keyStorage: storage,
            findBells: { account in try await Self.realFind(account: account, keyStorage: storage) },
            testBell: { id in await Self.realTest(bellID: id, keyStorage: storage) }
        )
        await flow.refreshWait()
        settingsFlow = flow
    }

    func closeSettings() async {
        settingsFlow?.close()
        guard let setup = await store.setup else { settingsFlow = nil; return }
        settingsFlow = nil
        enterVisitor(with: setup)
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

    private func enterVisitor(with setup: OwnSetup) {
        let settings = setup.doorSettings()
        let bell: any BellRinging
        #if DEBUG
        let usesPretendFinder = launch.finderMode != nil
        #else
        let usesPretendFinder = false
        #endif
        if !usesPretendFinder, let account = try? TapoAccount.load(from: keyStorage) {
            let finder = BellFinder(account: account, keyStorage: keyStorage)
            let ringer = TapoRinger(account: account, finder: finder)
            self.ringer = ringer
            bell = ringer
        } else {
            ringer = nil
            bell = UnavailableBellRinger()
        }
        let time: any TimeSource
        #if DEBUG
        if let fixedTime = launch.fixedTime {
            time = ScaledTime(start: fixedTime, scale: 1)
        } else {
            time = SystemTime()
        }
        #else
        time = SystemTime()
        #endif
        let configuration = AppConfiguration(
            settings: settings,
            bell: bell,
            system: nil,
            details: nil,
            time: time,
            waitSeconds: setup.waitSeconds
        )
        showVisitor(model: AppModel(configuration: configuration), prepareBells: ringer != nil)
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
        let ringer = TapoRinger(
            account: account,
            finder: finder,
            settings: TapoRinger.RingSettings(seconds: 3)
        )
        return await ringer.ring(bellID: bellID, timeout: .seconds(10))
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
}
