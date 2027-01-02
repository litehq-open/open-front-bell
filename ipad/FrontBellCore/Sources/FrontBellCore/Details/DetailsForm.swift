import Foundation
import Observation

/// What happened when the visitor tapped Send.
public enum DetailsSaveResult: Equatable, Sendable {
    case sent
    case waiting
    case failed
}

/// The details form on the ringing screens and after hours.
///
/// It holds what the visitor typed, what this form asks for, what is still
/// missing, and what happened when Send was tapped. All of the rules live here
/// so the screens only draw it and the tests can drive it without the app.
@MainActor @Observable public final class DetailsForm {
    public enum Context: Equatable, Sendable {
        /// The form on the ringing screen, which stays on No answer too.
        /// It asks for name, then phone, email and message when settings ask for them.
        case whileRinging
        /// The form after hours.
        /// It asks for name, then phone, email and message when settings ask for them.
        case afterHours
    }

    public enum Field: String, CaseIterable, Sendable, Identifiable {
        case name
        case phone
        case email
        case message

        public var id: String { rawValue }
    }

    public enum Phase: Equatable, Sendable {
        case editing
        case sent
        case waiting
        case couldNotSave
    }

    /// Saves the details. Returning `.failed` means they were not kept.
    public typealias Saver = @Sendable (VisitorDetails) async -> DetailsSaveResult

    public nonisolated static let idleSeconds: TimeInterval = 90

    public nonisolated static let nameMaxLength = 120
    public nonisolated static let phoneMaxLength = 40
    public nonisolated static let emailMaxLength = 254
    public nonisolated static let messageMaxLength = 1000

    public let ask: DetailsQuestions
    public let context: Context
    public let companyID: String
    public var ringID: UUID?

    @ObservationIgnored private var nameValue = ""
    public var name: String {
        get {
            access(keyPath: \.name)
            return nameValue
        }
        set {
            withMutation(keyPath: \.name) {
                nameValue = limited(newValue, to: Self.nameMaxLength)
                noteTouch()
            }
        }
    }

    @ObservationIgnored private var phoneValue = ""
    public var phone: String {
        get {
            access(keyPath: \.phone)
            return phoneValue
        }
        set {
            withMutation(keyPath: \.phone) {
                phoneValue = limited(newValue, to: Self.phoneMaxLength)
                noteTouch()
            }
        }
    }

    @ObservationIgnored private var emailValue = ""
    public var email: String {
        get {
            access(keyPath: \.email)
            return emailValue
        }
        set {
            withMutation(keyPath: \.email) {
                emailValue = limited(newValue, to: Self.emailMaxLength)
                noteTouch()
            }
        }
    }

    @ObservationIgnored private var messageValue = ""
    public var message: String {
        get {
            access(keyPath: \.message)
            return messageValue
        }
        set {
            withMutation(keyPath: \.message) {
                messageValue = limited(newValue, to: Self.messageMaxLength)
                noteTouch()
            }
        }
    }

    public private(set) var phase: Phase = .editing
    public private(set) var isSaving = false
    public private(set) var lastTouch: Date?
    public private(set) var focusedField: Field?

    @ObservationIgnored private let time: any TimeSource
    @ObservationIgnored private let save: Saver
    @ObservationIgnored private var idleTask: Task<Void, Never>?
    @ObservationIgnored private var sendToken = 0
    @ObservationIgnored private var clearing = false

    public init(
        ask: DetailsQuestions,
        context: Context,
        companyID: String,
        ringID: UUID? = nil,
        time: any TimeSource = SystemTime(),
        save: @escaping Saver
    ) {
        self.ask = ask
        self.context = context
        self.companyID = companyID
        self.ringID = ringID
        self.time = time
        self.save = save
        startIdleTimer()
    }

    /// Details are shown only when the settings ask for them and do not turn them off.
    public nonisolated static func isEnabled(_ ask: DetailsQuestions?) -> Bool {
        guard let ask else { return false }
        return ask.enabled ?? true
    }

    public nonisolated static func maxLength(for field: Field) -> Int {
        switch field {
        case .name: return nameMaxLength
        case .phone: return phoneMaxLength
        case .email: return emailMaxLength
        case .message: return messageMaxLength
        }
    }

    /// The fields this form shows, in the order they appear on screen.
    ///
    /// In both contexts (while the bell rings, which stays on No answer, and
    /// after hours), the form asks for name and, as settings say, phone, email
    /// and message. Message is always last when shown.
    public var shownFields: [Field] {
        var fields: [Field] = [.name]
        if isAsked(ask.phone) { fields.append(.phone) }
        if isAsked(ask.email) { fields.append(.email) }
        if isAsked(ask.message) { fields.append(.message) }
        return fields
    }

    public func isShown(_ field: Field) -> Bool {
        shownFields.contains(field)
    }

    /// The next field shown after the current one, or nil after the last field.
    public func nextField(after field: Field?) -> Field? {
        guard let field, let index = shownFields.firstIndex(of: field) else { return nil }
        let nextIndex = index + 1
        return shownFields.indices.contains(nextIndex) ? shownFields[nextIndex] : nil
    }

    /// The name is always needed. Other fields are needed only when settings say
    /// required, in every place they show: while the bell rings, on No answer and
    /// after hours.
    public func isNeeded(_ field: Field) -> Bool {
        guard isShown(field) else { return false }
        switch field {
        case .name: return true
        case .phone: return ask.phone == .required
        case .email: return ask.email == .required
        case .message: return ask.message == .required
        }
    }

    /// Required fields that are empty, and an email that is typed but not an email.
    public var missing: [Field] {
        var result: [Field] = []
        for field in shownFields {
            let value = trimmed(value(for: field))
            if isNeeded(field) && value.isEmpty {
                result.append(field)
                continue
            }
            if field == .email && !Self.isValidEmail(value) {
                result.append(field)
            }
        }
        return result
    }

    public var canSend: Bool {
        guard missing.isEmpty, !isSaving else { return false }
        return phase != .sent && phase != .waiting
    }

    /// True within 90 seconds of the last typed character or explicit touch.
    /// The ringing screens wait for this before returning to First on their own.
    public var holdsAutoReturn: Bool {
        guard let lastTouch else { return false }
        return time.now().timeIntervalSince(lastTouch) < Self.idleSeconds
    }

    /// Any tap or key press on the form counts as a touch.
    public func touch() {
        guard !clearing else { return }
        lastTouch = time.now()
        startIdleTimer()
    }

    /// Tracks the field selected by the view without changing the idle deadline.
    public func setFocus(_ field: Field?) {
        focusedField = field
    }

    /// Builds what would be sent. Nothing is sent until `send()` is called.
    public func makeDetails() -> VisitorDetails? {
        guard missing.isEmpty else { return nil }
        return VisitorDetails(
            companyID: companyID,
            ringID: ringID,
            leftAt: time.now(),
            name: trimmed(name),
            phone: optionalValue(for: .phone),
            email: optionalValue(for: .email),
            message: optionalValue(for: .message)
        )
    }

    /// Taps Send. Does nothing when something needed is missing or a send is already running.
    public func send() async {
        guard !isSaving, phase != .sent, phase != .waiting, let details = makeDetails() else { return }
        isSaving = true
        sendToken += 1
        let token = sendToken
        touch()
        let result = await save(details)
        guard token == sendToken else { return }
        isSaving = false
        switch result {
        case .sent:
            forgetTyped()
            phase = .sent
        case .waiting:
            forgetTyped()
            phase = .waiting
        case .failed: phase = .couldNotSave
        }
    }

    /// Forgets everything typed and goes back to an empty form, unsent.
    public func clear() {
        forgetTyped()
        phase = .editing
        isSaving = false
        lastTouch = nil
        sendToken += 1
        idleTask?.cancel()
        idleTask = nil
    }

    public nonisolated static func isValidEmail(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        guard !trimmed.contains(where: { $0.isWhitespace }) else { return false }
        let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let local = parts[0]
        let domain = parts[1]
        guard !local.isEmpty, !domain.isEmpty else { return false }
        guard domain.contains("."), !domain.hasPrefix("."), !domain.hasSuffix("."), !domain.contains("..") else {
            return false
        }
        return true
    }

    // MARK: Private

    private func isAsked(_ ask: Ask?) -> Bool {
        ask == .optional || ask == .required
    }

    private func value(for field: Field) -> String {
        switch field {
        case .name: return name
        case .phone: return phone
        case .email: return email
        case .message: return message
        }
    }

    private func optionalValue(for field: Field) -> String? {
        guard isShown(field) else { return nil }
        let value = trimmed(value(for: field))
        return value.isEmpty ? nil : value
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func limited(_ value: String, to maximum: Int) -> String {
        value.count > maximum ? String(value.prefix(maximum)) : value
    }

    private func noteTouch() {
        guard !clearing else { return }
        touch()
    }

    private func startIdleTimer() {
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            do {
                try await self?.time.sleep(for: .seconds(Self.idleSeconds))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.idleClear()
        }
    }

    /// Empties the fields without counting as a touch.
    private func forgetTyped() {
        clearing = true
        name = ""
        phone = ""
        email = ""
        message = ""
        clearing = false
    }

    /// 90 seconds without a touch means the visitor has left, even when a field still has the
    /// cursor. The typed words go, and the screen may return to First by itself again.
    private func idleClear() {
        guard !clearing else { return }
        forgetTyped()
        phase = .editing
        lastTouch = nil
        idleTask = nil
    }
}
