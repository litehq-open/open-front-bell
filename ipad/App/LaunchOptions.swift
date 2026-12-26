#if DEBUG
import Foundation
import FrontBellCore

/// Launch arguments for trying the samples and for the interface tests. Debug builds only.
struct LaunchOptions: Sendable {
    var useSamples = false
    var companyCount: Int?
    var bell = BellOutcome.rang
    var answer: RingAnswer?
    var waitSeconds: Int?
    var startTime: Date?

    static var current: LaunchOptions {
        parse(CommandLine.arguments)
    }

    static func parse(_ arguments: [String]) -> LaunchOptions {
        var options = LaunchOptions()
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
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
        let time = ScaledTime(start: startTime ?? Date(), scale: scale)
        let samples: DoorSettings
        if let companyCount {
            samples = Samples.settings(companyCount: companyCount)
        } else {
            samples = Samples.settings
        }
        return AppConfiguration(
            settings: samples,
            bell: PretendBell(outcome: bell),
            system: answer.map { PretendSystem(answer: $0) },
            time: time,
            waitSeconds: sessionWait
        )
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
