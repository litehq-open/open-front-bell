import Foundation
import FrontBellCore
import Observation

/// Everything the app starts with. A release build only ever has `.setupOnly`.
struct AppConfiguration: Sendable {
    var settings: DoorSettings?
    var bell: (any BellRinging)?
    var system: (any ConnectedSystem)?
    var details: (any DetailsSending)?
    var time: any TimeSource
    var waitSeconds: Int

    static let setupOnly = AppConfiguration(
        settings: nil,
        bell: nil,
        system: nil,
        details: nil,
        time: SystemTime(),
        waitSeconds: 45
    )
}

/// The app's state: the door's settings, the ring session, and the clock behind the
/// header time and the closed check. It owns the details forms for the ring screens
/// and after hours, so what is typed lasts exactly as long as the design says.
@MainActor @Observable
final class AppModel {
    let settings: DoorSettings?
    let session: RingSession?
    let theme: Theme
    let time: any TimeSource
    private(set) var now: Date
    private(set) var doorHours: DoorHours?

    /// The form sharing the Ringing, No answer or Bell problem screen.
    private(set) var ringDetailsForm: DetailsForm?
    /// The company whose after-hours details form is open, if any.
    private(set) var afterHoursCompany: Company?
    private(set) var afterHoursForm: DetailsForm?

    /// Someone is typing in the search box or has the full list open.
    var isSearching = false

    @ObservationIgnored private let details: (any DetailsSending)?
    @ObservationIgnored private let connected: Bool
    @ObservationIgnored private var afterHoursOpenedAt: Date?
    @ObservationIgnored private var afterHoursTask: Task<Void, Never>?
    @ObservationIgnored private var clockTask: Task<Void, Never>?

    init(configuration: AppConfiguration) {
        settings = configuration.settings
        theme = Theme(hex: configuration.settings?.color)
        time = configuration.time
        now = configuration.time.now()
        details = configuration.details
        connected = configuration.system != nil
        if let settings = configuration.settings, let bell = configuration.bell {
            session = RingSession(
                bell: bell,
                system: configuration.system,
                time: configuration.time,
                waitSeconds: configuration.waitSeconds
            )
            doorHours = DoorHours(settings: settings, at: now)
        } else {
            session = nil
            doorHours = nil
        }
        session?.shouldHoldReturn = { [weak self] in
            self?.ringDetailsForm?.holdsAutoReturn ?? false
        }
    }

    /// True unless the first screen (or Closed) is free for the next visitor.
    var isInUse: Bool {
        (session.map { $0.state != .idle } ?? false) || afterHoursForm != nil || isSearching
    }

    var isOpen: Bool {
        doorHours?.mayRing ?? false
    }

    /// Details are shown only when connected, with details on in the settings, and
    /// somewhere to send them.
    var showsDetails: Bool {
        connected && details != nil && DetailsForm.isEnabled(settings?.ask)
    }

    /// The bell hours line shown inside the owner-colour header, in the door's time zone.
    var bellHoursLine: String? {
        guard let settings else { return nil }
        return BellHoursLine.text(settings: settings, at: now)
    }

    /// The door's time zone, used for the header time and the next opening time.
    var timeZone: TimeZone {
        Formatting.timeZone(settings?.timeZone ?? "")
    }

    // MARK: Ringing details

    /// Starts a ring and the details form that shares its screen.
    func ring(_ company: Company) {
        clearRingDetails()
        guard let session else { return }
        session.ring(company)
        guard case .ringing(let current) = session.state, current.id == company.id else { return }
        ringDetailsForm = makeForm(
            companyID: company.id,
            context: .whileRinging,
            ringID: session.currentRingID
        )
    }

    /// Rings again with a new ring id. What is typed stays.
    func ringAgain() {
        guard let session else { return }
        let oldID = session.currentRingID
        session.ringAgain()
        guard let form = ringDetailsForm else { return }
        if session.currentRingID != oldID {
            form.ringID = session.currentRingID
        }
        form.touch()
    }

    /// Cancel, Choose another company and Done all clear unsent details.
    func cancelRing() {
        clearRingDetails()
        session?.cancel()
    }

    func chooseAnother() {
        clearRingDetails()
        session?.chooseAnother()
    }

    func comingDone() {
        clearRingDetails()
        session?.reset()
    }

    /// Called when the session changes state on its own. Typed details stay on
    /// No answer and Bell problem, and are cleared once someone is coming or the
    /// screen has gone back to First.
    func sessionStateDidChange() {
        switch session?.state {
        case .coming, .idle, .none:
            clearRingDetails()
        case .ringing, .noAnswer, .bellProblem:
            break
        }
    }

    private func clearRingDetails() {
        ringDetailsForm?.clear()
        ringDetailsForm = nil
    }

    private func makeForm(
        companyID: String,
        context: DetailsForm.Context,
        ringID: UUID?
    ) -> DetailsForm? {
        guard showsDetails, let ask = settings?.ask, let details else { return nil }
        return DetailsForm(
            ask: ask,
            context: context,
            companyID: companyID,
            ringID: ringID,
            time: time,
            save: { visitor in await details.save(visitor) }
        )
    }

    // MARK: After hours details

    /// Opens the after-hours form for a card on the Closed screen.
    func openAfterHours(_ company: Company) {
        guard showsDetails else { return }
        closeAfterHours()
        guard let form = makeForm(companyID: company.id, context: .afterHours, ringID: nil) else { return }
        afterHoursForm = form
        afterHoursCompany = company
        afterHoursOpenedAt = time.now()
        afterHoursTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    try await self.time.sleep(for: .seconds(1))
                } catch {
                    return
                }
                self.checkAfterHoursIdle()
            }
        }
    }

    /// Closes the after-hours form and forgets anything typed, unsent.
    func closeAfterHours() {
        afterHoursTask?.cancel()
        afterHoursTask = nil
        afterHoursForm?.clear()
        afterHoursForm = nil
        afterHoursCompany = nil
        afterHoursOpenedAt = nil
    }

    /// The after-hours form clears itself 90 seconds after opening or the last
    /// typed character or touch.
    func checkAfterHoursIdle() {
        guard let form = afterHoursForm else { return }
        guard let reference = form.lastTouch ?? afterHoursOpenedAt else { return }
        if time.now().timeIntervalSince(reference) >= DetailsForm.idleSeconds {
            closeAfterHours()
        }
    }

    // MARK: Clock

    /// Reads the clock again and checks the door hours.
    func refresh() {
        now = time.now()
        if let settings {
            doorHours = DoorHours(settings: settings, at: now)
        }
        if isOpen {
            closeAfterHours()
        }
    }

    /// Keeps the header time and the closed check current. Wakes at each minute boundary.
    func startClock() {
        guard clockTask == nil, settings != nil else { return }
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.refresh()
                let seconds = self.secondsUntilNextMinute()
                do {
                    try await self.time.sleep(for: .seconds(seconds))
                } catch {
                    return
                }
            }
        }
    }

    private func secondsUntilNextMinute() -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let second = calendar.component(.second, from: now)
        return Double(max(1, 60 - second))
    }
}
