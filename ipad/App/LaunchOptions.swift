#if DEBUG
import Foundation
import FrontBellCore

/// Launch arguments for trying the samples and for the interface tests. Debug builds only.
struct LaunchOptions: Sendable {
    var noAnimations = false
    var useSamples = false
    var companyCount: Int?
    var bell = BellOutcome.rang
    var bellDelaySeconds = 0
    var holdClock = false
    var answer: RingAnswer?
    var waitSeconds: Int?
    var startTime: Date?
    var details = false
    var detailsSender = DetailsSenderMode.ok
    var detailsQueueFull = false
    var setupReset = false
    /// Starts with Harbour House on its own, four companies (one without a bell), a PIN and
    /// open hours, so Settings tests reach a known front door quickly. With
    /// `--setup-companies N` it seeds N made-up sample companies instead (the last without a
    /// bell when N is 2 or more), and `--building-name` replaces Harbour House.
    var seedOwnSettings = false
    var finderMode: SetupFinderMode?
    var setupCompanyCount: Int?
    var buildingName: String?
    var pretendConnect = false
    var pretendApprovalPage = false
    var pretendConnectedRuntime = false
    var pretendNoSettings = false
    /// Gives every sample company the made-up business number.
    var companyPhones = false
    var ownerColor: String?

    static var current: LaunchOptions {
        parse(CommandLine.arguments)
    }

    static func parse(_ arguments: [String]) -> LaunchOptions {
        var options = LaunchOptions()
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--no-animations":
                options.noAnimations = true
            case "--samples":
                options.useSamples = true
            case "--companies":
                if index + 1 < arguments.count, let count = Int(arguments[index + 1]), (1...30).contains(count) {
                    options.companyCount = count
                    index += 1
                }
            case "--bell":
                if index + 1 < arguments.count, let outcome = BellOutcome(rawValue: arguments[index + 1]) {
                    options.bell = outcome
                    index += 1
                }
            case "--bell-delay":
                if index + 1 < arguments.count, let seconds = Int(arguments[index + 1]), (0...2).contains(seconds) {
                    options.bellDelaySeconds = seconds
                    index += 1
                }
            case "--hold-clock":
                options.holdClock = true
            case "--answer":
                if index + 1 < arguments.count, let answer = LaunchOptions.answer(from: arguments[index + 1]) {
                    options.answer = answer
                    index += 1
                }
            case "--wait":
                if index + 1 < arguments.count, let seconds = Int(arguments[index + 1]) {
                    options.waitSeconds = seconds
                    index += 1
                }
            case "--time":
                if index + 1 < arguments.count, let date = LaunchOptions.date(from: arguments[index + 1]) {
                    options.startTime = date
                    index += 1
                }
            case "--details":
                options.details = true
            case "--details-sender":
                if index + 1 < arguments.count, let mode = DetailsSenderMode(rawValue: arguments[index + 1]) {
                    options.detailsSender = mode
                    options.details = true
                    index += 1
                }
            case "--details-queue":
                if index + 1 < arguments.count, arguments[index + 1] == "full" {
                    options.detailsQueueFull = true
                    options.details = true
                    index += 1
                }
            case "--setup-reset":
                options.setupReset = true
            case "--seed-own-settings":
                options.seedOwnSettings = true
            case "--finder":
                if index + 1 < arguments.count,
                   let mode = SetupFinderMode(rawValue: arguments[index + 1]) {
                    options.finderMode = mode
                    index += 1
                }
            case "--setup-companies":
                if index + 1 < arguments.count,
                   let count = Int(arguments[index + 1]), (1...300).contains(count) {
                    options.setupCompanyCount = count
                    index += 1
                }
            case "--building-name":
                if index + 1 < arguments.count {
                    let text = arguments[index + 1]
                    if !text.isEmpty, text.count <= 80 {
                        options.buildingName = text
                        index += 1
                    }
                }
            case "--connect-pretend":
                options.pretendConnect = true
            case "--connect-approve-page":
                options.pretendConnect = true
                options.pretendApprovalPage = true
            case "--company-phones":
                options.companyPhones = true
            case "--color":
                if index + 1 < arguments.count, RGB(hex: arguments[index + 1]) != nil {
                    options.ownerColor = arguments[index + 1]
                    index += 1
                }
            case "--connected-pretend":
                options.pretendConnectedRuntime = true
            case "--connected-waiting":
                options.pretendConnectedRuntime = true
                options.pretendNoSettings = true
            default:
                break
            }
            index += 1
        }
        return options
    }

    static func answer(from text: String) -> RingAnswer? {
        switch text {
        case "coming": return .coming
        case "cannot-come", "cannot_come": return .cannotCome
        case "waiting": return .waiting
        default: return nil
        }
    }

    static func date(from text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }

    /// With `--hold-clock`: a clock that stands still until an interface test moves it.
    func heldTime() -> HeldTime? {
        guard holdClock else { return nil }
        let time = HeldTime(start: startTime ?? Date())
        time.listenForSteps()
        return time
    }

    /// Without `--samples` the app only shows the plain start screen.
    var configuration: AppConfiguration {
        guard useSamples else { return .setupOnly }
        let sessionWait: Int
        let scale: Double
        if let requested = waitSeconds, requested > 0 {
            let effective = min(120, max(10, requested))
            sessionWait = effective
            scale = Double(effective) / Double(requested)
        } else {
            sessionWait = Samples.settings.waitSeconds ?? 45
            scale = 1
        }
        let time: any TimeSource = heldTime() ?? ScaledTime(start: startTime ?? Date(), scale: scale)
        var samples: DoorSettings
        if let companyCount {
            samples = Samples.settings(companyCount: companyCount)
        } else {
            samples = Samples.settings
        }
        if let ownerColor { samples.color = ownerColor }
        if companyPhones {
            for index in samples.companies.indices {
                samples.companies[index].phone = Samples.companyPhone
            }
        }
        var system: (any ConnectedSystem)?
        var sending: (any DetailsSending)?
        if details {
            samples.ask = Samples.detailsQuestions
            samples.privacyText = Samples.privacyText
            system = PretendSystem(answer: answer ?? .waiting, failsWhenBellNotRang: true)
            sending = openDetailsSender(time: time, samples: samples)
        } else {
            system = answer.map { PretendSystem(answer: $0) }
        }
        return AppConfiguration(
            settings: samples,
            bell: PretendBell(outcome: bell, delay: .seconds(bellDelaySeconds), time: time),
            system: system,
            details: sending,
            time: time,
            waitSeconds: sessionWait
        )
    }

    private func openDetailsSender(time: any TimeSource, samples: DoorSettings) -> DetailsSendingService? {
        let address = "https://samples.invalid"
        let key = String(repeating: "s", count: 32)
        guard let client = try? SystemClient(
            address: address,
            key: key,
            transport: SampleTransport(mode: detailsSender)
        ) else {
            return nil
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenFrontBellSamples-\(UUID().uuidString)", isDirectory: true)
        var prefill: [VisitorDetails] = []
        if detailsQueueFull, let company = samples.companies.first {
            let now = time.now()
            prefill = (0..<200).map { _ in
                VisitorDetails(
                    companyID: company.id,
                    leftAt: now,
                    name: Samples.sampleVisitorName,
                    phone: Samples.sampleVisitorPhone,
                    email: Samples.sampleVisitorEmail
                )
            }
        }
        return DetailsSendingService(
            client: client,
            keyStorage: InMemoryKeyStorage(),
            directory: directory,
            time: time,
            prefill: prefill
        )
    }
}

struct PretendConnectTransport: HTTPTransport, Sendable {
    let approvalPage: Bool

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        if request.url.path.hasSuffix("/connect") {
            let approval = approvalPage ? #", "approve_url": "https://system.example/approve""# : ""
            let body = Data("{\"code\":\"731204\",\"claim_token\":\"\(String(repeating: "c", count: 32))\",\"expires_in\":600,\"interval_seconds\":2\(approval)}".utf8)
            return HTTPReply(status: 201, body: body)
        }
        return HTTPReply(status: 202)
    }
}

struct PretendConnectedTransport: HTTPTransport, Sendable {
    /// False plays a system that is connected but cannot give its settings.
    var givesSettings = true

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        if !givesSettings { throw SystemError.unavailable }
        if request.url.path.hasSuffix("/settings") {
            let body = #"{"building_name":"Harbour House","time_zone":"Pacific/Auckland","hours":[{"day":"mon","from":"00:00","to":"24:00"},{"day":"tue","from":"00:00","to":"24:00"},{"day":"wed","from":"00:00","to":"24:00"},{"day":"thu","from":"00:00","to":"24:00"},{"day":"fri","from":"00:00","to":"24:00"},{"day":"sat","from":"00:00","to":"24:00"},{"day":"sun","from":"00:00","to":"24:00"}],"companies":[{"id":"company-one","name":"Harbour Legal","where":"Suite 1"}]}"#
            return HTTPReply(status: 200, body: Data(body.utf8))
        }
        if request.url.path.contains("/rings/") {
            return HTTPReply(status: 200, body: Data(#"{"state":"waiting"}"#.utf8))
        }
        return HTTPReply(status: 204)
    }
}

/// How the pretend sender answers the connection.
enum DetailsSenderMode: String, Sendable {
    case ok
    case slow
    case down
}

/// The pretend connection for the sample details sender.
struct SampleTransport: HTTPTransport, Sendable {
    let mode: DetailsSenderMode

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        switch mode {
        case .ok:
            return HTTPReply(status: 204)
        case .down:
            throw SystemError.unavailable
        case .slow:
            try await Task.sleep(for: .seconds(2))
            return HTTPReply(status: 204)
        }
    }
}

/// A clock that can start at a fixed time and run faster, for short waits in tests.
struct ScaledTime: TimeSource, Sendable {
    let start: Date
    let startInstant: ContinuousClock.Instant
    let scale: Double

    init(start: Date, scale: Double) {
        self.start = start
        self.startInstant = ContinuousClock.now
        self.scale = scale
    }

    func now() -> Date {
        let elapsed = startInstant.duration(to: ContinuousClock.now)
        return start.addingTimeInterval(elapsed.inSeconds * scale)
    }

    func sleep(for duration: Duration) async throws {
        let seconds = max(0, duration.inSeconds / scale)
        try await Task.sleep(for: .seconds(seconds))
    }
}

private extension Duration {
    var inSeconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
#endif
