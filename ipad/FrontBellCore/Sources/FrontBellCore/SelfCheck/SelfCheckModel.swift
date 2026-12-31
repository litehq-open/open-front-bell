import Foundation
import Observation

/// The owner's "Check everything" screen: the latest check, and a test ring that
/// uses the visitor's own ring session, so it starts and stops the same way.
/// No connected system is told about a test ring.
@MainActor @Observable
public final class SelfCheckModel: Identifiable {
    /// Longer than the longest ring a setup can choose, so a test is never cut short.
    static let testSeconds = 15

    public private(set) var result: SelfCheckResult?
    public private(set) var isChecking = false
    private var testedBellID: String?
    private let session: RingSession
    private let runCheck: @Sendable () async -> SelfCheckResult?

    public init(
        bell: any BellRinging,
        time: any TimeSource = SystemTime(),
        check: @escaping @Sendable () async -> SelfCheckResult?
    ) {
        session = RingSession(bell: bell, system: nil, time: time, waitSeconds: Self.testSeconds)
        runCheck = check
    }

    public func check() async {
        guard !isChecking else { return }
        isChecking = true
        let latest = await runCheck()
        if let latest { result = latest }
        isChecking = false
    }

    public var isRinging: Bool {
        if case .ringing = session.state { return true }
        return false
    }

    public func isRinging(_ bellID: String) -> Bool { isRinging && testedBellID == bellID }

    /// Rings this bell only. Nothing happens while another test is still ringing.
    public func ringTest(_ bellID: String) {
        guard !isRinging else { return }
        session.reset()
        testedBellID = bellID
        session.ring(Company(id: bellID, name: bellID, bellID: bellID))
    }

    /// Cancel, and leaving the screen, stop the bell as they do for a visitor.
    public func stopTest() {
        session.cancel()
        testedBellID = nil
    }

    /// What to say beside a bell about its test ring, if anything.
    public func testWords(_ bellID: String) -> String? {
        guard testedBellID == bellID else { return nil }
        switch session.state {
        case .ringing: return "Ringing now."
        case .noAnswer, .coming: return "The bell rang."
        case .bellProblem: return "The bell did not ring."
        case .idle: return nil
        }
    }
}
