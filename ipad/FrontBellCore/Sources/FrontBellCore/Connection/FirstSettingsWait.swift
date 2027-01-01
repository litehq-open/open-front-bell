import Foundation
import Observation

/// Connected, but no settings yet: asks again after 5, 15 and 60 seconds, then
/// every 5 minutes, and at once when someone taps Try again.
@MainActor @Observable
public final class FirstSettingsWait {
    public static let title = "Connected. Waiting for the settings."

    public private(set) var isAsking = false
    @ObservationIgnored private let time: any TimeSource
    @ObservationIgnored private let ask: @MainActor () async -> Bool
    @ObservationIgnored private var hasSettings = false

    /// `ask` asks the system once and says whether there are settings now.
    public init(time: any TimeSource = SystemTime(), ask: @escaping @MainActor () async -> Bool) {
        self.time = time
        self.ask = ask
    }

    /// The wait before each try that comes by itself, counted from 0.
    public nonisolated static func wait(beforeRetry retry: Int) -> Duration {
        let first = [5, 15, 60]
        return .seconds(first.indices.contains(retry) ? first[retry] : 300)
    }

    public func run() async {
        var retry = 0
        while !hasSettings, !Task.isCancelled {
            do { try await time.sleep(for: Self.wait(beforeRetry: retry)) } catch { return }
            retry += 1
            await tryAgain()
        }
    }

    public func tryAgain() async {
        guard !hasSettings, !isAsking else { return }
        isAsking = true
        hasSettings = await ask()
        isAsking = false
    }
}
